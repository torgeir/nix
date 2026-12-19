package main

import (
	"bytes"
	"embed"
	"encoding/json"
	"html/template"
	"io/fs"
	"log"
	"maps"
	"net/http"
	"net/url"
	"slices"
	"sync/atomic"
)

//go:embed templates static
var files embed.FS

// state is what the collector keeps up to date for the handlers.
type state struct {
	// own is this machine's snapshot, for /snapshot.json and /metrics.
	own      atomic.Pointer[Snapshot]
	overview atomic.Pointer[Overview]
	icons    *Icons
}

// The page reloads two kinds of parts: the tiles and the open machine.
func routes(st *state) (http.Handler, error) {
	funcs := maps.Clone(templateFuncs)
	funcs["iconURL"] = st.icons.URL
	tmpl, err := template.New("").Funcs(funcs).ParseFS(files, "templates/*.html")
	if err != nil {
		return nil, err
	}
	static, err := fs.Sub(files, "static")
	if err != nil {
		return nil, err
	}

	mux := http.NewServeMux()
	mux.Handle("GET /static/", http.StripPrefix("/static/", http.FileServerFS(static)))
	// one machine at a time, the first is this one
	mux.HandleFunc("GET /{$}", func(w http.ResponseWriter, r *http.Request) {
		overview := st.overview.Load()
		render(w, tmpl, "page", pageView{overview, overview.Machines[0], tiles(overview, r.Host)})
	})
	mux.HandleFunc("GET /m/{name}", func(w http.ResponseWriter, r *http.Request) {
		overview := st.overview.Load()
		machine, ok := overview.Machine(r.PathValue("name"))
		if !ok {
			http.NotFound(w, r)
			return
		}
		render(w, tmpl, "page", pageView{overview, machine, tiles(overview, r.Host)})
	})
	mux.HandleFunc("GET /tiles", func(w http.ResponseWriter, r *http.Request) {
		render(w, tmpl, "tiles", tiles(st.overview.Load(), r.Host))
	})
	mux.HandleFunc("GET /machine/{name}", func(w http.ResponseWriter, r *http.Request) {
		machine, ok := st.overview.Load().Machine(r.PathValue("name"))
		if !ok {
			http.NotFound(w, r)
			return
		}
		render(w, tmpl, "machine", machine)
	})
	mux.HandleFunc("GET /icon/{name}", func(w http.ResponseWriter, r *http.Request) {
		icon, ok := st.icons.Get(r.PathValue("name"))
		if !ok {
			http.NotFound(w, r)
			return
		}
		w.Header().Set("Content-Type", icon.ContentType)
		// an svg from a service must not run scripts on this page's origin
		w.Header().Set("Content-Security-Policy", "default-src 'none'; style-src 'unsafe-inline'")
		w.Header().Set("X-Content-Type-Options", "nosniff")
		// the url changes with the icon, see Icons.URL
		w.Header().Set("Cache-Control", "max-age=31536000, immutable")
		w.Write(icon.Body)
	})
	mux.HandleFunc("GET /snapshot.json", func(w http.ResponseWriter, r *http.Request) {
		w.Header().Set("Content-Type", "application/json")
		json.NewEncoder(w).Encode(st.own.Load())
	})
	mux.HandleFunc("GET /metrics", func(w http.ResponseWriter, r *http.Request) {
		w.Header().Set("Content-Type", "text/plain; version=0.0.4")
		writeMetrics(w, st.own.Load())
	})
	return mux, nil
}

// pageView is the whole page with one machine's tab open.
type pageView struct {
	*Overview
	Selected MachineView
	// Tiles are the links at the top, the one for this page first.
	Tiles []Link
}

// tiles puts the link to the page itself first, found by the host the
// browser asked for, and the ones nix marked as last at the end.
func tiles(overview *Overview, host string) []Link {
	var here, middle, last []Link
	for _, link := range overview.Links() {
		u, err := url.Parse(link.URL)
		switch {
		case err == nil && u.Host == host:
			here = append(here, link)
		case link.Last:
			last = append(last, link)
		default:
			middle = append(middle, link)
		}
	}
	return slices.Concat(here, middle, last)
}

// render renders into a buffer first, so a template error gives a 500
// instead of half a page.
func render(w http.ResponseWriter, tmpl *template.Template, name string, value any) {
	var buf bytes.Buffer
	if err := tmpl.ExecuteTemplate(&buf, name, value); err != nil {
		log.Printf("render %s: %v", name, err)
		http.Error(w, "render failed", http.StatusInternalServerError)
		return
	}
	w.Header().Set("Content-Type", "text/html; charset=utf-8")
	buf.WriteTo(w)
}

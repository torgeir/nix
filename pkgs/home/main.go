// home shows how the machines at home are doing, on one page that keeps
// itself up to date, with links to every service.
//
// Every minute it takes a snapshot of this machine: zfs, the disks, systemd
// units, the nix system, load, memory, disk space and network, and whether
// the services answer. It fetches the same snapshot from its peers, the
// other machines running this app, and the curves from prometheus. The page
// shows the latest of it all and reloads its parts with htmx. /metrics
// exports this machine's numbers for prometheus.
package main

import (
	"context"
	"flag"
	"log"
	"net/http"
	"strings"
	"time"
)

func main() {
	listen := flag.String("listen", "127.0.0.1:8095", "address to listen on")
	configPath := flag.String("config", "", "json file with what to watch, written by nix")
	flag.Parse()

	cfg, err := readConfig(*configPath)
	if err != nil {
		log.Fatal(err)
	}

	st := &state{icons: NewIcons()}
	st.own.Store(&Snapshot{Machine: cfg.Machine})
	st.overview.Store(&Overview{Machines: []MachineView{{Name: cfg.Machine}}})
	// listen before the first snapshot, it checks the links, and one of
	// them is this app behind nginx
	go keepCollecting(cfg, st)

	handler, err := routes(st)
	if err != nil {
		log.Fatal(err)
	}
	log.Printf("listening on %s", *listen)
	log.Fatal(http.ListenAndServe(*listen, handler))
}

// keepCollecting updates the state every minute. Errors are logged when
// they change, not every minute.
func keepCollecting(cfg Config, st *state) {
	lastErrors := ""
	for {
		ctx := context.Background()
		own := collect(ctx, cfg)
		st.own.Store(own)
		overview := nextOverview(ctx, cfg, own, st.overview.Load())
		st.overview.Store(overview)
		st.icons.FetchMissing(ctx, overview.Links())

		errors := strings.Join(own.Errors, "; ")
		if errors != lastErrors {
			log.Printf("collect errors: %q", errors)
			lastErrors = errors
		}
		time.Sleep(time.Minute)
	}
}

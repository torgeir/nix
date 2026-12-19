package main

import (
	"context"
	"crypto/sha256"
	"encoding/hex"
	"fmt"
	"io"
	"net/http"
	"net/url"
	"regexp"
	"strings"
	"sync"
	"time"
)

// Icon is an image fetched from a service, served from this app so the page
// loads nothing from elsewhere.
type Icon struct {
	ContentType string
	Body        []byte
}

// Icons keeps each link's icon once fetched. A link without one is tried
// again after a minute, then twice as long each time, up to an hour. A
// service restarted in the same deploy as this app is soon back.
type Icons struct {
	mu    sync.Mutex
	icons map[string]Icon
	tried map[string]time.Time
	wait  map[string]time.Duration
}

func NewIcons() *Icons {
	return &Icons{icons: map[string]Icon{}, tried: map[string]time.Time{}, wait: map[string]time.Duration{}}
}

func (i *Icons) Get(name string) (Icon, bool) {
	i.mu.Lock()
	defer i.mu.Unlock()
	icon, ok := i.icons[name]
	return icon, ok
}

// URL is where the page loads a link's icon, empty without one. It names
// the icon's content, so a browser fetches a new icon and keeps an old one.
func (i *Icons) URL(name string) string {
	icon, ok := i.Get(name)
	if !ok {
		return ""
	}
	sum := sha256.Sum256(icon.Body)
	return "/icon/" + url.PathEscape(name) + "?v=" + hex.EncodeToString(sum[:4])
}

// FetchMissing fetches the icons not fetched yet.
func (i *Icons) FetchMissing(ctx context.Context, links []Link) {
	for _, link := range links {
		if !i.shouldTry(link.Name) {
			continue
		}
		if icon, ok := fetchIcon(ctx, link.LinkTo); ok {
			i.mu.Lock()
			i.icons[link.Name] = icon
			i.mu.Unlock()
		}
	}
}

// shouldTry is true for a link without an icon whose wait is over, and
// notes the try.
func (i *Icons) shouldTry(name string) bool {
	i.mu.Lock()
	defer i.mu.Unlock()
	if _, have := i.icons[name]; have || time.Since(i.tried[name]) < i.wait[name] {
		return false
	}
	i.tried[name] = time.Now()
	i.wait[name] = min(max(2*i.wait[name], time.Minute), time.Hour)
	return true
}

// iconClient follows redirects, icons often sit behind a login redirect.
var iconClient = &http.Client{Timeout: 5 * time.Second}

// maxIconSize keeps a misbehaving service from filling the memory.
const maxIconSize = 512 << 10

// fetchIcon tries the icon from nix first, then the icons the service's
// page points to, then /favicon.ico.
func fetchIcon(ctx context.Context, link LinkTo) (Icon, bool) {
	var candidates []string
	if link.Icon != "" {
		candidates = append(candidates, link.Icon)
	}
	// a page on another host is a login in front of the service, its icon
	// is the login's
	if page, pageURL, err := fetch(ctx, link.URL); err == nil && sameHost(pageURL, link.URL) {
		candidates = append(candidates, findIcons(pageURL, string(page))...)
	}
	if base, err := url.Parse(link.URL); err == nil {
		candidates = append(candidates, base.ResolveReference(&url.URL{Path: "/favicon.ico"}).String())
	}

	for _, candidate := range candidates {
		if icon, ok := fetchImage(ctx, candidate); ok {
			return icon, true
		}
	}
	return Icon{}, false
}

// fetchImage fetches an url and keeps it if it is an image.
func fetchImage(ctx context.Context, address string) (Icon, bool) {
	body, _, err := fetch(ctx, address)
	if err != nil {
		return Icon{}, false
	}
	// DetectContentType can't tell svg from other xml
	contentType := http.DetectContentType(body)
	if strings.HasSuffix(address, ".svg") || strings.Contains(string(body[:min(len(body), 512)]), "<svg") {
		contentType = "image/svg+xml"
	}
	if !strings.HasPrefix(contentType, "image/") {
		return Icon{}, false
	}
	return Icon{ContentType: contentType, Body: body}, true
}

// fetch gets an url, following redirects, and says where it ended up. An
// answer other than 200 is an error.
func fetch(ctx context.Context, address string) ([]byte, *url.URL, error) {
	req, err := http.NewRequestWithContext(ctx, http.MethodGet, address, nil)
	if err != nil {
		return nil, nil, err
	}
	resp, err := iconClient.Do(req)
	if err != nil {
		return nil, nil, err
	}
	defer resp.Body.Close()
	if resp.StatusCode != http.StatusOK {
		return nil, nil, fmt.Errorf("%s answered %s", address, resp.Status)
	}
	body, err := io.ReadAll(io.LimitReader(resp.Body, maxIconSize))
	return body, resp.Request.URL, err
}

var (
	linkTag  = regexp.MustCompile(`(?is)<link\s[^>]*>`)
	relAttr  = regexp.MustCompile(`(?is)\brel\s*=\s*["']([^"']*)["']`)
	hrefAttr = regexp.MustCompile(`(?is)\bhref\s*=\s*["']([^"']*)["']`)
)

// findIcons returns the icons a page links to, the large apple-touch-icon
// first since it looks best as a tile.
func findIcons(pageURL *url.URL, page string) []string {
	var touch, other []string
	for _, tag := range linkTag.FindAllString(page, -1) {
		rel := relAttr.FindStringSubmatch(tag)
		href := hrefAttr.FindStringSubmatch(tag)
		if rel == nil || href == nil {
			continue
		}
		relValue := strings.ToLower(rel[1])
		if !strings.Contains(relValue, "icon") || strings.Contains(relValue, "mask-icon") {
			continue
		}
		ref, err := url.Parse(href[1])
		if err != nil {
			continue
		}
		resolved := pageURL.ResolveReference(ref).String()
		if strings.Contains(relValue, "apple-touch-icon") {
			touch = append(touch, resolved)
		} else {
			other = append(other, resolved)
		}
	}
	return append(touch, other...)
}

// sameHost is true when page is on the host of address.
func sameHost(page *url.URL, address string) bool {
	base, err := url.Parse(address)
	return err == nil && page.Host == base.Host
}

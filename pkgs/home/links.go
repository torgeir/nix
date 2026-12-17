package main

import (
	"context"
	"errors"
	"net/http"
	"net/url"
	"sync"
	"time"
)

// LinkTo is a service to link to, from the nginx vhosts or listed in nix.
type LinkTo struct {
	Name string `json:"name"`
	URL  string `json:"url"`
	// Icon is an image url to use instead of the one the service has.
	Icon string `json:"icon"`
	// Last puts the tile after the others, for the less used services.
	Last bool `json:"last"`
}

// Link is a service and whether it answers, checked like a browser would.
type Link struct {
	LinkTo
	// Up is true when the service answers. Any answer below 500 counts, a
	// login page is still up.
	Up         bool
	Status     string
	CertExpiry time.Time
}

var linkClient = &http.Client{
	Timeout: 5 * time.Second,
	// a redirect to a login page is an answer, don't follow it
	CheckRedirect: func(*http.Request, []*http.Request) error { return http.ErrUseLastResponse },
}

// checkLinks checks all links at once.
func checkLinks(ctx context.Context, links []LinkTo) []Link {
	checked := make([]Link, len(links))
	var wg sync.WaitGroup
	for i, link := range links {
		wg.Add(1)
		go func() {
			defer wg.Done()
			checked[i] = checkLink(ctx, link)
		}()
	}
	wg.Wait()
	return checked
}

func checkLink(ctx context.Context, to LinkTo) Link {
	link := Link{LinkTo: to}
	req, err := http.NewRequestWithContext(ctx, http.MethodGet, to.URL, nil)
	if err != nil {
		link.Status = err.Error()
		return link
	}
	resp, err := linkClient.Do(req)
	if err != nil {
		// drop the method and url in front, the link is already shown
		var urlErr *url.Error
		if errors.As(err, &urlErr) {
			err = urlErr.Err
		}
		link.Status = err.Error()
		return link
	}
	resp.Body.Close()

	link.Status = resp.Status
	link.Up = resp.StatusCode < 500
	if resp.TLS != nil && len(resp.TLS.PeerCertificates) > 0 {
		link.CertExpiry = resp.TLS.PeerCertificates[0].NotAfter
	}
	return link
}

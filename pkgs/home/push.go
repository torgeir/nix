package main

import (
	"bytes"
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"io/fs"
	"log"
	"net/http"
	"os"
	"time"
)

const (
	// pushAfter is how many collections in a row an alert must be there
	// before it is pushed, so a service restarting during a deploy doesn't
	// wake anyone.
	pushAfter = 3
	// pushEvery is how often the same problem may be pushed: a problem that
	// lasts is repeated this often, and one that comes and goes is pushed
	// once in this time.
	pushEvery = 24 * time.Hour
)

// Pusher sends alerts to a Home Assistant webhook, whose automation pushes
// them to the phone. What has been pushed is saved, so a restart doesn't
// push it all again.
type Pusher struct {
	webhook   string
	pageURL   string
	statePath string
	now       func() time.Time
	streak    map[string]int
	pushed    map[string]pushed
}

// pushed is the last push of a problem.
type pushed struct {
	Alert Alert
	At    time.Time
	// Open is true until the problem is gone and "fixed" has been pushed.
	Open bool
}

func NewPusher(webhook, pageURL, statePath string) (*Pusher, error) {
	p := &Pusher{
		webhook:   webhook,
		pageURL:   pageURL,
		statePath: statePath,
		now:       time.Now,
		streak:    map[string]int{},
		pushed:    map[string]pushed{},
	}
	b, err := os.ReadFile(statePath)
	if errors.Is(err, fs.ErrNotExist) {
		return p, nil
	}
	if err != nil {
		return nil, err
	}
	if err := json.Unmarshal(b, &p.pushed); err != nil {
		return nil, fmt.Errorf("%s: %w", statePath, err)
	}
	return p, nil
}

// Update pushes what is new, what still isn't fixed a day later, and what
// is fixed. A failed push is tried again next time.
func (p *Pusher) Update(ctx context.Context, alerts []Alert) {
	now := p.now()
	current := map[string]Alert{}
	for _, alert := range alerts {
		if alert.Push {
			current[alert.Key] = alert
		}
	}
	for key := range p.streak {
		if _, still := current[key]; !still {
			delete(p.streak, key)
		}
	}

	changed := false
	for key, alert := range current {
		p.streak[key]++
		if p.streak[key] < pushAfter {
			continue
		}
		last, seen := p.pushed[key]
		if seen && now.Sub(last.At) < pushEvery {
			// pushed less than a day ago, still open or come back
			continue
		}
		title := alert.Machine
		if seen && last.Open {
			title += ": fortsatt"
		}
		if p.send(ctx, title, alert.Text, alert.Machine) {
			p.pushed[key] = pushed{Alert: alert, At: now, Open: true}
			changed = true
		}
	}

	for key, last := range p.pushed {
		if _, still := current[key]; still {
			continue
		}
		switch {
		case last.Open:
			if p.send(ctx, last.Alert.Machine+": fikset", last.Alert.Text, last.Alert.Machine) {
				// keep the time, so a problem that comes back stays quiet
				// until a day has passed
				last.Open = false
				p.pushed[key] = last
				changed = true
			}
		case now.Sub(last.At) >= pushEvery:
			delete(p.pushed, key)
			changed = true
		}
	}

	if changed {
		p.save()
	}
}

var pushClient = &http.Client{Timeout: 10 * time.Second}

// send posts one notification, the phone opens the machine's tab on tap.
func (p *Pusher) send(ctx context.Context, title, message, machine string) bool {
	body, _ := json.Marshal(map[string]string{
		"title":   title,
		"message": message,
		"url":     p.pageURL + "/m/" + machine,
	})
	req, err := http.NewRequestWithContext(ctx, http.MethodPost, p.webhook, bytes.NewReader(body))
	if err != nil {
		log.Printf("push: %v", err)
		return false
	}
	req.Header.Set("Content-Type", "application/json")
	resp, err := pushClient.Do(req)
	if err != nil {
		log.Printf("push: %v", err)
		return false
	}
	resp.Body.Close()
	if resp.StatusCode >= 300 {
		log.Printf("push: home assistant answered %s", resp.Status)
		return false
	}
	return true
}

// save writes what has been pushed, through a temporary file so a crash
// halfway leaves the old state.
func (p *Pusher) save() {
	if p.statePath == "" {
		return
	}
	b, _ := json.Marshal(p.pushed)
	tmp := p.statePath + ".tmp"
	if err := os.WriteFile(tmp, b, 0o600); err != nil {
		log.Printf("push: save: %v", err)
		return
	}
	if err := os.Rename(tmp, p.statePath); err != nil {
		log.Printf("push: save: %v", err)
	}
}

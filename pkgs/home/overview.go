package main

import (
	"context"
	"encoding/json"
	"fmt"
	"net/http"
	"time"
)

// Peer is another machine running this app, whose snapshot is shown here
// too.
type Peer struct {
	Name string `json:"name"`
	// URL is where the peer's app answers, /snapshot.json is added.
	URL string `json:"url"`
}

// Overview is what the page shows: this machine and its peers, with links
// to every service.
type Overview struct {
	Machines []MachineView
}

// MachineView is one machine on the page. Snapshot is nil until the first
// snapshot arrives, and stays the last one seen when a peer stops
// answering.
type MachineView struct {
	Name     string
	Snapshot *Snapshot
	// Error says why a peer could not be reached the last time.
	Error  string
	Curves []Curve
}

// Trouble is true when something on the machine needs a look, for the
// red dot on its tab.
func (m MachineView) Trouble() bool {
	if m.Error != "" {
		return true
	}
	s := m.Snapshot
	if s == nil {
		return false
	}
	if len(s.Errors) > 0 || s.System.RebootPending {
		return true
	}
	for _, pool := range s.Pools {
		if pool.State != "ONLINE" || pool.Errors > 0 {
			return true
		}
	}
	for _, disk := range s.Disks {
		if !disk.Passed || disk.Problems > 0 {
			return true
		}
	}
	for _, unit := range s.Units {
		if !unit.Healthy() {
			return true
		}
	}
	return false
}

// Links are the links of all machines, for the tiles at the top.
func (o *Overview) Links() []Link {
	var links []Link
	for _, m := range o.Machines {
		if m.Snapshot != nil {
			links = append(links, m.Snapshot.Links...)
		}
	}
	return links
}

func (o *Overview) Machine(name string) (MachineView, bool) {
	for _, m := range o.Machines {
		if m.Name == name {
			return m, true
		}
	}
	return MachineView{}, false
}

// nextOverview builds a new overview from this machine's snapshot and the
// peers, keeping a peer's last snapshot when it doesn't answer.
func nextOverview(ctx context.Context, cfg Config, own *Snapshot, previous *Overview) *Overview {
	overview := &Overview{Machines: []MachineView{{Name: cfg.Machine, Snapshot: own}}}
	for _, peer := range cfg.Peers {
		view := MachineView{Name: peer.Name}
		if old, ok := previous.Machine(peer.Name); ok {
			view.Snapshot = old.Snapshot
		}
		if snapshot, err := fetchSnapshot(ctx, peer); err != nil {
			view.Error = err.Error()
		} else {
			view.Snapshot = snapshot
		}
		overview.Machines = append(overview.Machines, view)
	}

	if cfg.Prometheus != "" {
		for i := range overview.Machines {
			overview.Machines[i].Curves = queryCurves(ctx, cfg.Prometheus, overview.Machines[i].Name)
		}
	}
	return overview
}

var peerClient = &http.Client{Timeout: 5 * time.Second}

func fetchSnapshot(ctx context.Context, peer Peer) (*Snapshot, error) {
	req, err := http.NewRequestWithContext(ctx, http.MethodGet, peer.URL+"/snapshot.json", nil)
	if err != nil {
		return nil, err
	}
	resp, err := peerClient.Do(req)
	if err != nil {
		return nil, err
	}
	defer resp.Body.Close()
	if resp.StatusCode != http.StatusOK {
		return nil, fmt.Errorf("%s answered %s", peer.Name, resp.Status)
	}
	var snapshot Snapshot
	if err := json.NewDecoder(resp.Body).Decode(&snapshot); err != nil {
		return nil, fmt.Errorf("%s: %w", peer.Name, err)
	}
	return &snapshot, nil
}

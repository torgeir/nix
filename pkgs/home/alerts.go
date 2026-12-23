package main

import (
	"fmt"
	"strings"
	"time"
)

// Alert is something on a machine that needs fixing.
type Alert struct {
	// Key stays the same as long as it is the same problem, like
	// tank/unit/podman-ha.service, so it is pushed once and not every minute.
	Key     string
	Machine string
	Text    string
	// Push sends it to the phone. Some things only show on the page.
	Push bool
}

const (
	fullPercent   = 90
	hotCelsius    = 60
	certWarnDays  = 14
	certWarnAfter = certWarnDays * 24 * time.Hour
)

// findAlerts checks one machine against the rules.
func findAlerts(m MachineView) []Alert {
	var alerts []Alert
	add := func(key string, push bool, format string, args ...any) {
		alerts = append(alerts, Alert{
			Key:     m.Name + "/" + key,
			Machine: m.Name,
			Text:    fmt.Sprintf(format, args...),
			Push:    push,
		})
	}

	// a peer that is off, like a desktop at night, is not a problem to push
	if m.Error != "" {
		add("unreachable", false, "svarer ikke")
	}
	s := m.Snapshot
	if s == nil {
		return alerts
	}

	for _, err := range s.Errors {
		// keyed by source, an error text that changes is the same problem
		source, _, _ := strings.Cut(err, ":")
		add("collect/"+source, true, "innsamlingen feiler: %s", err)
	}
	for _, pool := range s.Pools {
		if pool.State != "ONLINE" {
			add("pool/"+pool.Name, true, "poolen %s er %s", pool.Name, pool.State)
		}
		if pool.Errors > 0 {
			add("pool-errors/"+pool.Name, true, "poolen %s har %d enhetsfeil", pool.Name, pool.Errors)
		}
		if pool.Scrub.Errors > 0 {
			add("scrub/"+pool.Name, true, "siste scrub av %s fant %d feil", pool.Name, pool.Scrub.Errors)
		}
	}
	for _, d := range s.Datasets {
		if p := percent(d.Used, d.Limit()); p >= fullPercent {
			add("dataset/"+d.Name, true, "%s er %d %% full", d.Name, p)
		}
	}
	for _, fs := range s.Host.Filesystems {
		if p := percent(fs.Size-fs.Free, fs.Size); p >= fullPercent {
			add("filesystem/"+fs.Path, true, "%s er %d %% full", fs.Path, p)
		}
	}
	for _, d := range s.Disks {
		if !d.Passed {
			add("smart/"+d.Device, true, "SMART feiler for %s", d.Model)
		}
		if d.Problems > 0 {
			add("disk-problems/"+d.Device, true, "%s har %d feiltellere", d.Model, d.Problems)
		}
		if d.Temperature >= hotCelsius {
			add("disk-hot/"+d.Device, true, "%s er %d °C", d.Model, d.Temperature)
		}
	}
	for _, u := range s.Units {
		if !u.Healthy() {
			name := u.Name
			if u.Container != "" {
				name = u.Container
			}
			add("unit/"+u.Name, true, "%s er %s", name, u.Active)
		}
	}
	for _, l := range s.Links {
		if !l.Up {
			add("link/"+l.Name, true, "%s svarer ikke: %s", l.Name, l.Status)
		} else if !l.CertExpiry.IsZero() && time.Until(l.CertExpiry) < certWarnAfter {
			add("cert/"+l.Name, true, "sertifikatet til %s går ut om %d dager", l.Name, int(time.Until(l.CertExpiry).Hours()/24))
		}
	}
	if s.System.RebootPending {
		add("reboot", false, "en reboot venter, %s", s.System.RebootReason())
	}
	return alerts
}

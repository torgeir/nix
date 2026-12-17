package main

import (
	"context"
	"encoding/json"
	"net/http"
	"net/http/httptest"
	"path/filepath"
	"strings"
	"testing"
	"time"
)

func TestFindAlerts(t *testing.T) {
	machine := MachineView{Name: "tank", Snapshot: &Snapshot{
		Pools:    []Pool{{Name: "fast", State: "DEGRADED"}},
		Datasets: []Dataset{{Name: "fast/shared", Used: 95, Quota: 100}, {Name: "fast/iso", Used: 10, Quota: 100}},
		Units:    []Unit{{Name: "podman-ha.service", Container: "ha", Loaded: true, Active: "failed"}},
		Links:    []Link{{LinkTo: LinkTo{Name: "ha"}, Up: true, CertExpiry: time.Now().Add(5 * 24 * time.Hour)}},
		System:   System{RebootPending: true},
	}}
	got := map[string]Alert{}
	for _, alert := range findAlerts(machine) {
		got[alert.Key] = alert
	}

	for _, key := range []string{"tank/pool/fast", "tank/dataset/fast/shared", "tank/unit/podman-ha.service", "tank/cert/ha"} {
		if !got[key].Push {
			t.Errorf("want a pushed alert %s, got %+v", key, got)
		}
	}
	if _, ok := got["tank/dataset/fast/iso"]; ok {
		t.Error("a dataset at 10 % is fine")
	}
	if reboot, ok := got["tank/reboot"]; !ok || reboot.Push {
		t.Error("a pending reboot shows on the page but isn't pushed")
	}

	off := findAlerts(MachineView{Name: "torgnix", Error: "connection refused"})
	if len(off) != 1 || off[0].Push {
		t.Errorf("a peer that is off shows but isn't pushed, got %+v", off)
	}
}

func TestPusher(t *testing.T) {
	var pushes []string
	ha := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		var body map[string]string
		json.NewDecoder(r.Body).Decode(&body)
		pushes = append(pushes, body["title"]+"|"+body["message"]+"|"+body["url"])
	}))
	defer ha.Close()

	clock := time.Date(2026, 12, 17, 19, 0, 0, 0, time.UTC)
	newPusher := func() *Pusher {
		t.Helper()
		p, err := NewPusher(ha.URL, "https://home.example", filepath.Join(t.TempDir(), "alerts.json"))
		if err != nil {
			t.Fatal(err)
		}
		p.now = func() time.Time { return clock }
		return p
	}
	down := []Alert{{Key: "tank/unit/x", Machine: "tank", Text: "x er failed", Push: true}}
	ctx := context.Background()
	// minutes runs the collector once a minute with the same alerts
	minutes := func(p *Pusher, n int, alerts []Alert) {
		for range n {
			p.Update(ctx, alerts)
			clock = clock.Add(time.Minute)
		}
	}
	expect := func(want ...string) {
		t.Helper()
		if strings.Join(pushes, "\n") != strings.Join(want, "\n") {
			t.Fatalf("want pushes\n%s\ngot\n%s", strings.Join(want, "\n"), strings.Join(pushes, "\n"))
		}
	}

	t.Run("a lasting problem is pushed once, then once a day", func(t *testing.T) {
		pushes = nil
		p := newPusher()
		minutes(p, pushAfter-1, down)
		expect()
		minutes(p, 60, down)
		expect("tank|x er failed|https://home.example/m/tank")
		minutes(p, 24*60, down)
		expect("tank|x er failed|https://home.example/m/tank", "tank: fortsatt|x er failed|https://home.example/m/tank")
	})

	t.Run("a problem that comes and goes is pushed once a day", func(t *testing.T) {
		pushes = nil
		p := newPusher()
		for range 10 {
			minutes(p, 5, down)
			minutes(p, 5, nil)
		}
		expect("tank|x er failed|https://home.example/m/tank", "tank: fikset|x er failed|https://home.example/m/tank")
	})

	t.Run("a restart remembers what was pushed", func(t *testing.T) {
		pushes = nil
		state := filepath.Join(t.TempDir(), "alerts.json")
		p, _ := NewPusher(ha.URL, "https://home.example", state)
		p.now = func() time.Time { return clock }
		minutes(p, pushAfter, down)
		restarted, err := NewPusher(ha.URL, "https://home.example", state)
		if err != nil {
			t.Fatal(err)
		}
		restarted.now = func() time.Time { return clock }
		minutes(restarted, pushAfter+5, down)
		minutes(restarted, 1, nil)
		expect("tank|x er failed|https://home.example/m/tank", "tank: fikset|x er failed|https://home.example/m/tank")
	})
}

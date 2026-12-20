package main

import (
	"context"
	"encoding/json"
	"fmt"
	"os"
	"os/exec"
	"time"
)

// Config is what to watch. Nix writes it from the system configuration, so
// nothing about the machine is hardcoded here.
type Config struct {
	// Machine is the name shown on the page, like tank.
	Machine string `json:"machine"`
	// Revision is the git revision of the nix configuration.
	Revision    string      `json:"revision"`
	ZFS         bool        `json:"zfs"`
	Containers  []Container `json:"containers"`
	Units       []string    `json:"units"`
	Links       []LinkTo    `json:"links"`
	Filesystems []string    `json:"filesystems"`
	Interfaces  []string    `json:"interfaces"`
	// SmartDir holds one smartctl json file per disk, written by a root
	// timer. Empty when the machine doesn't check its disks.
	SmartDir string `json:"smartDir"`
	// Peers are other machines running this app, shown on this page too.
	Peers []Peer `json:"peers"`
	// Prometheus is where the curves come from, empty for none.
	Prometheus string `json:"prometheus"`
	// AlertWebhook is the Home Assistant webhook url without its id, which
	// is secret and comes as a systemd credential. Empty for no pushing.
	AlertWebhook string `json:"alertWebhook"`
	// PageURL is where the page is, for the links in the notifications.
	PageURL string `json:"pageUrl"`
	// Grafana is where the logs are shown, empty for no links to them.
	Grafana string `json:"grafana"`
	// LokiDatasource is the uid of grafana's loki datasource.
	LokiDatasource string `json:"lokiDatasource"`
}

type Container struct {
	Name  string `json:"name"`
	Image string `json:"image"`
}

func readConfig(path string) (Config, error) {
	var cfg Config
	b, err := os.ReadFile(path)
	if err != nil {
		return cfg, err
	}
	if err := json.Unmarshal(b, &cfg); err != nil {
		return cfg, fmt.Errorf("%s: %w", path, err)
	}
	return cfg, nil
}

// Snapshot is everything about one machine, taken at one point in time.
// Peers fetch it as json, so it only holds plain values.
type Snapshot struct {
	Machine  string
	Taken    time.Time
	Links    []Link
	Pools    []Pool
	Datasets []Dataset
	Disks    []Disk
	Units    []Unit
	System   System
	Host     Host
	// Errors are the sources that failed. Their parts of the snapshot are
	// empty, the rest is still shown.
	Errors []string
}

// collect takes a new snapshot of this machine.
func collect(ctx context.Context, cfg Config) *Snapshot {
	s := &Snapshot{Machine: cfg.Machine, Taken: time.Now()}
	fail := func(source string, err error) {
		s.Errors = append(s.Errors, fmt.Sprintf("%s: %v", source, err))
	}

	s.Links = checkLinks(ctx, cfg.Links)

	var err error
	if cfg.ZFS {
		if s.Pools, err = collectPools(ctx); err != nil {
			fail("zpool", err)
		}
		if s.Datasets, err = collectDatasets(ctx); err != nil {
			fail("zfs", err)
		}
	}
	if cfg.SmartDir != "" {
		if s.Disks, err = readDisks(cfg.SmartDir); err != nil {
			fail("smart", err)
		}
	}
	if s.Units, err = collectUnits(ctx, cfg); err != nil {
		fail("systemctl", err)
	}
	if s.System, err = readSystem(cfg.Revision); err != nil {
		fail("nix", err)
	}
	if s.Host, err = readHost(cfg.Filesystems, cfg.Interfaces); err != nil {
		fail("host", err)
	}
	return s
}

// run runs a read-only command and returns what it printed.
func run(ctx context.Context, name string, args ...string) ([]byte, error) {
	ctx, cancel := context.WithTimeout(ctx, 30*time.Second)
	defer cancel()
	out, err := exec.CommandContext(ctx, name, args...).Output()
	if exitErr, ok := err.(*exec.ExitError); ok {
		return nil, fmt.Errorf("%s: %w: %s", name, err, exitErr.Stderr)
	}
	return out, err
}

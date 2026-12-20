package main

import (
	"context"
	"encoding/json"
	"fmt"
	"net/url"
	"strconv"
	"strings"
	"time"
)

// Unit is one systemd service. Container and Image are set for the
// services that run a container.
type Unit struct {
	Name      string
	Container string
	Image     string
	Loaded    bool
	Active    string // active, inactive, failed, activating
	Sub       string // running, dead, exited, auto-restart
	Result    string // success, or why it last failed
	Since     time.Time
	Restarts  int64
	Logs      string // link to the lines in grafana, empty for none
}

// Healthy is true when a container runs, or a service runs or last
// finished well. Oneshot services like the smart timer are inactive
// between runs.
func (u Unit) Healthy() bool {
	if !u.Loaded {
		return false
	}
	if u.Active == "active" {
		return true
	}
	return u.Container == "" && u.Active == "inactive" && u.Result == "success"
}

func collectUnits(ctx context.Context, cfg Config) ([]Unit, error) {
	var names []string
	containers := map[string]Container{}
	for _, c := range cfg.Containers {
		name := "podman-" + c.Name + ".service"
		names = append(names, name)
		containers[name] = c
	}
	names = append(names, cfg.Units...)
	if len(names) == 0 {
		return nil, nil
	}

	args := append([]string{
		"show", "--timestamp=unix",
		"--property=Id,LoadState,ActiveState,SubState,Result,ActiveEnterTimestamp,NRestarts",
	}, names...)
	out, err := run(ctx, "systemctl", args...)
	if err != nil {
		return nil, err
	}

	units := parseUnits(string(out))
	for i := range units {
		c := containers[units[i].Name]
		units[i].Container = c.Name
		units[i].Image = c.Image
		if cfg.Grafana != "" {
			units[i].Logs = logsURL(cfg.Grafana, cfg.LokiDatasource, cfg.Machine, logService(units[i]))
		}
	}
	return units, nil
}

// logService is the service label vector gives the unit's lines in loki:
// the container's name, or the unit's without .service.
func logService(u Unit) string {
	if u.Container != "" {
		return u.Container
	}
	return strings.TrimSuffix(u.Name, ".service")
}

// logsURL opens grafana's explore on one service's lines from the last
// hour.
func logsURL(grafana, datasource, host, service string) string {
	// go quotes a plain name the way logql does
	expr := fmt.Sprintf("{host=%q, service=%q}", host, service)
	panes, _ := json.Marshal(map[string]any{
		"a": map[string]any{
			"datasource": datasource,
			"queries": []any{map[string]any{
				"refId":      "A",
				"expr":       expr,
				"datasource": map[string]string{"type": "loki", "uid": datasource},
			}},
			"range": map[string]string{"from": "now-1h", "to": "now"},
		},
	})
	query := url.Values{
		"schemaVersion": {"1"},
		"orgId":         {"1"},
		"panes":         {string(panes)},
	}
	return strings.TrimSuffix(grafana, "/") + "/explore?" + query.Encode()
}

// parseUnits reads `systemctl show --timestamp=unix`: one block of
// key=value lines per unit, blocks separated by a blank line.
func parseUnits(out string) []Unit {
	var units []Unit
	for _, block := range strings.Split(strings.TrimSpace(out), "\n\n") {
		var unit Unit
		for _, line := range strings.Split(block, "\n") {
			key, value, _ := strings.Cut(line, "=")
			switch key {
			case "Id":
				unit.Name = value
			case "LoadState":
				unit.Loaded = value == "loaded"
			case "ActiveState":
				unit.Active = value
			case "SubState":
				unit.Sub = value
			case "Result":
				unit.Result = value
			case "ActiveEnterTimestamp":
				if seconds, err := strconv.ParseInt(strings.TrimPrefix(value, "@"), 10, 64); err == nil {
					unit.Since = time.Unix(seconds, 0)
				}
			case "NRestarts":
				unit.Restarts, _ = strconv.ParseInt(value, 10, 64)
			}
		}
		units = append(units, unit)
	}
	return units
}

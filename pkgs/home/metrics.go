package main

import (
	"fmt"
	"io"
	"strings"
)

// writeMetrics writes the snapshot in prometheus' text format. Load, memory,
// disk space and network are left to node_exporter.
func writeMetrics(w io.Writer, s *Snapshot) {
	metric := func(name string, value any, labels ...string) {
		fmt.Fprintf(w, "home_%s%s %v\n", name, formatLabels(labels), value)
	}

	metric("snapshot_timestamp_seconds", s.Taken.Unix())
	metric("collect_errors", len(s.Errors))

	for _, l := range s.Links {
		metric("link_up", boolValue(l.Up), "link", l.Name)
		if !l.CertExpiry.IsZero() {
			metric("link_cert_expiry_timestamp_seconds", l.CertExpiry.Unix(), "link", l.Name)
		}
	}

	for _, p := range s.Pools {
		metric("zpool_online", boolValue(p.State == "ONLINE"), "pool", p.Name)
		metric("zpool_size_bytes", p.Size, "pool", p.Name)
		metric("zpool_allocated_bytes", p.Allocated, "pool", p.Name)
		metric("zpool_fragmentation_percent", p.Fragmentation, "pool", p.Name)
		metric("zpool_device_errors", p.Errors, "pool", p.Name)
		if !p.Scrub.End.IsZero() {
			metric("zpool_scrub_end_timestamp_seconds", p.Scrub.End.Unix(), "pool", p.Name)
			metric("zpool_scrub_errors", p.Scrub.Errors, "pool", p.Name)
		}
	}

	for _, d := range s.Datasets {
		metric("dataset_used_bytes", d.Used, "dataset", d.Name)
		metric("dataset_limit_bytes", d.Limit(), "dataset", d.Name)
	}

	for _, d := range s.Disks {
		metric("disk_smart_passed", boolValue(d.Passed), "disk", d.Device)
		metric("disk_temperature_celsius", d.Temperature, "disk", d.Device)
		metric("disk_wear_percent", d.WearPercent, "disk", d.Device)
		metric("disk_power_on_hours", d.PowerOnHours, "disk", d.Device)
		metric("disk_problems", d.Problems, "disk", d.Device)
	}

	for _, u := range s.Units {
		metric("unit_healthy", boolValue(u.Healthy()), "unit", u.Name)
		metric("unit_restarts", u.Restarts, "unit", u.Name)
	}

	if s.System.Generation > 0 {
		metric("nixos_generation", s.System.Generation)
		metric("nixos_reboot_pending", boolValue(s.System.RebootPending))
		metric("nixpkgs_timestamp_seconds", s.System.NixpkgsDate.Unix())
	}
}

// formatLabels turns "pool", "fast" into {pool="fast"}.
func formatLabels(pairs []string) string {
	if len(pairs) == 0 {
		return ""
	}
	escape := strings.NewReplacer(`\`, `\\`, `"`, `\"`, "\n", `\n`)
	var labels []string
	for i := 0; i+1 < len(pairs); i += 2 {
		labels = append(labels, fmt.Sprintf(`%s="%s"`, pairs[i], escape.Replace(pairs[i+1])))
	}
	return "{" + strings.Join(labels, ",") + "}"
}

func boolValue(b bool) int {
	if b {
		return 1
	}
	return 0
}

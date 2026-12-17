package main

import (
	"fmt"
	"html/template"
	"strings"
	"time"
)

// templateFuncs format numbers and times the Norwegian way for the page.
var templateFuncs = template.FuncMap{
	"bytes":       formatBytes,
	"percent":     percent,
	"age":         func(t time.Time) string { return formatDuration(time.Since(t)) },
	"duration":    formatDuration,
	"days":        func(t time.Time) int { return int(time.Until(t).Hours() / 24) },
	"daysSince":   func(t time.Time) int64 { return int64(time.Since(t).Hours() / 24) },
	"sub":         func(a, b int64) int64 { return a - b },
	"date":        func(t time.Time) string { return t.Format("2006-01-02 15:04") },
	"day":         func(t time.Time) string { return t.Format("2006-01-02") },
	"time":        func(t time.Time) string { return t.Format("15:04:05") },
	"decimal":     func(f float64) string { return strings.Replace(fmt.Sprintf("%.2f", f), ".", ",", 1) },
	"indent":      func(depth int) string { return strings.Repeat("  ", depth) },
	"level":       level,
	"shortImage":  shortImage,
	"curveWidth":  func() int { return curveWidth },
	"curveHeight": func() int { return curveHeight },
}

func formatBytes(n int64) string {
	units := []string{"B", "KiB", "MiB", "GiB", "TiB", "PiB"}
	value := float64(n)
	unit := 0
	for value >= 1024 && unit < len(units)-1 {
		value /= 1024
		unit++
	}
	return strings.Replace(fmt.Sprintf("%.1f %s", value, units[unit]), ".", ",", 1)
}

func percent(part, whole int64) int64 {
	if whole == 0 {
		return 0
	}
	return part * 100 / whole
}

// formatDuration writes the two largest units, like "4 d 21 t" or "12 min".
func formatDuration(d time.Duration) string {
	days := int(d.Hours()) / 24
	hours := int(d.Hours()) % 24
	minutes := int(d.Minutes()) % 60
	switch {
	case days > 0:
		return fmt.Sprintf("%d d %d t", days, hours)
	case hours > 0:
		return fmt.Sprintf("%d t %d min", hours, minutes)
	default:
		return fmt.Sprintf("%d min", minutes)
	}
}

// shortImage keeps the start of a pinned digest, the full image is in the
// tooltip: redis:6.2-alpine@sha256:80cc8518800438c6... becomes
// redis:6.2-alpine@sha256:80cc851880.
func shortImage(image string) string {
	name, digest, pinned := strings.Cut(image, "@sha256:")
	if !pinned || len(digest) <= 10 {
		return image
	}
	return name + "@sha256:" + digest[:10]
}

// level picks the css class for a value: ok below warn, warn below bad,
// bad from there.
func level(value, warn, bad int64) string {
	switch {
	case value >= bad:
		return "bad"
	case value >= warn:
		return "warn"
	default:
		return "ok"
	}
}

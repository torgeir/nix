package main

import (
	"context"
	"encoding/json"
	"fmt"
	"math"
	"net/http"
	"net/url"
	"slices"
	"strconv"
	"strings"
	"time"
)

// Curve is the last day of one number, drawn as a small svg line.
type Curve struct {
	Title  string
	Unit   string
	Values []float64
	// MinSpan is the smallest range the curve is drawn over, so a change of
	// a degree or two stays a nearly flat line instead of filling the height.
	MinSpan float64
	// Error says why the curve is empty.
	Error string
}

// curveQueries are the curves shown per machine. %[1]s is the machine name,
// the label prometheus puts on everything it fetches from it.
var curveQueries = []struct {
	title, unit string
	minSpan     float64
	query       string
}{
	{"CPU", "%", 0, `100 * (1 - avg(rate(node_cpu_seconds_total{machine="%[1]s",mode="idle"}[5m])))`},
	// the zfs cache above its minimum is free to take, as in readArcFree
	{"Minne", "%", 0, `100 * (1 - (sum(node_memory_MemAvailable_bytes{machine="%[1]s"}) + (sum(clamp_min(node_zfs_arc_size{machine="%[1]s"} - node_zfs_arc_c_min{machine="%[1]s"}, 0)) or vector(0))) / sum(node_memory_MemTotal_bytes{machine="%[1]s"}))`},
	{"Nett", "MB/s", 1, `sum(rate(node_network_receive_bytes_total{machine="%[1]s",device=~"en.*|eth.*"}[5m]) + rate(node_network_transmit_bytes_total{machine="%[1]s",device=~"en.*|eth.*"}[5m])) / 1e6`},
	{"Disk /", "%", 0, `100 * (1 - node_filesystem_avail_bytes{machine="%[1]s",mountpoint="/"} / node_filesystem_size_bytes{machine="%[1]s",mountpoint="/"})`},
	{"Varmest", "°C", 20, `max(node_hwmon_temp_celsius{machine="%[1]s"})`},
}

const (
	curveRange = 24 * time.Hour
	curveStep  = 10 * time.Minute
)

var prometheusClient = &http.Client{Timeout: 10 * time.Second}

func queryCurves(ctx context.Context, prometheus, machine string) []Curve {
	end := time.Now()
	curves := make([]Curve, 0, len(curveQueries))
	for _, q := range curveQueries {
		curve := Curve{Title: q.title, Unit: q.unit, MinSpan: q.minSpan}
		values, err := queryRange(ctx, prometheus, fmt.Sprintf(q.query, machine), end.Add(-curveRange), end)
		if err != nil {
			curve.Error = err.Error()
		}
		curve.Values = values
		curves = append(curves, curve)
	}
	return curves
}

// queryRange asks prometheus for one series over time.
func queryRange(ctx context.Context, prometheus, query string, start, end time.Time) ([]float64, error) {
	params := url.Values{
		"query": {query},
		"start": {strconv.FormatInt(start.Unix(), 10)},
		"end":   {strconv.FormatInt(end.Unix(), 10)},
		"step":  {strconv.Itoa(int(curveStep.Seconds()))},
	}
	req, err := http.NewRequestWithContext(ctx, http.MethodGet, prometheus+"/api/v1/query_range?"+params.Encode(), nil)
	if err != nil {
		return nil, err
	}
	resp, err := prometheusClient.Do(req)
	if err != nil {
		return nil, err
	}
	defer resp.Body.Close()

	var answer struct {
		Status string `json:"status"`
		Error  string `json:"error"`
		Data   struct {
			Result []struct {
				Values [][2]any `json:"values"`
			} `json:"result"`
		} `json:"data"`
	}
	if err := json.NewDecoder(resp.Body).Decode(&answer); err != nil {
		return nil, err
	}
	if answer.Status != "success" {
		return nil, fmt.Errorf("prometheus: %s", answer.Error)
	}
	if len(answer.Data.Result) == 0 {
		return nil, fmt.Errorf("no data yet")
	}
	return parseValues(answer.Data.Result[0].Values), nil
}

// parseValues reads prometheus' [timestamp, "value"] pairs.
func parseValues(pairs [][2]any) []float64 {
	values := make([]float64, 0, len(pairs))
	for _, pair := range pairs {
		text, _ := pair[1].(string)
		value, err := strconv.ParseFloat(text, 64)
		// prometheus writes NaN when it divides by nothing
		if err != nil || math.IsNaN(value) || math.IsInf(value, 0) {
			continue
		}
		values = append(values, value)
	}
	return values
}

// Last is the newest value.
func (c Curve) Last() float64 {
	if len(c.Values) == 0 {
		return 0
	}
	return c.Values[len(c.Values)-1]
}

// Min is the lowest value.
func (c Curve) Min() float64 {
	if len(c.Values) == 0 {
		return 0
	}
	return slices.Min(c.Values)
}

// curveWidth and curveHeight are the svg viewBox the line is drawn in.
const (
	curveWidth  = 120
	curveHeight = 30
)

// Points places the values in the viewBox, the lowest value at the bottom.
// Percent curves keep 0 to 100, so a flat 50 % doesn't look like a peak.
// Narrower than MinSpan, the range reaches down from the highest value.
func (c Curve) Points() string {
	if len(c.Values) < 2 {
		return ""
	}
	low, high := slices.Min(c.Values), slices.Max(c.Values)
	if c.Unit == "%" {
		low, high = 0, 100
	}
	low = min(low, high-c.MinSpan)
	if high == low {
		high = low + 1
	}

	points := make([]string, len(c.Values))
	for i, v := range c.Values {
		x := float64(i) * curveWidth / float64(len(c.Values)-1)
		y := curveHeight - (v-low)/(high-low)*curveHeight
		points[i] = fmt.Sprintf("%.1f,%.1f", x, y)
	}
	return strings.Join(points, " ")
}

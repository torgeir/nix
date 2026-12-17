package main

import (
	"context"
	"encoding/json"
	"fmt"
	"sort"
	"strconv"
	"strings"
	"time"
)

type Pool struct {
	Name          string
	State         string
	Size          int64
	Allocated     int64
	Fragmentation int64 // percent
	// Errors counts read, write and checksum errors over all devices.
	Errors  int64
	Devices []Device
	// Status is zfs' own explanation when something needs attention.
	Status string
	Scrub  Scrub
}

type Device struct {
	Name  string
	State string
	Depth int
}

type Scrub struct {
	State  string // FINISHED, SCANNING or CANCELED, empty if never run
	End    time.Time
	Errors int64
}

type Dataset struct {
	Name  string
	Used  int64
	Avail int64
	// Quota is quota or refquota, 0 when the dataset has neither.
	Quota int64
}

// Limit is the most the dataset can grow to.
func (d Dataset) Limit() int64 {
	if d.Quota > 0 {
		return d.Quota
	}
	return d.Used + d.Avail
}

func collectPools(ctx context.Context) ([]Pool, error) {
	status, err := run(ctx, "zpool", "status", "-j", "-p")
	if err != nil {
		return nil, err
	}
	list, err := run(ctx, "zpool", "list", "-j", "-p")
	if err != nil {
		return nil, err
	}
	return parsePools(status, list)
}

func collectDatasets(ctx context.Context) ([]Dataset, error) {
	out, err := run(ctx, "zfs", "list", "-j", "-p", "-o", "name,used,avail,quota,refquota")
	if err != nil {
		return nil, err
	}
	return parseDatasets(out)
}

// zfsInt is a number zfs writes as a string, "-" means none.
type zfsInt int64

func (n *zfsInt) UnmarshalJSON(b []byte) error {
	var s string
	if err := json.Unmarshal(b, &s); err != nil {
		return err
	}
	v, err := parseZfsInt(s)
	*n = zfsInt(v)
	return err
}

func parseZfsInt(s string) (int64, error) {
	if s == "-" || s == "" {
		return 0, nil
	}
	return strconv.ParseInt(s, 10, 64)
}

type zfsProperties map[string]struct {
	Value string `json:"value"`
}

func (p zfsProperties) int(name string) (int64, error) {
	v, err := parseZfsInt(p[name].Value)
	if err != nil {
		return 0, fmt.Errorf("property %s: %w", name, err)
	}
	return v, nil
}

type zpoolVdev struct {
	Name           string               `json:"name"`
	State          string               `json:"state"`
	ReadErrors     zfsInt               `json:"read_errors"`
	WriteErrors    zfsInt               `json:"write_errors"`
	ChecksumErrors zfsInt               `json:"checksum_errors"`
	Vdevs          map[string]zpoolVdev `json:"vdevs"`
}

// parsePools combines `zpool status -j -p` and `zpool list -j -p`.
func parsePools(statusJSON, listJSON []byte) ([]Pool, error) {
	var status struct {
		Pools map[string]struct {
			Name      string               `json:"name"`
			State     string               `json:"state"`
			Status    string               `json:"status"`
			Vdevs     map[string]zpoolVdev `json:"vdevs"`
			ScanStats *struct {
				State   string `json:"state"`
				EndTime zfsInt `json:"end_time"`
				Errors  zfsInt `json:"errors"`
			} `json:"scan_stats"`
		} `json:"pools"`
	}
	if err := json.Unmarshal(statusJSON, &status); err != nil {
		return nil, fmt.Errorf("zpool status: %w", err)
	}
	var list struct {
		Pools map[string]struct {
			Properties zfsProperties `json:"properties"`
		} `json:"pools"`
	}
	if err := json.Unmarshal(listJSON, &list); err != nil {
		return nil, fmt.Errorf("zpool list: %w", err)
	}

	var pools []Pool
	for name, s := range status.Pools {
		pool := Pool{
			Name:   name,
			State:  s.State,
			Status: strings.TrimSpace(s.Status),
		}
		if root, ok := s.Vdevs[name]; ok {
			addDevices(&pool, root, 0)
		}
		if s.ScanStats != nil {
			pool.Scrub = Scrub{
				State:  s.ScanStats.State,
				End:    time.Unix(int64(s.ScanStats.EndTime), 0),
				Errors: int64(s.ScanStats.Errors),
			}
		}

		props := list.Pools[name].Properties
		var err error
		if pool.Size, err = props.int("size"); err != nil {
			return nil, err
		}
		if pool.Allocated, err = props.int("allocated"); err != nil {
			return nil, err
		}
		if pool.Fragmentation, err = props.int("fragmentation"); err != nil {
			return nil, err
		}
		pools = append(pools, pool)
	}
	sort.Slice(pools, func(i, j int) bool { return pools[i].Name < pools[j].Name })
	return pools, nil
}

// addDevices adds the vdev tree below the pool, depth first, and sums the
// errors of every device.
func addDevices(pool *Pool, vdev zpoolVdev, depth int) {
	pool.Errors += int64(vdev.ReadErrors + vdev.WriteErrors + vdev.ChecksumErrors)
	if depth > 0 {
		pool.Devices = append(pool.Devices, Device{Name: vdev.Name, State: vdev.State, Depth: depth})
	}
	names := make([]string, 0, len(vdev.Vdevs))
	for name := range vdev.Vdevs {
		names = append(names, name)
	}
	sort.Strings(names)
	for _, name := range names {
		addDevices(pool, vdev.Vdevs[name], depth+1)
	}
}

// parseDatasets reads `zfs list -j -p -o name,used,avail,quota,refquota`.
func parseDatasets(b []byte) ([]Dataset, error) {
	var list struct {
		Datasets map[string]struct {
			Properties zfsProperties `json:"properties"`
		} `json:"datasets"`
	}
	if err := json.Unmarshal(b, &list); err != nil {
		return nil, fmt.Errorf("zfs list: %w", err)
	}

	var datasets []Dataset
	for name, d := range list.Datasets {
		dataset := Dataset{Name: name}
		quota, err := d.Properties.int("quota")
		if err != nil {
			return nil, err
		}
		refquota, err := d.Properties.int("refquota")
		if err != nil {
			return nil, err
		}
		dataset.Quota = max(quota, refquota)
		if dataset.Used, err = d.Properties.int("used"); err != nil {
			return nil, err
		}
		if dataset.Avail, err = d.Properties.int("available"); err != nil {
			return nil, err
		}
		datasets = append(datasets, dataset)
	}
	sort.Slice(datasets, func(i, j int) bool { return datasets[i].Name < datasets[j].Name })
	return datasets, nil
}

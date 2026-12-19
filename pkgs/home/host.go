package main

import (
	"bufio"
	"fmt"
	"os"
	"path/filepath"
	"runtime"
	"strconv"
	"strings"
	"syscall"
)

// Host is load, memory, disk space and network right now. Prometheus
// keeps the history of these through node_exporter.
type Host struct {
	Load     [3]float64
	Threads  int
	MemTotal int64
	// MemAvailable counts the zfs cache above its minimum as available, as
	// zfs gives it back when programs need it. The kernel counts it as used.
	MemAvailable int64
	SwapTotal    int64
	SwapFree     int64
	Filesystems  []Filesystem
	Interfaces   []Interface
}

type Filesystem struct {
	Path string
	Size int64
	Free int64
}

type Interface struct {
	Name    string
	State   string // up, down, unknown
	RxBytes int64
	TxBytes int64
	Errors  int64
}

func readHost(filesystems, interfaces []string) (Host, error) {
	host := Host{Threads: runtime.NumCPU()}

	load, err := os.ReadFile("/proc/loadavg")
	if err != nil {
		return host, err
	}
	fields := strings.Fields(string(load))
	for i := range host.Load {
		host.Load[i], _ = strconv.ParseFloat(fields[i], 64)
	}

	meminfo, err := readMeminfo()
	if err != nil {
		return host, err
	}
	host.MemTotal = meminfo["MemTotal"]
	host.MemAvailable = meminfo["MemAvailable"] + readArcFree()
	host.SwapTotal = meminfo["SwapTotal"]
	host.SwapFree = meminfo["SwapFree"]

	for _, path := range filesystems {
		var stat syscall.Statfs_t
		if err := syscall.Statfs(path, &stat); err != nil {
			return host, fmt.Errorf("%s: %w", path, err)
		}
		host.Filesystems = append(host.Filesystems, Filesystem{
			Path: path,
			Size: int64(stat.Blocks) * stat.Bsize,
			Free: int64(stat.Bavail) * stat.Bsize,
		})
	}

	for _, name := range interfaces {
		host.Interfaces = append(host.Interfaces, readInterface(name))
	}
	return host, nil
}

// readMeminfo returns /proc/meminfo in bytes.
func readMeminfo() (map[string]int64, error) {
	f, err := os.Open("/proc/meminfo")
	if err != nil {
		return nil, err
	}
	defer f.Close()

	meminfo := map[string]int64{}
	scanner := bufio.NewScanner(f)
	for scanner.Scan() {
		fields := strings.Fields(scanner.Text())
		if len(fields) < 2 {
			continue
		}
		kib, err := strconv.ParseInt(fields[1], 10, 64)
		if err != nil {
			continue
		}
		meminfo[strings.TrimSuffix(fields[0], ":")] = kib * 1024
	}
	return meminfo, scanner.Err()
}

// readArcFree is how much the zfs cache can shrink, 0 without zfs.
func readArcFree() int64 {
	arcstats, err := os.ReadFile("/proc/spl/kstat/zfs/arcstats")
	if err != nil {
		return 0
	}
	return arcFree(string(arcstats))
}

// arcFree reads the cache's size and minimum from arcstats' "name type
// value" lines.
func arcFree(arcstats string) int64 {
	stats := map[string]int64{}
	for line := range strings.Lines(arcstats) {
		fields := strings.Fields(line)
		if len(fields) != 3 {
			continue
		}
		if v, err := strconv.ParseInt(fields[2], 10, 64); err == nil {
			stats[fields[0]] = v
		}
	}
	return max(0, stats["size"]-stats["c_min"])
}

// readInterface reads an interface from /sys. A missing interface is shown
// as such, not as an error.
func readInterface(name string) Interface {
	dir := filepath.Join("/sys/class/net", name)
	readInt := func(file string) int64 {
		b, _ := os.ReadFile(filepath.Join(dir, "statistics", file))
		v, _ := strconv.ParseInt(strings.TrimSpace(string(b)), 10, 64)
		return v
	}

	state, err := os.ReadFile(filepath.Join(dir, "operstate"))
	if err != nil {
		return Interface{Name: name, State: "missing"}
	}
	return Interface{
		Name:    name,
		State:   strings.TrimSpace(string(state)),
		RxBytes: readInt("rx_bytes"),
		TxBytes: readInt("tx_bytes"),
		Errors:  readInt("rx_errors") + readInt("tx_errors"),
	}
}

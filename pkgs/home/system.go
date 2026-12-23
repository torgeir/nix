package main

import (
	"fmt"
	"os"
	"path/filepath"
	"strconv"
	"strings"
	"time"
)

// System is the running nixos system and how it was booted.
type System struct {
	// NixosVersion looks like 27.05.20261201.c555305.
	NixosVersion string
	NixpkgsDate  time.Time
	Revision     string
	Generation   int
	// BootedGeneration is 0 when the booted system is no longer a generation.
	BootedGeneration int
	Generations      int
	Kernel           string
	// NextKernel is the kernel version a reboot would bring in, empty when
	// it is the running one.
	NextKernel string
	// RebootPending is true when the active system has another kernel,
	// initrd or kernel modules than the booted one.
	RebootPending bool
	Uptime        time.Duration
}

const (
	currentSystem = "/run/current-system"
	bootedSystem  = "/run/booted-system"
	profiles      = "/nix/var/nix/profiles"
)

func readSystem(revision string) (System, error) {
	system := System{Revision: revision}

	version, err := os.ReadFile(filepath.Join(currentSystem, "nixos-version"))
	if err != nil {
		return system, err
	}
	system.NixosVersion = strings.TrimSpace(string(version))
	system.NixpkgsDate, _ = parseNixpkgsDate(system.NixosVersion)

	if system.Generation, system.BootedGeneration, system.Generations, err = readGenerations(); err != nil {
		return system, err
	}

	kernel, err := os.ReadFile("/proc/sys/kernel/osrelease")
	if err != nil {
		return system, err
	}
	system.Kernel = strings.TrimSpace(string(kernel))

	for _, part := range []string{"kernel", "initrd", "kernel-modules"} {
		current, _ := os.Readlink(filepath.Join(currentSystem, part))
		booted, _ := os.Readlink(filepath.Join(bootedSystem, part))
		if current != booted {
			system.RebootPending = true
		}
	}
	if next := kernelVersion(currentSystem); system.RebootPending && next != system.Kernel {
		system.NextKernel = next
	}

	if system.Uptime, err = readUptime(); err != nil {
		return system, err
	}
	return system, nil
}

// RebootReason says what a pending reboot would bring in.
func (s System) RebootReason() string {
	if s.NextKernel != "" {
		return "ny kernel " + s.NextKernel
	}
	return "ny kernel eller initrd"
}

// kernelVersion reads the kernel version of a system from the one folder
// under its kernel-modules/lib/modules, like 6.18.68.
func kernelVersion(system string) string {
	entries, _ := os.ReadDir(filepath.Join(system, "kernel-modules", "lib", "modules"))
	if len(entries) != 1 {
		return ""
	}
	return entries[0].Name()
}

// parseNixpkgsDate reads the date nixpkgs was cut from a nixos version
// like 27.05.20261201.c555305.
func parseNixpkgsDate(version string) (time.Time, error) {
	parts := strings.Split(version, ".")
	if len(parts) < 3 {
		return time.Time{}, fmt.Errorf("unexpected nixos version %q", version)
	}
	return time.Parse("20060102", parts[2])
}

// readGenerations finds the active and booted generation numbers among the
// system-N-link profiles, and counts them.
func readGenerations() (active, booted, count int, err error) {
	activeLink, err := os.Readlink(filepath.Join(profiles, "system"))
	if err != nil {
		return 0, 0, 0, err
	}
	bootedTarget, err := os.Readlink(bootedSystem)
	if err != nil {
		return 0, 0, 0, err
	}

	links, err := filepath.Glob(filepath.Join(profiles, "system-*-link"))
	if err != nil {
		return 0, 0, 0, err
	}
	for _, link := range links {
		number, ok := generationNumber(filepath.Base(link))
		if !ok {
			continue
		}
		count++
		if filepath.Base(link) == activeLink {
			active = number
		}
		if target, _ := os.Readlink(link); target == bootedTarget {
			booted = number
		}
	}
	return active, booted, count, nil
}

// generationNumber reads 345 from system-345-link.
func generationNumber(link string) (int, bool) {
	number, err := strconv.Atoi(strings.TrimSuffix(strings.TrimPrefix(link, "system-"), "-link"))
	return number, err == nil
}

func readUptime() (time.Duration, error) {
	b, err := os.ReadFile("/proc/uptime")
	if err != nil {
		return 0, err
	}
	seconds, err := strconv.ParseFloat(strings.Fields(string(b))[0], 64)
	if err != nil {
		return 0, err
	}
	return time.Duration(seconds) * time.Second, nil
}

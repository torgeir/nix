package main

import (
	"encoding/json"
	"fmt"
	"os"
	"path/filepath"
	"sort"
	"time"
)

// Disk is the SMART health of one disk, as smartctl last measured it.
type Disk struct {
	Device       string
	Model        string
	Passed       bool
	Temperature  int64
	WearPercent  int64
	PowerOnHours int64
	// Problems sums the counters that should stay at zero: reallocated,
	// pending and uncorrectable sectors on sata, media errors and critical
	// warnings on nvme.
	Problems int64
	Measured time.Time
}

// readDisks reads the json files the root timer writes with
// `smartctl -j -a`, one per disk. smartctl needs root, this app does not.
func readDisks(dir string) ([]Disk, error) {
	paths, err := filepath.Glob(filepath.Join(dir, "*.json"))
	if err != nil {
		return nil, err
	}
	if len(paths) == 0 {
		return nil, fmt.Errorf("no smartctl output in %s yet", dir)
	}
	var disks []Disk
	for _, path := range paths {
		b, err := os.ReadFile(path)
		if err != nil {
			return nil, err
		}
		disk, err := parseDisk(b)
		if err != nil {
			return nil, fmt.Errorf("%s: %w", path, err)
		}
		disks = append(disks, disk)
	}
	sort.Slice(disks, func(i, j int) bool { return disks[i].Device < disks[j].Device })
	return disks, nil
}

// sataProblemAttributes are the ATA attributes counted as problems.
var sataProblemAttributes = map[int]bool{
	5:   true, // reallocated sectors
	187: true, // uncorrectable errors
	197: true, // pending sectors
	198: true, // offline uncorrectable
}

func parseDisk(b []byte) (Disk, error) {
	var smart struct {
		Device struct {
			Name string `json:"name"`
		} `json:"device"`
		ModelName   string `json:"model_name"`
		SmartStatus *struct {
			Passed bool `json:"passed"`
		} `json:"smart_status"`
		Temperature struct {
			Current int64 `json:"current"`
		} `json:"temperature"`
		EnduranceUsed struct {
			CurrentPercent int64 `json:"current_percent"`
		} `json:"endurance_used"`
		PowerOnTime struct {
			Hours int64 `json:"hours"`
		} `json:"power_on_time"`
		LocalTime struct {
			TimeT int64 `json:"time_t"`
		} `json:"local_time"`
		ATAAttributes struct {
			Table []struct {
				ID  int `json:"id"`
				Raw struct {
					Value int64 `json:"value"`
				} `json:"raw"`
			} `json:"table"`
		} `json:"ata_smart_attributes"`
		NVMeLog *struct {
			CriticalWarning int64 `json:"critical_warning"`
			MediaErrors     int64 `json:"media_errors"`
		} `json:"nvme_smart_health_information_log"`
	}
	if err := json.Unmarshal(b, &smart); err != nil {
		return Disk{}, err
	}
	if smart.SmartStatus == nil {
		return Disk{}, fmt.Errorf("smartctl could not read the health of %s", smart.Device.Name)
	}

	disk := Disk{
		Device:       smart.Device.Name,
		Model:        smart.ModelName,
		Passed:       smart.SmartStatus.Passed,
		Temperature:  smart.Temperature.Current,
		WearPercent:  smart.EnduranceUsed.CurrentPercent,
		PowerOnHours: smart.PowerOnTime.Hours,
		Measured:     time.Unix(smart.LocalTime.TimeT, 0),
	}
	for _, attribute := range smart.ATAAttributes.Table {
		if sataProblemAttributes[attribute.ID] {
			disk.Problems += attribute.Raw.Value
		}
	}
	if smart.NVMeLog != nil {
		disk.Problems += smart.NVMeLog.MediaErrors
		if smart.NVMeLog.CriticalWarning != 0 {
			disk.Problems++
		}
	}
	return disk, nil
}

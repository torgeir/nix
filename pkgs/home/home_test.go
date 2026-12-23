package main

import (
	"errors"
	"io/fs"
	"net/http"
	"net/http/httptest"
	"net/url"
	"os"
	"strings"
	"testing"
	"time"
)

// The testdata is real output from tank, saved 2026-12-17. It is in
// .gitignore so it never leaves the machine, so the tests that need it skip
// themselves in the nix build.

func readTestdata(t *testing.T, name string) []byte {
	t.Helper()
	b, err := os.ReadFile("testdata/" + name)
	if errors.Is(err, fs.ErrNotExist) {
		t.Skip("no testdata, it stays local")
	}
	if err != nil {
		t.Fatal(err)
	}
	return b
}

func TestParsePools(t *testing.T) {
	pools, err := parsePools(readTestdata(t, "zpool-status.json"), readTestdata(t, "zpool-list.json"))
	if err != nil {
		t.Fatal(err)
	}
	if len(pools) != 1 {
		t.Fatalf("got %d pools, want 1", len(pools))
	}
	pool := pools[0]
	if pool.Name != "fast" || pool.State != "ONLINE" || pool.Errors != 0 {
		t.Errorf("got %+v", pool)
	}
	if pool.Size != 3985729650688 || pool.Fragmentation != 10 {
		t.Errorf("size %d fragmentation %d", pool.Size, pool.Fragmentation)
	}
	// the mirror and its two disks
	if len(pool.Devices) != 3 || pool.Devices[0].Name != "mirror-0" || pool.Devices[1].Depth != 2 {
		t.Errorf("devices %+v", pool.Devices)
	}
	if pool.Scrub.State != "FINISHED" || pool.Scrub.End.Unix() != 1797216153 {
		t.Errorf("scrub %+v", pool.Scrub)
	}
}

func TestParseDatasets(t *testing.T) {
	datasets, err := parseDatasets(readTestdata(t, "zfs-list.json"))
	if err != nil {
		t.Fatal(err)
	}
	byName := map[string]Dataset{}
	for _, d := range datasets {
		byName[d.Name] = d
	}

	shared := byName["fast/shared"]
	if shared.Quota != 1649267441664 || shared.Limit() != shared.Quota {
		t.Errorf("fast/shared %+v", shared)
	}
	// refquota counts as a quota
	if subvol := byName["fast/subvol-100-disk-0"]; subvol.Quota != 8589934592 {
		t.Errorf("subvol %+v", subvol)
	}
	// no quota, limited by the pool
	if vm := byName["fast/vm-102-disk-0"]; vm.Quota != 0 || vm.Limit() != vm.Used+vm.Avail {
		t.Errorf("vm %+v", vm)
	}
}

func TestParseDisk(t *testing.T) {
	sata, err := parseDisk(readTestdata(t, "smartctl-sata.json"))
	if err != nil {
		t.Fatal(err)
	}
	if !sata.Passed || sata.Temperature != 31 || sata.WearPercent != 1 || sata.Problems != 0 || sata.PowerOnHours != 25401 {
		t.Errorf("sata %+v", sata)
	}

	nvme, err := parseDisk(readTestdata(t, "smartctl-nvme.json"))
	if err != nil {
		t.Fatal(err)
	}
	if !nvme.Passed || nvme.Temperature != 32 || nvme.WearPercent != 3 || nvme.Problems != 0 {
		t.Errorf("nvme %+v", nvme)
	}

	if _, err := parseDisk([]byte(`{"device":{"name":"/dev/sdx"}}`)); err == nil {
		t.Error("want an error when smartctl has no health status")
	}
}

func TestParseUnits(t *testing.T) {
	units := parseUnits(string(readTestdata(t, "systemctl-show.txt")))
	if len(units) != 4 {
		t.Fatalf("got %d units, want 4", len(units))
	}
	ha := units[1]
	if ha.Name != "podman-ha.service" || !ha.Loaded || ha.Active != "active" || ha.Since.Unix() != 1797519362 {
		t.Errorf("ha %+v", ha)
	}
	missing := units[3]
	if missing.Loaded || missing.Healthy() || !missing.Since.IsZero() {
		t.Errorf("missing %+v", missing)
	}
}

func TestParseNixpkgsDate(t *testing.T) {
	date, err := parseNixpkgsDate("27.05.20261201.c555305")
	if err != nil {
		t.Fatal(err)
	}
	if date.Format("2006-01-02") != "2026-12-01" {
		t.Errorf("got %s", date)
	}
}

// TestPage renders the page, the parts that reload and the metrics from a
// snapshot of the testdata, to catch template errors.
func TestPage(t *testing.T) {
	pools, _ := parsePools(readTestdata(t, "zpool-status.json"), readTestdata(t, "zpool-list.json"))
	datasets, _ := parseDatasets(readTestdata(t, "zfs-list.json"))
	disk, _ := parseDisk(readTestdata(t, "smartctl-sata.json"))
	nixpkgs, _ := parseNixpkgsDate("27.05.20261201.c555305")
	tank := &Snapshot{
		Machine: "tank",
		Taken:   time.Now(),
		Links: []Link{
			{LinkTo: LinkTo{Name: "ha", URL: "https://ha.example/"}, Up: true, Status: "200 OK", CertExpiry: time.Now().Add(10*24*time.Hour + time.Hour)},
			{LinkTo: LinkTo{Name: "hello", URL: "https://hello.example/", Last: true}, Up: true, Status: "200 OK"},
			{LinkTo: LinkTo{Name: "home", URL: "https://home.example/"}, Up: true, Status: "200 OK"},
		},
		Pools:    pools,
		Datasets: datasets,
		Disks:    []Disk{disk},
		Units:    parseUnits(string(readTestdata(t, "systemctl-show.txt"))),
		System:   System{NixosVersion: "27.05.20261201.c555305", NixpkgsDate: nixpkgs, Generation: 345, BootedGeneration: 344, Generations: 5, Kernel: "6.18.66", NextKernel: "6.18.68", RebootPending: true},
		Host: Host{
			MemTotal:    64 << 30,
			Filesystems: []Filesystem{{Path: "/", Size: 100, Free: 60}},
			Interfaces:  []Interface{{Name: "eno1", State: "up"}, {Name: "eno9", State: "missing"}},
		},
		Errors: []string{"smart: no smartctl output yet"},
	}
	overview := &Overview{Machines: []MachineView{
		{Name: "tank", Snapshot: tank, Curves: []Curve{
			{Title: "CPU", Unit: "%", Values: []float64{1, 5, 3}},
			{Title: "Varmest", Unit: "°C", Error: "no data yet"},
		}},
		{Name: "torgnix", Error: "connection refused"},
	}}

	for i := range overview.Machines {
		overview.Machines[i].Alerts = findAlerts(overview.Machines[i])
	}

	st := &state{icons: NewIcons()}
	st.own.Store(tank)
	st.overview.Store(overview)
	handler, err := routes(st)
	if err != nil {
		t.Fatal(err)
	}

	get := func(path string) string {
		t.Helper()
		rec := httptest.NewRecorder()
		handler.ServeHTTP(rec, httptest.NewRequest(http.MethodGet, path, nil))
		if rec.Code != http.StatusOK {
			t.Fatalf("%s: %d %s", path, rec.Code, rec.Body)
		}
		return rec.Body.String()
	}

	page := get("/")
	for _, want := range []string{"fast/shared", "podman-ha.service", "Samsung SSD 870 EVO 4TB", "venter, ny kernel 6.18.68", "10 dager", "innsamlingen feiler: smart: no smartctl output yet", "<polyline", "min 1,00 %", `href="/m/tank" class="active"`} {
		if !strings.Contains(page, want) {
			t.Errorf("page is missing %q", want)
		}
	}
	rec := httptest.NewRecorder()
	req := httptest.NewRequest(http.MethodGet, "/tiles", nil)
	req.Host = "home.example"
	handler.ServeHTTP(rec, req)
	// the tile for the page itself comes first, the ones marked last last
	tiles := rec.Body.String()
	home, ha, hello := strings.Index(tiles, "<span>home</span>"), strings.Index(tiles, "<span>ha</span>"), strings.Index(tiles, "<span>hello</span>")
	if home < 0 || ha < 0 || hello < 0 || !(home < ha && ha < hello) {
		t.Errorf("tiles should be home, ha, hello on home.example, got positions %d %d %d", home, ha, hello)
	}
	if torgnix := get("/m/torgnix"); !strings.Contains(torgnix, `href="/m/torgnix" class="active"`) {
		t.Error("the torgnix tab should be open on /m/torgnix")
	}
	get("/machine/tank")
	if torgnix := get("/machine/torgnix"); !strings.Contains(torgnix, "Svarer ikke: connection refused") {
		t.Error("an unreachable peer should say so")
	}
	get("/static/htmx-2.0.4.min.js")

	metrics := get("/metrics")
	for _, want := range []string{`home_zpool_online{pool="fast"} 1`, `home_unit_healthy{unit="podman-ha.service"} 1`, `home_nixos_reboot_pending 1`} {
		if !strings.Contains(metrics, want) {
			t.Errorf("metrics are missing %q", want)
		}
	}

	if !strings.Contains(get("/snapshot.json"), `"Machine":"tank"`) {
		t.Error("snapshot.json should hold this machine's snapshot")
	}
}

func TestLogsURL(t *testing.T) {
	if got := logService(Unit{Name: "podman-radicale.service", Container: "radicale"}); got != "radicale" {
		t.Errorf("container: got %q", got)
	}
	if got := logService(Unit{Name: "nginx.service"}); got != "nginx" {
		t.Errorf("unit: got %q", got)
	}

	link := logsURL("https://metrics.example/", "loki", "tank", "nginx")
	u, err := url.Parse(link)
	if err != nil {
		t.Fatal(err)
	}
	if u.Host != "metrics.example" || u.Path != "/explore" {
		t.Errorf("got %s", link)
	}
	panes := u.Query().Get("panes")
	if !strings.Contains(panes, `{host=\"tank\", service=\"nginx\"}`) {
		t.Errorf("panes: %s", panes)
	}
	if !strings.Contains(panes, `"uid":"loki"`) {
		t.Errorf("panes: %s", panes)
	}
}

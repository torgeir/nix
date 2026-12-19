package main

import (
	"context"
	"net/http"
	"net/http/httptest"
	"net/url"
	"reflect"
	"strings"
	"testing"
)

func TestFindIcons(t *testing.T) {
	page, _ := url.Parse("https://service.example/login")
	html := `<head>
<link rel="icon" href="/static/favicon.ico">
<link rel="mask-icon" href="/static/mask.svg" color="#fff">
<link href="touch.png" rel="apple-touch-icon">
<link rel="stylesheet" href="/style.css">
</head>`
	got := findIcons(page, html)
	want := []string{"https://service.example/touch.png", "https://service.example/static/favicon.ico"}
	if !reflect.DeepEqual(got, want) {
		t.Errorf("got %v, want %v", got, want)
	}
}

func TestCurvePoints(t *testing.T) {
	percent := Curve{Unit: "%", Values: []float64{0, 50, 100}}
	if got := percent.Points(); got != "0.0,30.0 60.0,15.0 120.0,0.0" {
		t.Errorf("percent curve: %s", got)
	}
	// other units span from their lowest to their highest value
	temperature := Curve{Unit: "°C", Values: []float64{30, 40}}
	if got := temperature.Points(); got != "0.0,30.0 120.0,0.0" {
		t.Errorf("temperature curve: %s", got)
	}
	// 61 to 63 is drawn in the top tenth of a 20 degree span, not full height
	narrow := Curve{Unit: "°C", MinSpan: 20, Values: []float64{61, 63}}
	if got := narrow.Points(); got != "0.0,3.0 120.0,0.0" {
		t.Errorf("narrow curve: %s", got)
	}
	if got := narrow.Min(); got != 61 {
		t.Errorf("min: %v", got)
	}
	if got := (Curve{Values: []float64{1}}).Points(); got != "" {
		t.Errorf("one value can't be a line: %s", got)
	}
}

func TestParseValues(t *testing.T) {
	got := parseValues([][2]any{{1797500000.0, "1.5"}, {1797500600.0, "NaN"}, {1797501200.0, "2"}})
	if !reflect.DeepEqual(got, []float64{1.5, 2}) {
		t.Errorf("got %v", got)
	}
}

func TestFormatLabels(t *testing.T) {
	if got := formatLabels([]string{"link", `a"b`}); !strings.Contains(got, `link="a\"b"`) {
		t.Errorf("got %s", got)
	}
}

func TestShortImage(t *testing.T) {
	if got := shortImage("redis:6.2-alpine@sha256:80cc8518800438c684a53ed829c621c94afd1087"); got != "redis:6.2-alpine@sha256:80cc851880" {
		t.Errorf("got %s", got)
	}
	if got := shortImage("docker.io/traefik/whoami:v1.12.0"); got != "docker.io/traefik/whoami:v1.12.0" {
		t.Errorf("got %s", got)
	}
}

func TestFetchIconSkipsLogin(t *testing.T) {
	login := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		if r.URL.Path == "/login.png" {
			w.Write([]byte("\x89PNG\r\n\x1a\nlogin"))
			return
		}
		w.Write([]byte(`<link rel="icon" href="/login.png">`))
	}))
	defer login.Close()
	service := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		http.Redirect(w, r, login.URL+"/", http.StatusFound)
	}))
	defer service.Close()

	if _, ok := fetchIcon(context.Background(), LinkTo{URL: service.URL + "/"}); ok {
		t.Error("took the login's icon")
	}
}

func TestIconURLChangesWithIcon(t *testing.T) {
	icons := NewIcons()
	if got := icons.URL("music"); got != "" {
		t.Errorf("url without an icon: %q", got)
	}
	icons.icons["music"] = Icon{ContentType: "image/png", Body: []byte("old")}
	old := icons.URL("music")
	icons.icons["music"] = Icon{ContentType: "image/png", Body: []byte("new")}
	if now := icons.URL("music"); now == old || !strings.HasPrefix(now, "/icon/music?v=") {
		t.Errorf("url %q after %q", now, old)
	}
}

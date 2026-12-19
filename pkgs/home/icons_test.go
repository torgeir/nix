package main

import (
	"testing"
	"time"
)

func TestIconTriedAgainSoonThenLess(t *testing.T) {
	icons := NewIcons()
	ago := func(d time.Duration) { icons.tried["x"] = time.Now().Add(-d) }

	if !icons.shouldTry("x") {
		t.Fatal("not tried at first")
	}
	if icons.shouldTry("x") {
		t.Fatal("tried again at once")
	}
	ago(time.Minute)
	if !icons.shouldTry("x") {
		t.Fatal("not tried again after a minute")
	}
	ago(time.Minute)
	if icons.shouldTry("x") {
		t.Fatal("tried again after a minute the second time, should wait two")
	}
	ago(2 * time.Minute)
	if !icons.shouldTry("x") {
		t.Fatal("not tried again after two minutes")
	}
	icons.wait["x"] = time.Hour
	icons.shouldTry("x")
	if icons.wait["x"] != time.Hour {
		t.Fatalf("wait grew past an hour: %v", icons.wait["x"])
	}
}

package main

import "testing"

func TestArcFree(t *testing.T) {
	arcstats := `13 1 0x01 147 39984 1234 5678
name                            type data
c_min                           4    2028106112
c_max                           4    63825653760
size                            4    48813433792
`
	if got := arcFree(arcstats); got != 48813433792-2028106112 {
		t.Errorf("got %d", got)
	}
	// a cache below its minimum has nothing to give back
	if got := arcFree("c_min 4 2000\nsize 4 1000\n"); got != 0 {
		t.Errorf("below minimum: %d", got)
	}
}

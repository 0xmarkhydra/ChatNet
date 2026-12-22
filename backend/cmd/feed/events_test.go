package main

import "testing"

func TestValidRSVPStatus(t *testing.T) {
	for _, st := range []string{"going", "interested", "declined"} {
		if !validRSVPStatus(st) {
			t.Errorf("expected status %q to be valid", st)
		}
	}
	for _, st := range []string{"", "maybe", "yes"} {
		if validRSVPStatus(st) {
			t.Errorf("expected status %q to be invalid", st)
		}
	}
}

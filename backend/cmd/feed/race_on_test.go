//go:build race

package main

// raceEnabled lets timing-based tests skip under the race detector, which
// slows execution several times and breaks their latency budgets.
const raceEnabled = true

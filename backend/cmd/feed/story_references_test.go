package main

import (
	"reflect"
	"strings"
	"testing"
)

func TestParseStoryReferenceIDs(t *testing.T) {
	ids, ok := parseStoryReferenceIDs("101,29,101,2")
	if !ok || !reflect.DeepEqual(ids, []int64{101, 29, 2}) {
		t.Fatalf("unexpected IDs: %v (%v)", ids, ok)
	}
	for _, input := range []string{"", "0", "-1", "01", "+1", " 1", "1,", "1,,2", "9223372036854775808", strings.Repeat("1,", 50)+"1"} {
		if _, valid := parseStoryReferenceIDs(input); valid {
			t.Errorf("accepted invalid input %q", input)
		}
	}
	if _, valid := parseStoryReferenceIDs(strings.Repeat("1,", 49)+"1"); !valid {
		t.Fatal("rejected valid 50-ID batch")
	}
}

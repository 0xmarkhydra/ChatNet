package marketplace

import (
	"strings"
	"unicode/utf8"
)

// ProductFilters contains the optional textual marketplace listing filters.
// Price ranges, cursor parsing and storage queries remain in the adapter.
type ProductFilters struct {
	Category, Query, City, District, Condition string
}

// NormalizeProductFilters preserves the existing whitespace and validation
// rules without changing the query or its ranking semantics.
func NormalizeProductFilters(f ProductFilters) (ProductFilters, bool) {
	f.Category = strings.TrimSpace(f.Category)
	f.Query = strings.TrimSpace(f.Query)
	f.City = strings.TrimSpace(f.City)
	f.District = strings.TrimSpace(f.District)
	f.Condition = strings.TrimSpace(f.Condition)
	ok := (f.Category == "" || ValidCategory(f.Category)) &&
		utf8.RuneCountInString(f.Query) <= 120 && !strings.ContainsRune(f.Query, 0) &&
		ValidArea(f.City) && ValidArea(f.District) &&
		(f.Condition == "" || ValidCondition(f.Condition))
	return f, ok
}

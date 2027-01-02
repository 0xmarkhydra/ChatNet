package marketplace

import (
	"strings"
	"unicode/utf8"
)

// ProductDraft holds the optional business fields of a create or update.
// Media validation and persistence remain in the adapter.
type ProductDraft struct {
	Title, Description, PriceUnit, Category, Condition, City, District *string
	PriceAmount                                                        *int64
	Stock                                                              *int
}

func validPriceUnit(unit string) bool {
	if len(unit) < 2 || len(unit) > 16 {
		return false
	}
	for i := 0; i < len(unit); i++ {
		if unit[i] < 'A' || unit[i] > 'Z' {
			return false
		}
	}
	return true
}

// NormalizeProductDraft retains the existing optional-field contract and
// normalizes the provided values in place before validating them.
func NormalizeProductDraft(d ProductDraft) bool {
	for _, v := range []*string{d.Title, d.Category, d.Condition, d.City, d.District} {
		if v != nil {
			*v = strings.TrimSpace(*v)
		}
	}
	if d.PriceUnit != nil {
		*d.PriceUnit = strings.ToUpper(strings.TrimSpace(*d.PriceUnit))
	}
	if d.Title != nil {
		n := utf8.RuneCountInString(*d.Title)
		if !utf8.ValidString(*d.Title) || n < 2 || n > 160 {
			return false
		}
	}
	if d.Description != nil && (!utf8.ValidString(*d.Description) || utf8.RuneCountInString(*d.Description) > 4000) {
		return false
	}
	if d.PriceAmount != nil && *d.PriceAmount <= 0 {
		return false
	}
	if d.PriceUnit != nil && !validPriceUnit(*d.PriceUnit) {
		return false
	}
	if d.Stock != nil && (*d.Stock < 0 || *d.Stock > 1000000) {
		return false
	}
	return (d.Category == nil || ValidCategory(*d.Category)) &&
		(d.Condition == nil || ValidCondition(*d.Condition)) &&
		(d.City == nil || ValidArea(*d.City)) &&
		(d.District == nil || ValidArea(*d.District))
}

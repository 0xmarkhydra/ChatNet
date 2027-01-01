package main

import (
	"bytes"
	"encoding/binary"
	"encoding/json"
	"io"
	"math"
	"math/big"
	"net/http/httptest"
	"net/url"
	"slices"
	"strings"
	"testing"

	"chatnet/cmd/feed/internal/marketplace"
)

func quoteFuzzSeed83(lines ...marketplace.QuoteLine) []byte {
	units := []string{"VND", "USD", "JPY", "", "X", "¥", "TEST", "OTHER"}
	b := make([]byte, 0, len(lines)*17)
	for _, l := range lines {
		b = binary.LittleEndian.AppendUint64(b, uint64(l.Price))
		b = binary.LittleEndian.AppendUint32(b, uint32(l.Stock))
		b = binary.LittleEndian.AppendUint32(b, uint32(l.Quantity))
		u := slices.Index(units, l.Unit)
		if u < 0 {
			u = 0
		}
		b = append(b, byte(u))
	}
	return b
}

func FuzzMarketQuoteExact(f *testing.F) {
	f.Add([]byte{})
	f.Add(quoteFuzzSeed83(marketplace.QuoteLine{Price: math.MaxInt64, Unit: "VND", Stock: 1, Quantity: 1}))
	f.Add(quoteFuzzSeed83(marketplace.QuoteLine{Price: math.MaxInt64, Unit: "VND", Stock: 2, Quantity: 2}))
	f.Add(quoteFuzzSeed83(marketplace.QuoteLine{Price: math.MaxInt64, Unit: "VND", Stock: 1, Quantity: 1}, marketplace.QuoteLine{Price: 1, Unit: "VND", Stock: 1, Quantity: 1}))
	f.Add(quoteFuzzSeed83(marketplace.QuoteLine{Price: 1, Unit: "USD", Stock: 99, Quantity: 99}, marketplace.QuoteLine{Price: 1, Unit: "VND", Stock: 1, Quantity: 1}))
	f.Add(quoteFuzzSeed83(marketplace.QuoteLine{Price: 1, Unit: "VND", Stock: 100, Quantity: 100}))
	f.Add(quoteFuzzSeed83(marketplace.QuoteLine{Price: math.MinInt64, Unit: "VND", Stock: 99, Quantity: 1}))
	f.Add(quoteFuzzSeed83(marketplace.QuoteLine{Price: 9007199254740993, Unit: "VND", Stock: 99, Quantity: 99}))
	f.Fuzz(func(t *testing.T, raw []byte) {
		const width = 17
		n := min(len(raw)/width, 64)
		units := []string{"VND", "USD", "JPY", "", "X", "¥", "TEST", "OTHER"}
		lines := make([]marketplace.QuoteLine, 0, n)
		normalized := make([]marketplace.QuoteLine, 0, n)
		for i := 0; i < n; i++ {
			b := raw[i*width : (i+1)*width]
			price := binary.LittleEndian.Uint64(b)
			stock := binary.LittleEndian.Uint32(b[8:])
			qty := binary.LittleEndian.Uint32(b[12:])
			l := marketplace.QuoteLine{ID: int64(i + 1), Price: int64(price), Stock: int(int32(stock)), Quantity: int(int32(qty)), Unit: units[int(b[16])%len(units)]}
			lines = append(lines, l)
			// A second lane deliberately covers successful multi-line quotes.
			q := int(qty%99) + 1
			normalized = append(normalized, marketplace.QuoteLine{ID: l.ID, Price: int64(price%1000000000000) + 1, Stock: q + int(stock%1000), Quantity: q, Unit: "VND"})
		}
		for _, caseLines := range [][]marketplace.QuoteLine{lines, normalized} {
			before := slices.Clone(caseLines)
			wantTotal := big.NewInt(0)
			wantUnit, wantErr := "", ""
			if len(caseLines) == 0 {
				wantErr = "empty cart"
			} else {
				wantUnit = caseLines[0].Unit
				for _, l := range caseLines {
					if l.Price <= 0 || l.Quantity < 1 || l.Quantity > 99 || l.Quantity > l.Stock || l.Unit != wantUnit {
						wantErr = "unavailable items"
						break
					}
					amount := new(big.Int).Mul(big.NewInt(l.Price), big.NewInt(int64(l.Quantity)))
					wantTotal.Add(wantTotal, amount)
					if !wantTotal.IsInt64() {
						wantErr = "overflow"
						break
					}
				}
			}
			got, unit, err := marketplace.Quote(caseLines)
			if wantErr != "" {
				if err == nil || err.Error() != wantErr || got != 0 || unit != "" {
					t.Fatalf("invalid quote accepted or wrong error")
				}
			} else if err != nil || got != wantTotal.Int64() || unit != wantUnit {
				t.Fatalf("exact quote mismatch")
			}
			if !slices.Equal(caseLines, before) {
				t.Fatal("quote mutated input")
			}
		}
	})
}

// Checkout can process a 200-line basket; verify its exact quote independently
// of smaller randomized inputs and cover the final line at the amount limit.
func TestMarketQuoteLargeBasketBoundaries(t *testing.T) {
	const lineCount = 200
	lines := make([]marketplace.QuoteLine, lineCount)
	for i := range lines {
		lines[i] = marketplace.QuoteLine{ID: int64(i + 1), Price: 1, Unit: "VND", Stock: 99, Quantity: 99}
	}
	last := &lines[lineCount-1]
	last.Price = math.MaxInt64 - int64((lineCount-1)*99)
	last.Stock, last.Quantity = 1, 1
	for _, tc := range []struct {
		name    string
		change  func([]marketplace.QuoteLine)
		want    int64
		wantErr string
	}{
		{"exact_total", func([]marketplace.QuoteLine) {}, math.MaxInt64, ""},
		{"one_below_total", func(v []marketplace.QuoteLine) { v[lineCount-1].Price-- }, math.MaxInt64 - 1, ""},
		{"reversed_exact_total", func(v []marketplace.QuoteLine) { slices.Reverse(v) }, math.MaxInt64, ""},
		{"one_above_total", func(v []marketplace.QuoteLine) { v[lineCount-1].Price++ }, 0, "overflow"},
		{"last_line_quantity_limit", func(v []marketplace.QuoteLine) { v[lineCount-1].Quantity, v[lineCount-1].Stock = 100, 100 }, 0, "unavailable items"},
		{"last_line_stock_shortage", func(v []marketplace.QuoteLine) { v[lineCount-1].Stock = 0 }, 0, "unavailable items"},
		{"last_line_different_currency", func(v []marketplace.QuoteLine) { v[lineCount-1].Unit = "USD" }, 0, "unavailable items"},
		{"large_exact_quantity", func(v []marketplace.QuoteLine) {
			v[lineCount-1].Price, v[lineCount-1].Quantity, v[lineCount-1].Stock = 9007199254740993, 99, 99
		}, 891712726219378008, ""},
	} {
		t.Run(tc.name, func(t *testing.T) {
			input := slices.Clone(lines)
			tc.change(input)
			before := slices.Clone(input)
			total, unit, err := marketplace.Quote(input)
			if tc.wantErr != "" {
				if err == nil || err.Error() != tc.wantErr || total != 0 || unit != "" {
					t.Fatalf("quote error mismatch: total=%d unit=%q err=%v", total, unit, err)
				}
			} else if err != nil || total != tc.want || unit != "VND" {
				t.Fatalf("quote mismatch: total=%d unit=%q err=%v", total, unit, err)
			}
			if !slices.Equal(input, before) {
				t.Fatal("quote changed basket")
			}
		})
	}
}

func positiveDecimal83(s string) (int64, bool) {
	if len(s) == 0 {
		return 0, false
	}
	start := 0
	if s[0] == '+' {
		start = 1
	}
	if start == len(s) {
		return 0, false
	}
	for i := start; i < len(s); i++ {
		if s[i] < '0' || s[i] > '9' {
			return 0, false
		}
	}
	v, ok := new(big.Int).SetString(s, 10)
	if !ok || v.Sign() <= 0 || !v.IsInt64() {
		return 0, false
	}
	return v.Int64(), true
}
func FuzzMarketPageIDParity(f *testing.F) {
	for _, x := range [][3]string{{"", "", "1"}, {"+0002", "050", "+9223372036854775807"}, {"9223372036854775808", "1", "9223372036854775808"}, {"0", "0", "0"}, {"-1", "-1", "-1"}, {"1", "51", "1"}, {" 1", " 1", " 1"}, {"١", "１", "1e2"}, {"+", "+", "+033"}, {"9223372036854775807", "50", "-0"}} {
		f.Add(x[0], x[1], x[2])
	}
	f.Fuzz(func(t *testing.T, before, limit, id string) {
		if len(before) > 256 || len(limit) > 256 || len(id) > 256 {
			return
		}
		q := url.Values{"before": {before}, "limit": {limit}}
		r := httptest.NewRequest("GET", "/api/marketplace/orders?"+q.Encode(), nil)
		r.SetPathValue("id", id)
		wb, wl, valid := int64(math.MaxInt64), int64(30), true
		if before != "" {
			var ok bool
			wb, ok = positiveDecimal83(before)
			valid = ok
		}
		if limit != "" {
			var ok bool
			wl, ok = positiveDecimal83(limit)
			valid = valid && ok && wl <= 50
		}
		b, l, ok := marketPage(r)
		if ok != valid || valid && (b != wb || int64(l) != wl) || !valid && (b != 0 || l != 0) {
			t.Fatal("pagination contract mismatch")
		}
		wantID, wantOK := positiveDecimal83(id)
		actualID, actualOK := marketID(r)
		if wantOK != actualOK || wantOK && actualID != wantID {
			t.Fatal("ID contract mismatch")
		}
	})
}

// A short-read body models streaming requests without a known Content-Length.
type marketShortReader struct{ io.Reader }

func (r marketShortReader) Read(b []byte) (int, error) {
	return r.Reader.Read(b[:min(len(b), 17)])
}

func TestMarketBodyByteBoundary83(t *testing.T) {
	const prefix = `{"quantity":1}`
	for _, tc := range []struct {
		name, body string
		ok         bool
	}{
		{"normal", prefix, true},
		{"exact-limit", prefix + strings.Repeat(" ", 32768-len(prefix)), true},
		{"one-over", prefix + strings.Repeat(" ", 32769-len(prefix)), false},
		{"junk-beyond-reader", prefix + strings.Repeat(" ", 32769-len(prefix)) + "{}", false},
		{"trailing-object", prefix + "{}", false},
		{"unknown", `{"quantity":1,"unknown":2}`, false},
	} {
		t.Run(tc.name, func(t *testing.T) {
			var dst struct {
				Quantity int `json:"quantity"`
			}
			for _, streaming := range []bool{false, true} {
				var body io.Reader = strings.NewReader(tc.body)
				if streaming {
					body = marketShortReader{body}
				}
				r := httptest.NewRequest("POST", "/api/marketplace/cart/1", body)
				if streaming && r.ContentLength != -1 {
					t.Fatal("expected unknown length")
				}
				w := httptest.NewRecorder()
				dst.Quantity = 0
				ok := marketBody(w, r, &dst)
				if ok != tc.ok || !ok && w.Code != 400 || ok && dst.Quantity != 1 {
					t.Fatalf("body bytes=%d streaming=%v accepted=%v code=%d want=%v", len(tc.body), streaming, ok, w.Code, tc.ok)
				}
			}
		})
	}
}
func FuzzMarketBodyContract83(f *testing.F) {
	for _, x := range []string{`{"quantity":1,"key":"fixture"}`, `null`, `{"Quantity":2,"KEY":""}`, `{"quantity":1,"unknown":2}`, `{} {}`, `{"quantity":1.5}`, `{"quantity":9223372036854775808}`, `{"quantity":0,"quantity":99}`, `{"quantity":1}` + strings.Repeat(" ", 32769)} {
		f.Add([]byte(x))
	}
	f.Fuzz(func(t *testing.T, raw []byte) {
		if len(raw) > 65536 {
			return
		}
		type body struct {
			Quantity int    `json:"quantity"`
			Key      string `json:"key"`
		}
		var want, got body
		var fields map[string]json.RawMessage
		valid := len(raw) <= 32768 && json.Valid(raw) && json.Unmarshal(raw, &want) == nil && json.Unmarshal(raw, &fields) == nil
		if valid {
			for key := range fields {
				if !strings.EqualFold(key, "quantity") && !strings.EqualFold(key, "key") {
					valid = false
					break
				}
			}
		}
		r := httptest.NewRequest("POST", "/api/marketplace/cart/1", bytes.NewReader(raw))
		w := httptest.NewRecorder()
		accepted := marketBody(w, r, &got)
		if accepted != valid || accepted && got != want || !accepted && w.Code != 400 {
			t.Fatal("market body contract mismatch")
		}
	})
}

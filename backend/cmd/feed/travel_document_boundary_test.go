package main

import (
	"bytes"
	"crypto/hmac"
	"crypto/sha256"
	"encoding/hex"
	"encoding/json"
	"fmt"
	"io"
	"mime/multipart"
	"net/http"
	"net/http/httptest"
	"net/url"
	"strconv"
	"strings"
	"testing"
	"time"
	"unicode"
	"unicode/utf8"

	"github.com/google/uuid"
)

const documentTestMetadata = `{"kind":"ticket","name":"Vé Đà Lạt","bookingCode":"FIXTURE"}`

type documentTestPart struct {
	field, file string
	data        []byte
}

func documentTestMultipart(t testing.TB, parts ...documentTestPart) ([]byte, string) {
	t.Helper()
	var b bytes.Buffer
	w := multipart.NewWriter(&b)
	if err := w.SetBoundary("document-test-boundary"); err != nil {
		t.Fatal(err)
	}
	for _, part := range parts {
		var dst io.Writer
		var err error
		if part.file == "" {
			dst, err = w.CreateFormField(part.field)
		} else {
			dst, err = w.CreateFormFile(part.field, part.file)
		}
		if err != nil {
			t.Fatal(err)
		}
		if _, err = dst.Write(part.data); err != nil {
			t.Fatal(err)
		}
	}
	if err := w.Close(); err != nil {
		t.Fatal(err)
	}
	return b.Bytes(), w.FormDataContentType()
}

func TestDocumentMultipartAggregateLimit(t *testing.T) {
	const total = maxTravelDocumentBytes + 32*1024
	body, typ := documentTestMultipart(t, documentTestPart{"metadata", "", []byte(documentTestMetadata)})
	// MIME allows epilogue after the final boundary, but it belongs
	// to the same limited HTTP request body.
	padding := strings.Repeat(" ", total+1-len(body))
	for _, size := range []int{total - 1, total, total + 1} {
		for _, chunked := range []bool{false, true} {
			t.Run(fmt.Sprintf("%d/chunked=%t", size, chunked), func(t *testing.T) {
				r := httptest.NewRequest("POST", "/", io.MultiReader(bytes.NewReader(body), strings.NewReader(padding[:size-len(body)])))
				if chunked {
					r.ContentLength = -1
					r.TransferEncoding = []string{"chunked"}
				} else {
					r.ContentLength = int64(size)
				}
				r.Header.Set("Content-Type", typ)
				w := httptest.NewRecorder()
				in, file, ok := readTravelDocumentInput(w, r)
				want := size <= total
				if ok != want || (ok && (in.Name != "Vé Đà Lạt" || file != nil)) || (!ok && w.Code != http.StatusBadRequest) {
					t.Fatalf("size=%d accepted=%v HTTP=%d want=%v", size, ok, w.Code, want)
				}
			})
		}
	}
}

func TestDocumentInputBoundaryMatrix(t *testing.T) {
	meta := documentTestPart{"metadata", "", []byte(documentTestMetadata)}
	pdf := documentTestPart{"file", "ticket.pdf", []byte("%PDF-1.7\nfixture")}
	png := documentTestPart{"file", "image.PNG", []byte("\x89PNG\r\n\x1a\nfixture")}
	jpeg := documentTestPart{"file", "photo.JPEG", []byte("\xff\xd8\xff\xe0fixture")}
	maxFile := make([]byte, maxTravelDocumentBytes+1)
	copy(maxFile, pdf.data)
	maxMeta := append(append([]byte{}, meta.data...), bytes.Repeat([]byte{' '}, 16*1024-len(meta.data))...)
	for _, tc := range []struct {
		name           string
		parts          []documentTestPart
		status         int
		filename, mime string
		size           int
	}{
		{"metadata-only", []documentTestPart{meta}, 200, "", "", 0},
		{"pdf", []documentTestPart{meta, pdf}, 200, "ticket.pdf", "application/pdf", len(pdf.data)},
		{"png", []documentTestPart{meta, png}, 200, "image.PNG", "image/png", len(png.data)},
		{"jpeg", []documentTestPart{meta, jpeg}, 200, "photo.JPEG", "image/jpeg", len(jpeg.data)},
		{"basename", []documentTestPart{meta, {"file", "folder\\ticket.pdf", pdf.data}}, 200, "ticket.pdf", "application/pdf", len(pdf.data)},
		{"file-first", []documentTestPart{pdf, meta}, 400, "", "", 0},
		{"duplicate-file", []documentTestPart{meta, pdf, pdf}, 400, "", "", 0},
		{"duplicate-metadata", []documentTestPart{meta, meta}, 400, "", "", 0},
		{"unknown-part", []documentTestPart{meta, {"extra", "", []byte("fixture")}}, 400, "", "", 0},
		{"missing-meta", []documentTestPart{pdf}, 400, "", "", 0},
		{"empty-file", []documentTestPart{meta, {"file", "ticket.pdf", nil}}, 400, "", "", 0},
		{"wrong-extension", []documentTestPart{meta, {"file", "ticket.jpg", pdf.data}}, 400, "", "", 0},
		{"fake-pdf", []documentTestPart{meta, {"file", "ticket.pdf", []byte("not a pdf")}}, 400, "", "", 0},
		{"filename-limit", []documentTestPart{meta, {"file", strings.Repeat("旅", 176) + ".pdf", pdf.data}}, 200, strings.Repeat("旅", 176) + ".pdf", "application/pdf", len(pdf.data)},
		{"filename-too-long", []documentTestPart{meta, {"file", strings.Repeat("旅", 177) + ".pdf", pdf.data}}, 400, "", "", 0},
		{"file-limit", []documentTestPart{meta, {"file", "max.pdf", maxFile[:maxTravelDocumentBytes]}}, 200, "max.pdf", "application/pdf", maxTravelDocumentBytes},
		{"file-over-limit", []documentTestPart{meta, {"file", "max.pdf", maxFile}}, 413, "", "", 0},
		{"metadata-limit", []documentTestPart{{"metadata", "", maxMeta}}, 200, "", "", 0},
		{"metadata-over-limit", []documentTestPart{{"metadata", "", append(append([]byte{}, maxMeta...), ' ')}}, 400, "", "", 0},
		{"unknown-field", []documentTestPart{{"metadata", "", []byte(`{"kind":"ticket","name":"a","extra":1}`)}}, 400, "", "", 0},
		{"clear-and-upload", []documentTestPart{{"metadata", "", []byte(`{"kind":"ticket","name":"a","clearAttachment":true}`)}, pdf}, 400, "", "", 0},
		{"passport", []documentTestPart{{"metadata", "", []byte(`{"kind":"passport","name":"a"}`)}, pdf}, 400, "", "", 0},
		{"visa", []documentTestPart{{"metadata", "", []byte(`{"kind":"visa","name":"a"}`)}, pdf}, 400, "", "", 0},
	} {
		t.Run(tc.name, func(t *testing.T) {
			body, typ := documentTestMultipart(t, tc.parts...)
			r := httptest.NewRequest("POST", "/", bytes.NewReader(body))
			r.Header.Set("Content-Type", typ)
			w := httptest.NewRecorder()
			_, file, ok := readTravelDocumentInput(w, r)
			if ok != (tc.status == 200) || w.Code != tc.status {
				t.Fatalf("valid=%v HTTP%d want=%d", ok, w.Code, tc.status)
			}
			if !ok && file != nil {
				t.Fatal("rejection returned an upload")
			}
			if ok {
				if tc.size == 0 {
					if file != nil {
						t.Fatal("unexpected attachment")
					}
					return
				}
				if file == nil || file.file.Name != tc.filename || file.file.ContentType != tc.mime || file.file.SizeBytes != int64(tc.size) || len(file.data) != tc.size || file.file.storageRef != "" || file.file.DownloadURL != "" {
					t.Fatal("attachment metadata mismatch")
				}
			}
		})
	}
	for _, tc := range []struct {
		name, body string
		ok         bool
	}{
		{"valid", documentTestMetadata, true}, {"limit", string(maxMeta), true}, {"over-limit", string(maxMeta) + " ", false},
		{"trailing-object", documentTestMetadata + `{}`, false}, {"unknown-field", `{"kind":"ticket","name":"a","extra":1}`, false},
		{"bad-date", `{"kind":"ticket","name":"a","eventAt":"bad"}`, false}, {"empty-name", `{"kind":"ticket","name":"  "}`, false},
		{"control", `{"kind":"ticket","name":"a\u0000b"}`, false}, {"null", "null", false}, {"array", "[]", false},
	} {
		t.Run("json/"+tc.name, func(t *testing.T) {
			r := httptest.NewRequest("POST", "/", strings.NewReader(tc.body))
			r.Header.Set("Content-Type", "application/json")
			w := httptest.NewRecorder()
			_, file, ok := readTravelDocumentInput(w, r)
			if ok != tc.ok || file != nil || (!ok && w.Code != 400) {
				t.Fatalf("valid=%v HTTP%d", ok, w.Code)
			}
		})
	}
}

// Independent signing model for canonical IDs and synthetic storage references.
func documentTestSignature(secret string, owner, viewer int64, trip, id, ref string, expires int64) string {
	m := hmac.New(sha256.New, []byte("travel-document-access-v1:"+secret))
	m.Write([]byte(strings.Join([]string{strconv.FormatInt(owner, 10), strconv.FormatInt(viewer, 10), trip, id, ref, strconv.FormatInt(expires, 10)}, ":")))
	return hex.EncodeToString(m.Sum(nil))
}
func FuzzDocumentDownloadTicket(f *testing.F) {
	for mode := uint8(0); mode < 20; mode++ {
		f.Add(uint64(17), uint64(42), []byte("fixture"), mode)
	}
	f.Fuzz(func(t *testing.T, ownerRaw, viewerRaw uint64, seed []byte, mode uint8) {
		if len(seed) > 4096 {
			return
		}
		owner, viewer := int64(ownerRaw>>1), int64(viewerRaw>>1)
		if owner == 0 {
			owner = 1
		}
		if viewer == 0 {
			viewer = 1
		}
		sum := sha256.Sum256(seed)
		trip := uuid.Must(uuid.FromBytes(sum[:16])).String()
		id := uuid.Must(uuid.FromBytes(sum[16:])).String()
		ref := "s3://fixture/travel-document/" + strconv.FormatInt(owner, 10) + "/" + hex.EncodeToString(sum[:8]) + ".pdf"
		const secret = "document-ticket-synthetic"
		s := &server{jwtSecret: secret}
		expiry := time.Now().Unix() + 180
		mode %= 20
		if mode == 10 {
			expiry = time.Now().Unix() - 10
		}
		if mode == 11 {
			expiry = time.Now().Unix() + 600
		}
		sig := documentTestSignature(secret, owner, viewer, trip, id, ref, expiry)
		if sig != hex.EncodeToString(s.documentSignature(owner, viewer, trip, id, ref, expiry)) {
			t.Fatal("signature framing differs")
		}
		q := url.Values{"expires": {strconv.FormatInt(expiry, 10)}, "sig": {sig}}
		want := mode < 2 || mode == 19
		switch mode {
		case 1:
			q.Set("sig", strings.ToUpper(sig))
		case 2:
			owner ^= 1
		case 3:
			viewer ^= 1
		case 4:
			trip = uuid.Nil.String()
		case 5:
			id = uuid.Nil.String()
		case 6:
			ref += ".different"
		case 7:
			s.jwtSecret += "different"
		case 8:
			q.Set("expires", strconv.FormatInt(expiry+1, 10))
		case 9:
			q.Set("sig", sig[2:])
		case 12:
			q.Add("sig", sig)
		case 13:
			q.Add("expires", q.Get("expires"))
		case 14:
			q.Del("sig")
		case 15:
			q.Del("expires")
		case 16:
			q.Set("expires", "9223372036854775808")
		case 17:
			q.Set("sig", "zz"+sig[2:])
		case 18:
			if sig[0] == '0' {
				q.Set("sig", "1"+sig[1:])
			} else {
				q.Set("sig", "0"+sig[1:])
			}
		case 19:
			q.Set("unrelated", "fixture")
		}
		r := httptest.NewRequest("GET", "/file?"+q.Encode(), nil)
		if got := s.verifyDocumentTicket(r, owner, viewer, trip, id, ref); got != want {
			t.Fatalf("ticket mode=%d accepted=%v want=%v", mode, got, want)
		}
	})
}

func documentTextOracle(s string, min, max int) bool {
	n := 0
	for len(s) > 0 {
		r, size := utf8.DecodeRuneInString(s)
		if r == utf8.RuneError && size == 1 {
			return false
		}
		s = s[size:]
		n++
		if r < 32 || (r >= 127 && r <= 159) {
			return false
		}
	}
	return n >= min && n <= max
}
func FuzzDocumentMetadataAndUpload(f *testing.F) {
	for _, s := range []string{"Vé 東京", "a\u0301", "😀", "\xff", "\x00", "\u0085", " ", "", strings.Repeat("旅", 120), strings.Repeat("旅", 121)} {
		for mode := uint8(0); mode < 12; mode++ {
			f.Add(s, "BOOKING", mode)
		}
	}
	f.Fuzz(func(t *testing.T, name, code string, mode uint8) {
		if len(name)+len(code) > 8192 {
			return
		}
		mode %= 12
		kind := []string{"ticket", "hotel", "insurance", "other", "passport", "visa"}[mode%6]
		if mode >= 6 {
			kind = "ticket"
		}
		raw, err := json.Marshal(map[string]any{"kind": kind, "name": name, "bookingCode": code, "clearAttachment": mode == 11})
		if err != nil {
			t.Fatal(err)
		}
		var decoded struct{ Name, BookingCode string }
		if err = json.Unmarshal(raw, &decoded); err != nil {
			t.Fatal(err)
		}
		wantName, wantCode := strings.TrimFunc(decoded.Name, unicode.IsSpace), strings.TrimFunc(decoded.BookingCode, unicode.IsSpace)
		want := kind != "passport" && kind != "visa" && len(raw) <= 16*1024 && documentTextOracle(wantName, 1, 120) && documentTextOracle(wantCode, 0, 120)
		typ := "application/json"
		if mode == 6 {
			raw = append(raw, []byte("{}")...)
			want = false
		}
		if mode == 7 {
			raw = append(raw, []byte(" \n")...)
			want = want && len(raw) <= 16*1024
		}
		if mode >= 8 {
			file := documentTestPart{"file", "ticket.pdf", []byte("%PDF-1.7\nfixture")}
			if mode == 9 {
				file.file = "ticket.jpg"
				want = false
			}
			parts := []documentTestPart{{"metadata", "", raw}, file}
			if mode == 10 {
				parts = append(parts, file)
				want = false
			}
			if mode == 11 {
				want = false
			}
			raw, typ = documentTestMultipart(t, parts...)
		}
		r := httptest.NewRequest(http.MethodPost, "/", bytes.NewReader(raw))
		r.Header.Set("Content-Type", typ)
		w := httptest.NewRecorder()
		in, file, ok := readTravelDocumentInput(w, r)
		if ok != want || !ok && (w.Code != 400 || file != nil) {
			t.Fatalf("mode %d valid=%v want=%v status=%d", mode, ok, want, w.Code)
		}
		if ok && (in.Name != wantName || in.BookingCode != wantCode || in.Kind != kind || (file != nil) != (mode >= 8)) {
			t.Fatal("parsed metadata differs")
		}
	})
}

func BenchmarkDocumentMetadataRead(b *testing.B) {
	for _, size := range []string{"short", "unicode", "multipart"} {
		b.Run(size, func(b *testing.B) {
			name := "Synthetic travel ticket"
			code := "FIXTURE"
			if size != "short" {
				name = strings.Repeat("ề", 120)
				code = strings.Repeat("đ", 120)
			}
			raw, err := json.Marshal(travelDocumentInput{
				Kind: "ticket", Name: name, BookingCode: code,
			})
			if err != nil {
				b.Fatal(err)
			}
			contentType := "application/json"
			if size == "multipart" {
				raw, contentType = documentTestMultipart(b, documentTestPart{"metadata", "", raw})
			}
			b.ReportAllocs()
			b.ResetTimer()
			for i := 0; i < b.N; i++ {
				req := httptest.NewRequest(http.MethodPost, "/", bytes.NewReader(raw))
				req.Header.Set("Content-Type", contentType)
				w := httptest.NewRecorder()
				in, file, ok := readTravelDocumentInput(w, req)
				if !ok || file != nil || in.Name != name || in.BookingCode != code || in.Kind != "ticket" {
					b.Fatal("synthetic document metadata did not round trip")
				}
			}
		})
	}
}

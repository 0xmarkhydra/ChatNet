package mediax

import (
	"strings"
	"testing"
)

func TestClassifyRejectsDisguisedExecutableMedia(t *testing.T) {
	cases := []struct {
		name     string
		fileName string
		mime     string
	}{
		{"SVG masked as JPEG", "photo.jpg", "image/svg+xml"},
		{"SVG with parameters masked as JPEG", "photo.jpg", " IMAGE/SVG+XML ; charset=utf-8; q=1"},
		{"HTML masked as PDF", "invoice.pdf", "text/html"},
		{"JavaScript masked as ZIP", "backup.zip", "application/javascript"},
		{"SVG masked as WebP", "art.webp", "image/svg+xml"},
		{"QuickTime masked as MP4", "clip.mp4", "video/quicktime"},
		{"PDF masked as image", "photo.png", "application/pdf"},
		{"unknown active document", "report.docx", "application/xhtml+xml"},
	}
	for _, tc := range cases {
		t.Run(tc.name, func(t *testing.T) {
			if _, _, err := classify("chat", tc.fileName, tc.mime); err == nil {
				t.Errorf("unsafe extension/MIME combination was accepted: %s %s", tc.fileName, tc.mime)
			}
		})
	}
}

func TestClassifyAcceptsStandardBrowserMediaMIME(t *testing.T) {
	cases := []struct {
		name     string
		fileName string
		mime     string
		kind     string
	}{
		{"JPEG", "photo.jpg", "image/jpeg", "image"},
		{"JPEG with multiple MIME parameters", "photo.jpg", " IMAGE/JPEG ; charset=utf-8; q=1", "image"},
		{"iPhone HEIC", "photo.heic", "image/heic", "image"},
		{"MP4", "movie.mp4", "video/mp4", "video"},
		{"voice note", "voice.m4a", "audio/mp4", "audio"},
		{"WebM voice note", "voice.webm", "audio/webm;codecs=opus", "audio"},
		{"PDF", "invoice.pdf", "application/pdf", "file"},
		{"Word", "report.docx", "application/vnd.openxmlformats-officedocument.wordprocessingml.document", "file"},
		{"CSV", "table.csv", "text/csv; charset=utf-8", "file"},
		{"unknown browser MIME", "draft.zip", "application/octet-stream", "file"},
	}
	for _, tc := range cases {
		t.Run(tc.name, func(t *testing.T) {
			kind, _, err := classify("chat", tc.fileName, tc.mime)
			if err != nil || kind != tc.kind {
				t.Errorf("expected kind %s, got %s err %v", tc.kind, kind, err)
			}
		})
	}
}

func TestClassifyProfileOnlyAcceptsImages(t *testing.T) {
	kind, maxBytes, err := classify("profile", "avatar.jpg", "image/jpeg")
	if err != nil {
		t.Fatalf("profile image rejected: %v", err)
	}
	if kind != "image" {
		t.Fatalf("unexpected profile kind: %q", kind)
	}
	if maxBytes != 12*1024*1024 {
		t.Fatalf("unexpected profile image limit: %d", maxBytes)
	}

	if _, _, err := classify("profile", "cover.mp4", "video/mp4"); err == nil {
		t.Fatal("profile video should be rejected")
	}
}

func TestClassifyWebMPrecedenceAndLimits(t *testing.T) {
	for _, tc := range []struct {
		name, scope, mime, kind string
		limit                   int64
	}{
		{"video", "chat", "video/webm", "video", MaxVideoBytes},
		{"audio", "chat", " Audio/WebM ; codecs=opus ", "audio", MaxAudioBytes},
		{"generic defaults to video", "chat", "application/octet-stream", "video", MaxVideoBytes},
		{"unspecified defaults to video", "chat", "", "video", MaxVideoBytes},
		{"feed video", "feed", "video/webm", "video", MaxVideoBytes},
		{"feed excludes audio", "feed", "audio/webm", "", 0},
		{"story video", "story", "video/webm", "video", MaxVideoBytes},
		{"profile excludes video", "profile", "video/webm", "", 0},
	} {
		t.Run(tc.name, func(t *testing.T) {
			kind, limit, err := classify(tc.scope, "clip.webm", tc.mime)
			if kind != tc.kind || limit != tc.limit || (err != nil) != (tc.kind == "") {
				t.Fatalf("classify = %q, %d, %v; want kind %q and limit %d", kind, limit, err, tc.kind, tc.limit)
			}
		})
	}
}

func FuzzClassifyMIMEParameterParity(f *testing.F) {
	for _, tc := range [][3]string{{"chat", "photo.jpg", "IMAGE/JPEG; charset=utf-8"}, {"chat", "photo.jpg", "image/svg+xml; image/jpeg"}, {"profile", "avatar.webp", "image/webp;q=1"}, {"chat", "voice.webm", "audio/webm;codecs=opus"}, {"story", "video.mp4", "video/mp4"}, {"feed", "a.pdf", "application/pdf"}, {"chat", "bundle.zip", "application/octet-stream"}, {"", "", ""}, {"chat", "a.jpg", "image/jpeg\x00; x"}} {
		f.Add(tc[0], tc[1], tc[2])
	}
	f.Fuzz(func(t *testing.T, scope, fileName, raw string) {
		base := strings.Split(raw, ";")[0]
		wantKind, wantLimit, wantErr := classify(scope, fileName, base)
		gotKind, gotLimit, gotErr := classify(scope, fileName, raw)
		if wantKind != gotKind || wantLimit != gotLimit || (wantErr == nil) != (gotErr == nil) || (wantErr != nil && wantErr.Error() != gotErr.Error()) {
			t.Fatal("MIME parameters changed classification or error")
		}
	})
}

func BenchmarkClassifyCommonMedia(b *testing.B) {
	for _, tc := range []struct{ name, scope, file, mime string }{
		{"chatJPEG", "chat", "photo.jpg", "image/jpeg"},
		{"chatAudioWebM", "chat", "voice.webm", "audio/webm;codecs=opus"},
		{"storyMP4", "story", "movie.mp4", "video/mp4"},
		{"profilePNG", "profile", "avatar.png", "image/png"},
		{"chatPDF", "chat", "document.pdf", "application/pdf"},
	} {
		b.Run(tc.name, func(b *testing.B) {
			b.ReportAllocs()
			for i := 0; i < b.N; i++ {
				if _, _, err := classify(tc.scope, tc.file, tc.mime); err != nil {
					b.Fatal(err)
				}
			}
		})
	}
}

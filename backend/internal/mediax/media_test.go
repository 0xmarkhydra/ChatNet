package mediax

import (
	"context"
	"net/http"
	"net/http/httptest"
	"net/url"
	"path"
	"strconv"
	"strings"
	"sync/atomic"
	"testing"

	"chatnet/internal/objectstore"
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

func TestPreviewLabelMediaKinds(t *testing.T) {
	for _, tc := range []struct{ name, kind, want string }{
		{"image", "image", "[Ảnh]"},
		{"video", "video", "[Video]"},
		{"audio", "audio", "[Âm thanh]"},
		{"document", "file", "[Tệp]"},
		{"unknown", "other", "[Tệp]"},
		{"empty", "", "[Tệp]"},
	} {
		t.Run(tc.name, func(t *testing.T) {
			if got := PreviewLabel(tc.kind); got != tc.want {
				t.Fatalf("label=%q want=%q", got, tc.want)
			}
		})
	}
}

func TestAttachmentDisplayNameUnicode(t *testing.T) {
	for _, tc := range []struct{ name, input, want string }{
		{"plain", "ảnh Đà Lạt.png", "ảnh Đà Lạt.png"},
		{"trimmed", "  hành trình.png  ", "hành trình.png"},
		{"unix", "album/京都.png", "京都.png"},
		{"windows", "album\\여행.png", "여행.png"},
		{"exact_limit", strings.Repeat("旅", 176) + ".png", strings.Repeat("旅", 176) + ".png"},
		{"over_limit", strings.Repeat("旅", 177) + ".png", strings.Repeat("旅", 176) + ".png"},
		{"mixed_unicode", strings.Repeat("景", 180) + "🌄.png", strings.Repeat("景", 175) + "🌄.png"},
	} {
		t.Run(tc.name, func(t *testing.T) {
			if got := sanitizeName(tc.input); got != tc.want {
				t.Fatalf("display name=%q want=%q", got, tc.want)
			}
		})
	}
}

func TestValidateAttachmentMetadataBounds(t *testing.T) {
	var size atomic.Int64
	var inspections atomic.Int64
	var failAt atomic.Int64
	mimeForExt := map[string]string{
		".png": "image/png", ".mp4": "video/mp4",
		".m4a": "audio/mp4", ".pdf": "application/pdf",
	}
	upstream := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		if r.Method != http.MethodHead {
			t.Error("unexpected storage method")
			w.WriteHeader(http.StatusMethodNotAllowed)
			return
		}
		if inspections.Add(1) == failAt.Load() {
			w.WriteHeader(http.StatusServiceUnavailable)
			return
		}
		mime, ok := mimeForExt[path.Ext(r.URL.Path)]
		if !ok {
			t.Error("unexpected fixture media extension")
			w.WriteHeader(http.StatusBadRequest)
			return
		}
		w.Header().Set("Content-Type", mime)
		w.Header().Set("Content-Length", strconv.FormatInt(size.Load(), 10))
		w.WriteHeader(http.StatusOK)
	}))
	defer upstream.Close()
	t.Setenv("S3_ENDPOINT", upstream.URL)
	t.Setenv("S3_BUCKET", "fixture")
	t.Setenv("S3_REGION", "us-east-1")
	t.Setenv("S3_ACCESS_KEY_ID", "fixture")
	t.Setenv("S3_SECRET_ACCESS_KEY", "fixture")
	t.Setenv("S3_FORCE_PATH_STYLE", "true")
	store := objectstore.NewFromEnv()
	ctx := context.Background()
	for _, tc := range []struct {
		name, scope string
		size        int64
		ok          bool
	}{
		{"empty_image", "chat", 0, false},
		{"one_byte", "chat", 1, true},
		{"chat_exact_limit", "chat", MaxImageBytes, true},
		{"chat_over_limit", "chat", MaxImageBytes + 1, false},
		{"feed_exact_limit", "feed", MaxImageBytes, true},
		{"story_exact_limit", "story", MaxImageBytes, true},
		{"profile_exact_limit", "profile", 12 * 1024 * 1024, true},
		{"profile_over_limit", "profile", 12*1024*1024 + 1, false},
	} {
		t.Run(tc.name, func(t *testing.T) {
			ticket, err := store.PresignPut(tc.scope, 1, "ảnh.png", 0)
			if err != nil {
				t.Fatal(err)
			}
			size.Store(tc.size)
			before := inspections.Load()
			items, err := ValidateAttachments(ctx, store, tc.scope, 1, []AttachmentInput{{StorageRef: ticket.StorageRef, Name: "  album/ảnh.png  ", SizeBytes: 123, ContentType: "image/png", Kind: "image"}}, 1)
			if inspections.Load()-before != 1 {
				t.Fatal("expected a single metadata inspection")
			}
			if !tc.ok {
				if err == nil || items != nil {
					t.Fatal("expected rejected size without partial attachments")
				}
				return
			}
			if err != nil || len(items) != 1 {
				t.Fatalf("metadata validation: %v", err)
			}
			got := items[0]
			if got.Name != "ảnh.png" || got.StorageRef != ticket.StorageRef || got.SizeBytes != tc.size || got.Kind != "image" || got.ContentType != "image/png" {
				t.Fatal("metadata or display name mismatch")
			}
			if (got.URL == "") != (tc.scope == "chat") {
				t.Fatal("unexpected attachment URL behavior")
			}
		})
	}
	for _, tc := range []struct {
		name, scope, file, kind string
		size                    int64
		ok                      bool
	}{
		{"chat_video_limit", "chat", "phim.mp4", "video", MaxVideoBytes, true},
		{"chat_video_over_limit", "chat", "phim.mp4", "video", MaxVideoBytes + 1, false},
		{"feed_video_limit", "feed", "phim.mp4", "video", MaxVideoBytes, true},
		{"story_video_limit", "story", "phim.mp4", "video", MaxVideoBytes, true},
		{"story_video_over_limit", "story", "phim.mp4", "video", MaxVideoBytes + 1, false},
		{"chat_audio_limit", "chat", "ghi âm.m4a", "audio", MaxAudioBytes, true},
		{"chat_audio_over_limit", "chat", "ghi âm.m4a", "audio", MaxAudioBytes + 1, false},
		{"chat_document_limit", "chat", "vé.pdf", "file", MaxFileBytes, true},
		{"chat_document_over_limit", "chat", "vé.pdf", "file", MaxFileBytes + 1, false},
	} {
		t.Run(tc.name, func(t *testing.T) {
			ticket, err := store.PresignPut(tc.scope, 1, tc.file, 0)
			if err != nil {
				t.Fatal(err)
			}
			size.Store(tc.size)
			before := inspections.Load()
			items, err := ValidateAttachments(ctx, store, tc.scope, 1, []AttachmentInput{{StorageRef: ticket.StorageRef, Name: tc.file}}, 1)
			if inspections.Load()-before != 1 {
				t.Fatal("expected one metadata inspection")
			}
			if !tc.ok {
				if err == nil || items != nil {
					t.Fatal("invalid size accepted")
				}
				return
			}
			if err != nil || len(items) != 1 {
				t.Fatalf("metadata validation: %v", err)
			}
			got := items[0]
			if got.Name != tc.file || got.Kind != tc.kind || got.SizeBytes != tc.size || got.ContentType != mimeForExt[path.Ext(tc.file)] || got.StorageRef != ticket.StorageRef || (got.URL == "") != (tc.scope == "chat") {
				t.Fatal("attachment metadata mismatch")
			}
		})
	}
	t.Run("mixed_batch_retry_preserves_order", func(t *testing.T) {
		files := []string{"ảnh.png", "phim.mp4", "ghi âm.m4a", "vé.pdf"}
		kinds := []string{"image", "video", "audio", "file"}
		var inputs []AttachmentInput
		for i := 0; i < MaxChatAttachments; i++ {
			file := files[i%len(files)]
			ticket, err := store.PresignPut("chat", 1, file, 0)
			if err != nil {
				t.Fatal(err)
			}
			inputs = append(inputs, AttachmentInput{StorageRef: ticket.StorageRef, Name: file})
		}
		size.Store(1024)
		before := inspections.Load()
		failAt.Store(before + 2)
		items, err := ValidateAttachments(ctx, store, "chat", 1, inputs, MaxChatAttachments)
		failAt.Store(0)
		if err == nil || items != nil || inspections.Load()-before != 2 {
			t.Fatal("failed batch must not return partial attachments")
		}
		before = inspections.Load()
		items, err = ValidateAttachments(ctx, store, "chat", 1, inputs, MaxChatAttachments)
		if err != nil || len(items) != len(inputs) || inspections.Load()-before != int64(len(inputs)) {
			t.Fatalf("retry: items=%d err=%v", len(items), err)
		}
		for i, got := range items {
			if got.StorageRef != inputs[i].StorageRef || got.Name != inputs[i].Name || got.Kind != kinds[i%len(kinds)] || got.SizeBytes != 1024 || got.ContentType != mimeForExt[path.Ext(got.Name)] || got.URL != "" {
				t.Fatalf("batch order or metadata mismatch at %d", i)
			}
		}
	})
	t.Run("refresh_attachment_links", func(t *testing.T) {
		for _, tc := range []struct {
			scope, name, kind, contentType string
		}{
			{"feed", "ảnh.png", "image", "image/png"},
			{"story", "phim.mp4", "video", "video/mp4"},
			{"chat", "ghi âm.m4a", "audio", "audio/mp4"},
			{"travel-document", "vé.pdf", "file", "application/pdf"},
		} {
			t.Run(tc.kind, func(t *testing.T) {
				ticket, err := store.PresignPut(tc.scope, 1, tc.name, 0)
				if err != nil {
					t.Fatal(err)
				}
				item := Attachment{ID: 9, StorageRef: ticket.StorageRef, Name: tc.name, SizeBytes: 1024, ContentType: tc.contentType, Kind: tc.kind}
				original := item
				before := inspections.Load()
				SignAttachment(store, &item)
				got, err := url.Parse(item.URL)
				upload, uploadErr := url.Parse(ticket.UploadURL)
				if err != nil || uploadErr != nil || item.URL == "" || got.Scheme != upload.Scheme || got.Host != upload.Host || got.Path != upload.Path {
					t.Fatal("download link does not address the same fixture object")
				}
				ttl, err := strconv.Atoi(got.Query().Get("X-Amz-Expires"))
				if err != nil || ttl < 3500 || ttl > 3600 || got.Query().Get("X-Amz-Signature") == "" {
					t.Fatal("download link missing expected lifetime or signature")
				}
				if inspections.Load() != before {
					t.Fatal("link refresh should not inspect storage")
				}
				item.URL = ""
				if item != original {
					t.Fatal("link refresh changed attachment metadata")
				}
			})
		}
	})
	t.Run("attachment_link_without_storage", func(t *testing.T) {
		item := Attachment{ID: 1, Name: "ảnh.png", Kind: "image", SizeBytes: 1024}
		before := item
		SignAttachment(nil, &item)
		SignAttachment(&objectstore.Client{}, &item)
		SignAttachment(store, &item)
		SignAttachment(store, nil)
		if item != before {
			t.Fatal("unavailable link changed attachment metadata")
		}
	})
	t.Run("empty_list", func(t *testing.T) {
		before := inspections.Load()
		items, err := ValidateAttachments(ctx, nil, "chat", 1, nil, 1)
		if err != nil || items == nil || len(items) != 0 || inspections.Load() != before {
			t.Fatal("empty input should return an empty list without storage")
		}
	})
	t.Run("too_many_items", func(t *testing.T) {
		before := inspections.Load()
		items, err := ValidateAttachments(ctx, store, "chat", 1, make([]AttachmentInput, 2), 1)
		if err == nil || items != nil || inspections.Load() != before {
			t.Fatal("over-limit list must be rejected without storage calls")
		}
	})
}

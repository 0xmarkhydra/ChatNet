package mediax

import (
	"context"
	"strings"
	"testing"

	"chatnet/internal/objectstore"
)

func TestAttachmentValidationRedactsStorageErrors(t *testing.T) {
	t.Setenv("S3_ENDPOINT", "https://storage.example.com")
	t.Setenv("S3_BUCKET", "test-bucket")
	t.Setenv("S3_REGION", "test-region")
	t.Setenv("S3_ACCESS_KEY_ID", "secret-access-key")
	t.Setenv("S3_SECRET_ACCESS_KEY", "secret-signing-key")
	store := objectstore.NewFromEnv()
	ticket, err := store.PresignPut("chat", 1, "photo.jpg", 0)
	if err != nil {
		t.Fatal(err)
	}
	ctx, cancel := context.WithCancel(context.Background())
	cancel()
	_, err = ValidateAttachments(ctx, store, "chat", 1, []AttachmentInput{
		{StorageRef: ticket.StorageRef, Name: "photo.jpg"},
	}, MaxChatAttachments)
	if err == nil {
		t.Fatal("expected storage error")
	}
	for _, secret := range []string{"secret-access-key", "secret-signing-key", "X-Amz", "storage.example.com"} {
		if strings.Contains(err.Error(), secret) {
			t.Fatalf("storage error exposed %q", secret)
		}
	}
}

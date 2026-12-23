package main

import (
	"encoding/json"
	"io"
	"net/http"
	"strconv"
	"strings"
	"time"
	"unicode/utf8"

	"chatnet/internal/authx"
	"chatnet/internal/httpx"
	"chatnet/internal/mediax"
)

type story struct {
	Music             *storyMusic        `json:"music,omitempty"`
	ID                int64              `json:"id"`
	Author            string             `json:"author"`
	AuthorDisplayName string             `json:"authorDisplayName,omitempty"`
	Attachment        *mediax.Attachment `json:"attachment,omitempty"`
	Text              string             `json:"text,omitempty"`
	Background        string             `json:"background,omitempty"`
	CreatedAt         time.Time          `json:"createdAt"`
	ExpiresAt         time.Time          `json:"expiresAt"`
}

const storyTextLimit = 200

func (s *server) listStories(w http.ResponseWriter, r *http.Request) {
	w.Header().Set("Cache-Control", "private, no-store")
	claims, _ := authx.ClaimsFromContext(r.Context())
	// ponytail: rows expire eagerly on reads; add object-store lifecycle cleanup when orphan cleanup ships.
	_, _ = s.db.Exec(r.Context(), `DELETE FROM stories WHERE expires_at <= NOW() AND highlight_title IS NULL AND moderation_removed_at IS NULL`)
	rows, err := s.db.Query(r.Context(), `
		SELECT s.id,u.username,u.display_name,COALESCE(s.storage_ref,''),COALESCE(s.original_name,''),
		       COALESCE(s.content_type,''),COALESCE(s.size_bytes,0),s.kind,
		       COALESCE(s.text_content,''),COALESCE(s.text_background,''),s.created_at,s.expires_at,s.music
		FROM stories s JOIN users u ON u.id=s.user_id
		WHERE s.expires_at > NOW() AND s.moderation_removed_at IS NULL
		  AND ($2 OR s.kind <> 'text')
		  AND story_viewer_allowed(s.user_id,$1)
		ORDER BY (s.user_id=$1) DESC,s.created_at DESC
		LIMIT 100`, claims.UserID, r.URL.Query().Get("includeText") == "true")
	if err != nil {
		httpx.Error(w, http.StatusInternalServerError, "cannot load stories")
		return
	}
	defer rows.Close()

	items := []story{}
	for rows.Next() {
		var item story
		var attachment mediax.Attachment
		if err := rows.Scan(
			&item.ID,
			&item.Author,
			&item.AuthorDisplayName,
			&attachment.StorageRef,
			&attachment.Name,
			&attachment.ContentType,
			&attachment.SizeBytes,
			&attachment.Kind,
			&item.Text,
			&item.Background,
			&item.CreatedAt,
			&item.ExpiresAt,
			&item.Music,
		); err != nil {
			httpx.Error(w, http.StatusInternalServerError, "cannot load stories")
			return
		}
		if attachment.Kind != "text" {
			s.signStoryMedia(&attachment, item.ID, claims.UserID)
			item.Attachment = &attachment
		}
		items = append(items, item)
	}
	if rows.Err() != nil {
		httpx.Error(w, http.StatusInternalServerError, "cannot load stories")
		return
	}
	httpx.JSON(w, http.StatusOK, items)
}

func (s *server) createStory(w http.ResponseWriter, r *http.Request) {
	claims, _ := authx.ClaimsFromContext(r.Context())
	var receiptActorID int64
	if claims != nil {
		receiptActorID = claims.UserID
	}
	// Reject malformed keys before expensive media checks, but preserve
	// input validation behavior in tests that supply no auth claims.
	if len(r.Header.Values("Idempotency-Key")) > 0 {
		if claims == nil {
			httpx.Error(w, http.StatusUnauthorized, "authentication required")
			return
		}
		if _, err := parseFeedCreateReceipt(r, claims.UserID, "validate-header", nil); err != nil {
			httpx.Error(w, http.StatusBadRequest, err.Error())
			return
		}
	}
	// Older PWA bundles may resend signed download URL and attachment ID received
	// from the upload response. Accept only these known legacy response fields,
	// but NEVER trust them: ownership and storage metadata are verified below.
	var body struct {
		Attachment *struct {
			mediax.AttachmentInput
			URL string `json:"url"`
			ID  int64  `json:"id"`
		} `json:"attachment"`
		Text       *string     `json:"text"`
		Background *string     `json:"background"`
		Music      *storyMusic `json:"music"`
	}
	decoder := json.NewDecoder(http.MaxBytesReader(w, r.Body, 8*1024))
	decoder.DisallowUnknownFields()
	if decoder.Decode(&body) != nil || decoder.Decode(new(any)) != io.EOF {
		httpx.Error(w, http.StatusBadRequest, "invalid body")
		return
	}
	// Legacy upload response metadata is ignored by creation and must not
	// become part of the idempotency digest (signed URLs can change).
	if body.Attachment != nil {
		body.Attachment.URL = ""
		body.Attachment.ID = 0
	}
	receipt, receiptErr := parseFeedCreateReceipt(r, receiptActorID, "story", body)
	if receiptErr != nil {
		httpx.Error(w, http.StatusBadRequest, receiptErr.Error())
		return
	}
	if receipt != nil {
		createdID, replay, err := findCommittedFeedCreateReceipt(r.Context(), s.db, receipt)
		if err != nil {
			writeFeedReceiptError(w, err)
			return
		}
		if replay {
			s.respondExistingStory(w, r, claims.UserID, createdID)
			return
		}
	}
	var item story
	if !validStoryMusic(body.Music) {
		httpx.Error(w, http.StatusBadRequest, "invalid Story music")
		return
	}
	item.Music = body.Music
	if body.Text != nil && body.Attachment == nil {
		item.Text = strings.TrimSpace(*body.Text)
		if item.Text == "" || utf8.RuneCountInString(item.Text) > storyTextLimit || strings.ContainsRune(item.Text, 0) {
			httpx.Error(w, http.StatusBadRequest, "Story text must contain 1 to 200 characters")
			return
		}
		item.Background = "berry"
		if body.Background != nil {
			item.Background = *body.Background
		}
		switch item.Background {
		case "berry", "indigo", "teal", "sunset":
		default:
			httpx.Error(w, http.StatusBadRequest, "invalid Story background")
			return
		}
	} else if body.Attachment != nil && body.Text == nil && body.Background == nil {
		attachments, err := mediax.ValidateAttachments(
			r.Context(), s.storage, "story", claims.UserID,
			[]mediax.AttachmentInput{body.Attachment.AttachmentInput}, 1,
		)
		if err != nil {
			httpx.Error(w, http.StatusBadRequest, err.Error())
			return
		}
		if len(attachments) != 1 {
			httpx.Error(w, http.StatusBadRequest, "Story requires one image or video")
			return
		}
		item.Attachment = &attachments[0]
	} else {
		httpx.Error(w, http.StatusBadRequest, "Story requires either text or one image or video")
		return
	}

	if err := s.db.QueryRow(r.Context(), "SELECT username,display_name FROM users WHERE id=$1", claims.UserID).Scan(&item.Author, &item.AuthorDisplayName); err != nil {
		httpx.Error(w, http.StatusInternalServerError, "cannot load story author")
		return
	}

	// Keeping Story insertion and the receipt in the same transaction is
	// required: otherwise a lost ACK could commit a Story without its receipt.
	tx, txErr := s.db.Begin(r.Context())
	if txErr != nil {
		httpx.Error(w, http.StatusServiceUnavailable, "cannot start Story transaction")
		return
	}
	defer tx.Rollback(r.Context())
	existingStoryID, replay, receiptErr := reserveFeedCreateReceipt(r.Context(), tx, receipt)
	if receiptErr != nil {
		writeFeedReceiptError(w, receiptErr)
		return
	}
	if replay {
		if err := tx.Rollback(r.Context()); err != nil {
			writeFeedReceiptError(w, err)
			return
		}
		s.respondExistingStory(w, r, claims.UserID, existingStoryID)
		return
	}
	var err error
	if a := item.Attachment; a != nil {
		err = tx.QueryRow(r.Context(), `
			INSERT INTO stories(user_id,storage_ref,original_name,content_type,size_bytes,kind,music)
			VALUES($1,$2,$3,$4,$5,$6,$7)
			RETURNING id,created_at,expires_at`,
			claims.UserID, a.StorageRef, a.Name, a.ContentType, a.SizeBytes, a.Kind, item.Music,
		).Scan(&item.ID, &item.CreatedAt, &item.ExpiresAt)
	} else {
		err = tx.QueryRow(r.Context(), `
			INSERT INTO stories(user_id,kind,text_content,text_background,music)
			VALUES($1,'text',$2,$3,$4)
			RETURNING id,created_at,expires_at`,
			claims.UserID, item.Text, item.Background, item.Music,
		).Scan(&item.ID, &item.CreatedAt, &item.ExpiresAt)
	}
	if err != nil {
		httpx.Error(w, http.StatusInternalServerError, "cannot create story")
		return
	}

	if err := finalizeFeedCreateReceipt(r.Context(), tx, receipt, item.ID); err != nil {
		httpx.Error(w, http.StatusServiceUnavailable, "cannot finalize Story receipt")
		return
	}
	if err := tx.Commit(r.Context()); err != nil {
		httpx.Error(w, http.StatusServiceUnavailable, "cannot save Story")
		return
	}
	s.signStoryMedia(item.Attachment, item.ID, claims.UserID)
	httpx.JSON(w, http.StatusCreated, item)
}

func (s *server) deleteStory(w http.ResponseWriter, r *http.Request) {
	claims, _ := authx.ClaimsFromContext(r.Context())
	id, err := strconv.ParseInt(r.PathValue("id"), 10, 64)
	if err != nil || id <= 0 {
		httpx.Error(w, http.StatusBadRequest, "invalid story id")
		return
	}
	tag, err := s.db.Exec(r.Context(), `DELETE FROM stories WHERE id=$1 AND user_id=$2`, id, claims.UserID)
	if err != nil {
		httpx.Error(w, http.StatusInternalServerError, "cannot delete story")
		return
	}
	if tag.RowsAffected() == 0 {
		httpx.Error(w, http.StatusNotFound, "story not found")
		return
	}
	w.WriteHeader(http.StatusNoContent)
}

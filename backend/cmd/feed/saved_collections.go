package main

import (
	"context"
	"encoding/json"
	"errors"
	"io"
	"net/http"
	"strings"
	"unicode"
	"unicode/utf8"

	"chatnet/internal/authx"
	"chatnet/internal/httpx"
	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgconn"
)

const maxSavedCollections = 50

type savedCollection struct {
	ID        int64  `json:"id"`
	Name      string `json:"name"`
	PostCount int64  `json:"postCount"`
}

func lockSavedCollections(ctx context.Context, tx pgx.Tx, user int64) error {
	_, err := tx.Exec(ctx, `SELECT pg_advisory_xact_lock(hashtextextended('chatnet:saved-collections:' || $1::bigint::text,0))`, user)
	return err
}

func (s *server) registerSavedCollections(mux *http.ServeMux) {
	wrap := func(h http.HandlerFunc) http.Handler {
		return authx.CachedSessionMiddleware(s.jwtSecret, s.db, s.redis, h)
	}
	mux.Handle("GET /api/feed/saved-collections", wrap(s.listSavedCollections))
	mux.Handle("POST /api/feed/saved-collections", wrap(s.changeSavedCollection))
	mux.Handle("PATCH /api/feed/saved-collections/{id}", wrap(s.changeSavedCollection))
	mux.Handle("DELETE /api/feed/saved-collections/{id}", wrap(s.changeSavedCollection))
	mux.Handle("PUT /api/feed/saved-collections/{id}/posts/{postId}", wrap(s.changeSavedCollectionPost))
	mux.Handle("DELETE /api/feed/saved-collections/{id}/posts/{postId}", wrap(s.changeSavedCollectionPost))
}

func collectionName(w http.ResponseWriter, r *http.Request) (string, bool) {
	var input struct {
		Name string `json:"name"`
	}
	dec := json.NewDecoder(http.MaxBytesReader(w, r.Body, 2048))
	dec.DisallowUnknownFields()
	if dec.Decode(&input) != nil || dec.Decode(&struct{}{}) != io.EOF {
		httpx.Error(w, 400, "invalid collection name")
		return "", false
	}
	name := strings.TrimSpace(input.Name)
	if !utf8.ValidString(name) || utf8.RuneCountInString(name) < 1 || utf8.RuneCountInString(name) > 60 || strings.IndexFunc(name, unicode.IsControl) >= 0 {
		httpx.Error(w, 400, "invalid collection name")
		return "", false
	}
	return name, true
}

const collectionCountSQL = `(SELECT count(*) FROM saved_collection_items i JOIN posts p ON p.id=i.post_id
 WHERE i.collection_id=c.id AND i.user_id=c.user_id AND p.archived_at IS NULL AND ` + feedAccessSQL + `)`

func (s *server) listSavedCollections(w http.ResponseWriter, r *http.Request) {
	claims, _ := authx.ClaimsFromContext(r.Context())
	rows, err := s.db.Query(r.Context(), `SELECT c.id,c.name,`+collectionCountSQL+` FROM saved_collections c WHERE c.user_id=$2 AND c.id>$1 ORDER BY c.id`, int64(0), claims.UserID)
	if err != nil {
		httpx.Error(w, 503, "cannot load collections")
		return
	}
	defer rows.Close()
	result := []savedCollection{}
	for rows.Next() {
		var item savedCollection
		if err = rows.Scan(&item.ID, &item.Name, &item.PostCount); err != nil {
			httpx.Error(w, 503, "cannot load collections")
			return
		}
		result = append(result, item)
	}
	if rows.Err() != nil {
		httpx.Error(w, 503, "cannot load collections")
		return
	}
	w.Header().Set("Cache-Control", "no-store")
	httpx.JSON(w, 200, result)
}

func (s *server) changeSavedCollection(w http.ResponseWriter, r *http.Request) {
	claims, _ := authx.ClaimsFromContext(r.Context())
	ctx := r.Context()
	var id int64
	var ok bool
	if r.Method != http.MethodPost {
		id, ok = feedID(w, r.PathValue("id"))
		if !ok {
			return
		}
	}
	tx, err := s.db.Begin(ctx)
	if err != nil {
		httpx.Error(w, 503, "cannot update collection")
		return
	}
	defer tx.Rollback(ctx)
	if err = lockSavedCollections(ctx, tx, claims.UserID); err != nil {
		httpx.Error(w, 503, "cannot update collection")
		return
	}
	if id != 0 {
		var exists bool
		if err = tx.QueryRow(ctx, "SELECT EXISTS(SELECT 1 FROM saved_collections WHERE id=$1 AND user_id=$2)", id, claims.UserID).Scan(&exists); err != nil {
			httpx.Error(w, 503, "cannot update collection")
			return
		}
		if !exists {
			httpx.Error(w, 404, "collection not found")
			return
		}
	}
	if r.Method == http.MethodDelete {
		if _, err = tx.Exec(ctx, "DELETE FROM saved_collections WHERE id=$1 AND user_id=$2", id, claims.UserID); err != nil || tx.Commit(ctx) != nil {
			httpx.Error(w, 503, "cannot delete collection")
			return
		}
		w.WriteHeader(204)
		return
	}
	name, ok := collectionName(w, r)
	if !ok {
		return
	}
	status := 200
	if id == 0 {
		var count int
		if err = tx.QueryRow(ctx, "SELECT count(*) FROM saved_collections WHERE user_id=$1", claims.UserID).Scan(&count); err != nil {
			httpx.Error(w, 503, "cannot update collection")
			return
		}
		if count >= maxSavedCollections {
			httpx.Error(w, 409, "collection limit reached")
			return
		}
		err = tx.QueryRow(ctx, "INSERT INTO saved_collections(user_id,name) VALUES($1,$2) RETURNING id", claims.UserID, name).Scan(&id)
		status = 201
	} else {
		_, err = tx.Exec(ctx, "UPDATE saved_collections SET name=$3 WHERE id=$1 AND user_id=$2", id, claims.UserID, name)
	}
	if err != nil {
		var pgerr *pgconn.PgError
		if errors.As(err, &pgerr) && pgerr.Code == "23505" {
			httpx.Error(w, 409, "collection name exists")
			return
		}
		httpx.Error(w, 503, "cannot update collection")
		return
	}
	var item savedCollection
	if err = tx.QueryRow(ctx, `SELECT c.id,c.name,`+collectionCountSQL+` FROM saved_collections c WHERE c.id=$1 AND c.user_id=$2`, id, claims.UserID).Scan(&item.ID, &item.Name, &item.PostCount); err != nil || tx.Commit(ctx) != nil {
		httpx.Error(w, 503, "cannot update collection")
		return
	}
	w.Header().Set("Cache-Control", "no-store")
	httpx.JSON(w, status, item)
}

func (s *server) changeSavedCollectionPost(w http.ResponseWriter, r *http.Request) {
	claims, _ := authx.ClaimsFromContext(r.Context())
	ctx := r.Context()
	collection, ok := feedID(w, r.PathValue("id"))
	if !ok {
		return
	}
	post, ok := feedID(w, r.PathValue("postId"))
	if !ok {
		return
	}
	tx, err := s.db.Begin(ctx)
	if err != nil {
		httpx.Error(w, 503, "cannot update collection")
		return
	}
	defer tx.Rollback(ctx)
	if err = lockSavedCollections(ctx, tx, claims.UserID); err != nil {
		httpx.Error(w, 503, "cannot update collection")
		return
	}
	var exists bool
	if err = tx.QueryRow(ctx, "SELECT EXISTS(SELECT 1 FROM saved_collections WHERE id=$1 AND user_id=$2)", collection, claims.UserID).Scan(&exists); err != nil {
		httpx.Error(w, 503, "cannot update collection")
		return
	}
	if !exists {
		httpx.Error(w, 404, "collection not found")
		return
	}
	if r.Method == http.MethodPut {
		if err = tx.QueryRow(ctx, `SELECT EXISTS(SELECT 1 FROM posts p WHERE p.id=$1 AND p.archived_at IS NULL AND `+feedAccessSQL+`)`, post, claims.UserID).Scan(&exists); err != nil {
			httpx.Error(w, 503, "cannot update collection")
			return
		}
		if !exists {
			httpx.Error(w, 404, "post not found")
			return
		}
		if _, err = tx.Exec(ctx, "INSERT INTO saved_posts(post_id,user_id) VALUES($1,$2) ON CONFLICT DO NOTHING", post, claims.UserID); err == nil {
			_, err = tx.Exec(ctx, "INSERT INTO saved_collection_items(collection_id,user_id,post_id) VALUES($1,$2,$3) ON CONFLICT DO NOTHING", collection, claims.UserID, post)
		}
	} else {
		_, err = tx.Exec(ctx, "DELETE FROM saved_collection_items WHERE collection_id=$1 AND user_id=$2 AND post_id=$3", collection, claims.UserID, post)
	}
	if err != nil || tx.Commit(ctx) != nil {
		httpx.Error(w, 503, "cannot update collection")
		return
	}
	w.WriteHeader(204)
}

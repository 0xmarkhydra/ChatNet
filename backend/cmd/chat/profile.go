package main

import (
	"encoding/json"
	"errors"
	"io"
	"net/http"
	"net/url"
	"strings"
	"time"
	"unicode/utf8"

	"chatnet/internal/authx"
	"chatnet/internal/database"
	"chatnet/internal/httpx"
	"chatnet/internal/mediax"
	"github.com/jackc/pgx/v5/pgconn"
)

type profileState struct {
	followProfileStats
	Username    string    `json:"username"`
	DisplayName string    `json:"displayName"`
	Bio         string    `json:"bio"`
	City        string    `json:"city"`
	Workplace   string    `json:"workplace"`
	School      string    `json:"school"`
	AvatarSet   bool      `json:"avatarSet"`
	CoverSet    bool      `json:"coverSet"`
	UpdatedAt   time.Time `json:"updatedAt"`
}

type profileUpdateResponse struct {
	profileState
	Token string `json:"token"`
}

func normalizeProfileUsername(value string) (string, error) {
	username := strings.ToLower(strings.TrimSpace(value))
	if len(username) < 3 || len(username) > 32 {
		return "", errors.New("username phải có từ 3 đến 32 ký tự")
	}
	for index, r := range username {
		allowed := r >= 'a' && r <= 'z' || r >= '0' && r <= '9' || r == '.' || r == '_' || r == '-'
		if !allowed {
			return "", errors.New("username chỉ gồm chữ thường, số, dấu chấm, gạch dưới hoặc gạch ngang")
		}
		if (index == 0 || index == len(username)-1) && (r == '.' || r == '_' || r == '-') {
			return "", errors.New("username phải bắt đầu và kết thúc bằng chữ hoặc số")
		}
	}
	return username, nil
}

func normalizeProfileDisplayName(value string) (string, error) {
	displayName := strings.TrimSpace(value)
	if !utf8.ValidString(displayName) || strings.ContainsAny(displayName, "\r\n\t") {
		return "", errors.New("tên hiển thị không hợp lệ")
	}
	length := utf8.RuneCountInString(displayName)
	if length < 1 || length > 100 {
		return "", errors.New("tên hiển thị phải có từ 1 đến 100 ký tự")
	}
	return displayName, nil
}

func normalizeProfileShortText(value string, max int, label string) (string, error) {
	value = strings.TrimSpace(value)
	if !utf8.ValidString(value) || strings.ContainsAny(value, "\r\n\t") || utf8.RuneCountInString(value) > max {
		return "", errors.New(label + " không hợp lệ hoặc quá dài")
	}
	for _, r := range value {
		if r < 32 || r == 127 {
			return "", errors.New(label + " chứa ký tự không hợp lệ")
		}
	}
	return value, nil
}

func (s *server) profileForUserID(r *http.Request, userID int64) (profileState, error) {
	var profile profileState
	var avatarRef, coverRef string
	err := s.db.QueryRow(r.Context(), `
		SELECT username,display_name,COALESCE(bio,''),COALESCE(city,''),COALESCE(workplace,''),COALESCE(school,''),COALESCE(avatar_ref,''),COALESCE(cover_ref,''),profile_updated_at
		FROM users WHERE id=$1
	`, userID).Scan(
		&profile.Username,
		&profile.DisplayName,
		&profile.Bio,
		&profile.City,
		&profile.Workplace,
		&profile.School,
		&avatarRef,
		&coverRef,
		&profile.UpdatedAt,
	)
	if err != nil {
		return profileState{}, err
	}
	profile.AvatarSet = avatarRef != ""
	profile.CoverSet = coverRef != ""
	profile.followProfileStats, err = s.followStats(r.Context(), userID, userID)
	return profile, err
}

func (s *server) getProfile(w http.ResponseWriter, r *http.Request) {
	w.Header().Set("Cache-Control", "no-store")
	claims, _ := authx.ClaimsFromContext(r.Context())
	profile, err := s.profileForUserID(r, claims.UserID)
	if err != nil {
		httpx.Error(w, http.StatusNotFound, "profile not found")
		return
	}
	httpx.JSON(w, http.StatusOK, profile)
}

func (s *server) updateProfile(w http.ResponseWriter, r *http.Request) {
	w.Header().Set("Cache-Control", "no-store")
	claims, _ := authx.ClaimsFromContext(r.Context())
	var body struct {
		Username    string  `json:"username"`
		DisplayName string  `json:"displayName"`
		Bio         *string `json:"bio"`
		City        *string `json:"city"`
		Workplace   *string `json:"workplace"`
		School      *string `json:"school"`
	}
	decoder := json.NewDecoder(http.MaxBytesReader(w, r.Body, 4096))
	decoder.DisallowUnknownFields()
	if decoder.Decode(&body) != nil || decoder.Decode(new(any)) != io.EOF {
		httpx.Error(w, http.StatusBadRequest, "invalid body")
		return
	}

	username, err := normalizeProfileUsername(body.Username)
	if err != nil {
		httpx.Error(w, http.StatusBadRequest, err.Error())
		return
	}
	displayName, err := normalizeProfileDisplayName(body.DisplayName)
	if err != nil {
		httpx.Error(w, http.StatusBadRequest, err.Error())
		return
	}

	var bio, city, workplace, school any
	for _, field := range []struct {
		input *string
		max   int
		label string
		value *any
	}{
		{body.Bio, 160, "tiểu sử", &bio},
		{body.City, 100, "thành phố", &city},
		{body.Workplace, 160, "nơi làm việc", &workplace},
		{body.School, 160, "trường học", &school},
	} {
		if field.input == nil {
			continue
		}
		value, err := normalizeProfileShortText(*field.input, field.max, field.label)
		if err != nil {
			httpx.Error(w, http.StatusBadRequest, err.Error())
			return
		}
		*field.value = value
	}

	_, err = s.db.Exec(r.Context(), `
		UPDATE users
		SET username=$1, display_name=$2, bio=COALESCE($3,bio), city=COALESCE($4,city),
		    workplace=COALESCE($5,workplace), school=COALESCE($6,school), profile_updated_at=NOW()
		WHERE id=$7
	`, username, displayName, bio, city, workplace, school, claims.UserID)
	if err != nil {
		var pgErr *pgconn.PgError
		if errors.As(err, &pgErr) && pgErr.Code == "23505" {
			httpx.Error(w, http.StatusConflict, "username đã được sử dụng")
			return
		}
		httpx.Error(w, http.StatusInternalServerError, "cannot update profile")
		return
	}

	profile, err := s.profileForUserID(r, claims.UserID)
	if err != nil {
		httpx.Error(w, http.StatusInternalServerError, "cannot load updated profile")
		return
	}
	token, err := authx.Sign(s.jwtSecret, claims.UserID, profile.Username, profile.DisplayName, claims.SessionID)
	if err != nil {
		httpx.Error(w, http.StatusInternalServerError, "cannot refresh session")
		return
	}
	httpx.JSON(w, http.StatusOK, profileUpdateResponse{profileState: profile, Token: token})
}

func (s *server) updateProfileMedia(w http.ResponseWriter, r *http.Request) {
	w.Header().Set("Cache-Control", "no-store")
	claims, _ := authx.ClaimsFromContext(r.Context())
	var body struct {
		Kind       string                  `json:"kind"`
		Attachment *mediax.AttachmentInput `json:"attachment"`
	}
	decoder := json.NewDecoder(http.MaxBytesReader(w, r.Body, 4096))
	decoder.DisallowUnknownFields()
	if decoder.Decode(&body) != nil || decoder.Decode(new(any)) != io.EOF {
		httpx.Error(w, http.StatusBadRequest, "invalid body")
		return
	}

	kind := strings.ToLower(strings.TrimSpace(body.Kind))
	if kind != "avatar" && kind != "cover" {
		httpx.Error(w, http.StatusBadRequest, "kind must be avatar or cover")
		return
	}

	tx, err := s.db.Begin(r.Context())
	if err != nil {
		httpx.Error(w, 503, "cannot update profile image")
		return
	}
	defer tx.Rollback(r.Context())
	var storageRef any
	if body.Attachment != nil {
		ref, err := s.validateProfileImage(r.Context(), tx, claims.UserID, body.Attachment, "profile media")
		if err != nil {
			profileImageError(w, err)
			return
		}
		storageRef = ref
	}
	switch kind {
	case "avatar":
		_, err = tx.Exec(r.Context(), `
			UPDATE users SET avatar_ref=$1, profile_updated_at=NOW() WHERE id=$2
		`, storageRef, claims.UserID)
	case "cover":
		_, err = tx.Exec(r.Context(), `
			UPDATE users SET cover_ref=$1, profile_updated_at=NOW() WHERE id=$2
		`, storageRef, claims.UserID)
	}
	if err != nil || tx.Commit(r.Context()) != nil {
		httpx.Error(w, http.StatusInternalServerError, "cannot update profile image")
		return
	}

	profile, err := s.profileForUserID(r, claims.UserID)
	if err != nil {
		httpx.Error(w, http.StatusInternalServerError, "cannot load updated profile")
		return
	}
	httpx.JSON(w, http.StatusOK, profile)
}

func (s *server) profileAsset(w http.ResponseWriter, r *http.Request, kind string) {
	w.Header().Set("Cache-Control", "no-store")
	if s.storage == nil || !s.storage.Configured() {
		http.NotFound(w, r)
		return
	}

	username, err := url.PathUnescape(strings.TrimSpace(r.PathValue("username")))
	if err != nil || username == "" {
		http.NotFound(w, r)
		return
	}

	var storageRef string
	var query string
	switch kind {
	case "avatar":
		query = "SELECT COALESCE(avatar_ref,'') FROM users WHERE username=$1"
	case "cover":
		query = "SELECT COALESCE(cover_ref,'') FROM users WHERE username=$1"
	default:
		http.NotFound(w, r)
		return
	}
	if err := s.db.QueryRow(r.Context(), query, username).Scan(&storageRef); err != nil || storageRef == "" {
		http.NotFound(w, r)
		return
	}

	signed, err := s.storage.SignedGetURL(storageRef, 15*time.Minute)
	if err != nil {
		http.NotFound(w, r)
		return
	}
	http.Redirect(w, r, signed, http.StatusTemporaryRedirect)
}

// Visitor profiles expose only public identity fields, never email or privacy settings.
func (s *server) getUserProfile(w http.ResponseWriter, r *http.Request) {
	w.Header().Set("Cache-Control", "no-store")
	claims, _ := authx.ClaimsFromContext(r.Context())
	username, err := normalizeProfileUsername(r.PathValue("username"))
	if err != nil {
		httpx.Error(w, 404, "profile not found")
		return
	}
	var result struct {
		profileState
		ID                  int64  `json:"id"`
		FriendCount         int64  `json:"friendCount"`
		MutualFriendsCount  *int64 `json:"mutualFriendsCount,omitempty"`
		AllowFriendRequests bool   `json:"allowFriendRequests"`
	}
	err = s.db.QueryRow(r.Context(), `
 SELECT u.id,u.username,u.display_name,COALESCE(u.bio,''),COALESCE(u.city,''),
 COALESCE(u.workplace,''),COALESCE(u.school,''),COALESCE(u.avatar_ref,'')<>'',COALESCE(u.cover_ref,'')<>'',
 u.profile_updated_at,u.allow_friend_requests,
 (SELECT count(*) FROM friend_connections fc
   WHERE (fc.user_low=u.id OR fc.user_high=u.id) AND fc.status='accepted'
   AND NOT EXISTS (SELECT 1 FROM user_blocks b
     WHERE (b.blocker_id=fc.user_low AND b.blocked_id=fc.user_high)
        OR (b.blocker_id=fc.user_high AND b.blocked_id=fc.user_low)))
 FROM users u WHERE u.username=$1
 AND NOT EXISTS(SELECT 1 FROM user_blocks b WHERE
 (b.blocker_id=$2 AND b.blocked_id=u.id) OR (b.blocker_id=u.id AND b.blocked_id=$2))
 `, username, claims.UserID).Scan(&result.ID, &result.Username, &result.DisplayName, &result.Bio, &result.City, &result.Workplace, &result.School,
		&result.AvatarSet, &result.CoverSet, &result.UpdatedAt, &result.AllowFriendRequests, &result.FriendCount)
	if err != nil {
		httpx.Error(w, 404, "profile not found")
		return
	}
	if result.ID != claims.UserID {
		counts, e := database.MutualFriendsCounts(r.Context(), s.db, claims.UserID, []int64{result.ID})
		if e != nil {
			httpx.Error(w, 503, "cannot load mutual friends")
			return
		}
		result.MutualFriendsCount = counts[result.ID]
	}
	result.followProfileStats, err = s.followStats(r.Context(), result.ID, claims.UserID)
	if err != nil {
		httpx.Error(w, 503, "cannot load follows")
		return
	}
	httpx.JSON(w, 200, result)
}

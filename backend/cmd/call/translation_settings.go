package main

import (
	"encoding/json"
	"errors"
	"io"
	"net/http"
	"strings"

	"chatnet/internal/authx"
	"chatnet/internal/httpx"
	"github.com/jackc/pgx/v5"
)

// Preferences describe presentation and audio controls, never voice consent,
// a connected hardware identifier or a request to start the AI provider.
type callTranslationSettings struct {
	AutoStart          bool   `json:"autoStart"`
	SpokenLanguage     string `json:"spokenLanguage"`
	TargetLanguage     string `json:"targetLanguage"`
	DuckingDB          int    `json:"duckingDb"`
	BilingualSubtitles bool   `json:"bilingualSubtitles"`
	NoiseCancellation  bool   `json:"noiseCancellation"`
	AudioOutput        string `json:"audioOutput"`
}

func defaultCallTranslationSettings() callTranslationSettings {
	return callTranslationSettings{SpokenLanguage: "vi", TargetLanguage: "ja", DuckingDB: 14, BilingualSubtitles: true, NoiseCancellation: true, AudioOutput: "auto"}
}

func (s *server) getCallTranslationSettings(w http.ResponseWriter, r *http.Request) {
	claims, _ := authx.ClaimsFromContext(r.Context())
	var v callTranslationSettings
	err := s.db.QueryRow(r.Context(), `SELECT auto_start,spoken_language,target_language,ducking_db,bilingual_subtitles,noise_cancellation,audio_output
        FROM call_translation_settings WHERE user_id=$1`, claims.UserID).Scan(&v.AutoStart, &v.SpokenLanguage, &v.TargetLanguage, &v.DuckingDB, &v.BilingualSubtitles, &v.NoiseCancellation, &v.AudioOutput)
	if errors.Is(err, pgx.ErrNoRows) {
		v = defaultCallTranslationSettings()
	} else if err != nil {
		httpx.Error(w, 503, "cannot load call translation settings")
		return
	}
	w.Header().Set("Cache-Control", "no-store")
	httpx.JSON(w, 200, v)
}

func (s *server) putCallTranslationSettings(w http.ResponseWriter, r *http.Request) {
	claims, _ := authx.ClaimsFromContext(r.Context())
	var body struct {
		AutoStart          *bool   `json:"autoStart"`
		SpokenLanguage     *string `json:"spokenLanguage"`
		TargetLanguage     *string `json:"targetLanguage"`
		DuckingDB          *int    `json:"duckingDb"`
		BilingualSubtitles *bool   `json:"bilingualSubtitles"`
		NoiseCancellation  *bool   `json:"noiseCancellation"`
		AudioOutput        *string `json:"audioOutput"`
	}
	d := json.NewDecoder(http.MaxBytesReader(w, r.Body, 4096))
	d.DisallowUnknownFields()
	if d.Decode(&body) != nil || d.Decode(new(any)) != io.EOF {
		httpx.Error(w, 400, "invalid translation settings")
		return
	}
	for _, code := range []*string{body.SpokenLanguage, body.TargetLanguage} {
		if code != nil {
			value, ok := supportedGeminiLiveLanguages[strings.ToLower(strings.TrimSpace(*code))]
			if !ok {
				httpx.Error(w, 400, "unsupported language")
				return
			}
			*code = value
		}
	}
	if body.DuckingDB != nil && (*body.DuckingDB < 0 || *body.DuckingDB > 30) {
		httpx.Error(w, 400, "duckingDb must be 0 to 30")
		return
	}
	if body.AudioOutput != nil {
		switch *body.AudioOutput {
		case "auto", "speaker", "earpiece", "bluetooth":
		default:
			httpx.Error(w, 400, "unsupported audio output")
			return
		}
	}
	var v callTranslationSettings
	err := s.db.QueryRow(r.Context(), `INSERT INTO call_translation_settings(user_id,auto_start,spoken_language,target_language,ducking_db,bilingual_subtitles,noise_cancellation,audio_output)
        VALUES($1,COALESCE($2::bool,FALSE),COALESCE($3::text,'vi'),COALESCE($4::text,'ja'),COALESCE($5::int,14),COALESCE($6::bool,TRUE),COALESCE($7::bool,TRUE),COALESCE($8::text,'auto'))
        ON CONFLICT(user_id) DO UPDATE SET auto_start=COALESCE($2::bool,call_translation_settings.auto_start),
            spoken_language=COALESCE($3::text,call_translation_settings.spoken_language),
            target_language=COALESCE($4::text,call_translation_settings.target_language),
            ducking_db=COALESCE($5::int,call_translation_settings.ducking_db),
            bilingual_subtitles=COALESCE($6::bool,call_translation_settings.bilingual_subtitles),
            noise_cancellation=COALESCE($7::bool,call_translation_settings.noise_cancellation),
            audio_output=COALESCE($8::text,call_translation_settings.audio_output),updated_at=NOW()
        RETURNING auto_start,spoken_language,target_language,ducking_db,bilingual_subtitles,noise_cancellation,audio_output`,
		claims.UserID, body.AutoStart, body.SpokenLanguage, body.TargetLanguage, body.DuckingDB, body.BilingualSubtitles, body.NoiseCancellation, body.AudioOutput).
		Scan(&v.AutoStart, &v.SpokenLanguage, &v.TargetLanguage, &v.DuckingDB, &v.BilingualSubtitles, &v.NoiseCancellation, &v.AudioOutput)
	if err != nil {
		httpx.Error(w, 503, "cannot save call translation settings")
		return
	}
	w.Header().Set("Cache-Control", "no-store")
	httpx.JSON(w, 200, v)
}

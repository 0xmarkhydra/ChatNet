package main

import (
	"context"
	"encoding/base64"
	"encoding/json"
	"fmt"
	"io"
	"log"
	"net/http"
	"strings"
	"sync"
	"time"

	"chatnet/internal/authx"
	"chatnet/internal/config"
	"chatnet/internal/httpx"
	"github.com/gorilla/websocket"
)

type interpretationTicket struct {
	UserID       int64
	SessionID    string
	Source       string
	Target       string
	SpeakerAware bool
}

func interpretationLanguage(code string) string {
	return supportedGeminiLiveLanguages[strings.ToLower(strings.TrimSpace(code))]
}

func interpretationTicketKey(ticket string) string {
	return "ambient:" + translationTicketKey(ticket)
}

// Dedicated ambient endpoint. No synthetic call or relaxation of call consent.
func (s *server) createInterpretationSession(w http.ResponseWriter, r *http.Request) {
	claims, ok := authx.ClaimsFromContext(r.Context())
	if !ok {
		httpx.Error(w, 401, "unauthorized")
		return
	}
	var body struct {
		Source       string `json:"source"`
		Target       string `json:"target"`
		Consent      bool   `json:"consent"`
		SpeakerAware bool   `json:"speakerAware"`
	}
	decoder := json.NewDecoder(http.MaxBytesReader(w, r.Body, 2048))
	decoder.DisallowUnknownFields()
	if decoder.Decode(&body) != nil || decoder.Decode(&struct{}{}) != io.EOF || !body.Consent {
		httpx.Error(w, 400, "invalid request or missing consent")
		return
	}
	source, target := interpretationLanguage(body.Source), interpretationLanguage(body.Target)
	if source == "" || target == "" || source == target {
		httpx.Error(w, 400, "choose two distinct supported languages")
		return
	}
	if body.SpeakerAware && (!speakerAwareLanguage(source) || !speakerAwareLanguage(target)) {
		httpx.Error(w, 400, "speaker language unsupported")
		return
	}
	if !s.allow(w, r, "ambient-interpretation-ticket", claims.UserID, 8, time.Minute) {
		return
	}
	if strings.TrimSpace(config.Env("GEMINI_API_KEY", "")) == "" {
		httpx.Error(w, 503, "interpretation not configured")
		return
	}
	ticket, err := secureID("cnai_", 24)
	if err != nil {
		httpx.Error(w, 500, "cannot create session")
		return
	}
	raw, _ := json.Marshal(interpretationTicket{UserID: claims.UserID, SessionID: claims.SessionID, Source: source, Target: target, SpeakerAware: body.SpeakerAware})
	if s.redis.Set(r.Context(), interpretationTicketKey(ticket), raw, translationTicketTTL).Err() != nil {
		httpx.Error(w, 503, "session unavailable")
		return
	}
	w.Header().Set("Cache-Control", "no-store")
	httpx.JSON(w, 200, map[string]any{"ticket": ticket, "speakerAware": body.SpeakerAware})
}

// Native clients need not send Origin; a one-use authenticated ticket is still
// mandatory. Allow the deployed Flutter Web origin in addition to the web app.
func interpretationAllowedOrigin(r *http.Request) bool {
	origins := r.Header.Values("Origin")
	if len(origins) == 0 {
		return true
	}
	if len(origins) != 1 || origins[0] == "" {
		return false
	}
	origin := origins[0]
	if origin == "https://chatnet-flutter-web-production.up.railway.app" {
		return true
	}
	return translationAllowedOrigin(r)
}

var interpretationUpgrader = websocket.Upgrader{
	CheckOrigin: interpretationAllowedOrigin,
}

func interpretationSetup(target string) map[string]any {
	// Separate configurable model: existing in-call setup is not changed.
	model := config.Env("GEMINI_INTERPRETATION_MODEL", "gemini-4-live-translate")
	return liveTranslationSetup(model, target)
}

type interpretationTranscript struct {
	Text     string `json:"text"`
	Language string `json:"languageCode"`
	Finished bool   `json:"finished"`
}

type interpretationEvent struct {
	Type     string `json:"type"`
	Source   string `json:"source,omitempty"`
	Target   string `json:"target,omitempty"`
	Text     string `json:"text,omitempty"`
	Finished bool   `json:"finished,omitempty"`
}

func interpretationLanguageMatches(code, expected string) bool {
	if code == "" {
		return false
	}
	a, b := interpretationLanguage(code), interpretationLanguage(expected)
	if a != "" && a == b {
		return true
	}
	// Providers may emit regional tags for a base language. Do not conflate
	// separately selected Chinese scripts or Portuguese variants.
	return !strings.Contains(expected, "-") && strings.EqualFold(strings.Split(code, "-")[0], expected)
}

func interpretationEvents(raw []byte, source, target string) []interpretationEvent {
	return interpretationEventsForDirection(raw, source, target, false)
}

func interpretationEventsForDirection(raw []byte, source, target string, confirmed bool) []interpretationEvent {
	var message struct {
		ServerContent struct {
			Input        interpretationTranscript `json:"inputTranscription"`
			Output       interpretationTranscript `json:"outputTranscription"`
			TurnComplete bool                     `json:"turnComplete"`
		} `json:"serverContent"`
	}
	if json.Unmarshal(raw, &message) != nil {
		return nil
	}
	c := message.ServerContent
	events := []interpretationEvent{}
	// Only associate input text with a direction if the provider supplied a
	// matching language tag. Never infer a person's identity from their voice.
	if len(c.Input.Text) <= 4000 && c.Input.Text != "" && (interpretationLanguageMatches(c.Input.Language, source) || (confirmed && c.Input.Language == "")) {
		events = append(events, interpretationEvent{"original", source, target, c.Input.Text, c.Input.Finished})
	}
	// The fixed target model suppresses target-language echo; reject explicitly
	// mismatched output tags. Some provider versions omit the output tag.
	if len(c.Output.Text) <= 4000 && c.Output.Text != "" && (c.Output.Language == "" || interpretationLanguageMatches(c.Output.Language, target)) {
		events = append(events, interpretationEvent{"translated", source, target, c.Output.Text, c.Output.Finished})
	}
	if c.TurnComplete {
		events = append(events, interpretationEvent{Type: "boundary", Source: source, Target: target})
	}
	return events
}

// Audio is opt-in at WebSocket setup; older clients continue receiving text only.
func interpretationAudioEvents(raw []byte, source, target string) []map[string]string {
	var message struct {
		ServerContent struct {
			Output    interpretationTranscript `json:"outputTranscription"`
			ModelTurn struct {
				Parts []struct {
					InlineData struct {
						MimeType string `json:"mimeType"`
						Data     string `json:"data"`
					} `json:"inlineData"`
				} `json:"parts"`
			} `json:"modelTurn"`
		} `json:"serverContent"`
	}
	if json.Unmarshal(raw, &message) != nil {
		return nil
	}
	c := message.ServerContent
	if c.Output.Language != "" && !interpretationLanguageMatches(c.Output.Language, target) {
		return nil
	}
	var events []map[string]string
	for _, part := range c.ModelTurn.Parts {
		a := part.InlineData
		mime := strings.ReplaceAll(strings.ToLower(a.MimeType), " ", "")
		if (mime != "audio/pcm" && mime != "audio/pcm;rate=24000") || len(a.Data) == 0 || len(a.Data) > 256*1024 {
			continue
		}
		pcm, err := base64.StdEncoding.DecodeString(a.Data)
		if err != nil || len(pcm) == 0 || len(pcm)%2 != 0 {
			continue
		}
		events = append(events, map[string]string{"type": "audio", "source": source, "target": target, "data": a.Data})
	}
	return events
}

func (s *server) streamInterpretation(w http.ResponseWriter, r *http.Request) {
	if r.URL.RawQuery != "" {
		http.Error(w, "credentials must not be in URL", 400)
		return
	}
	client, err := interpretationUpgrader.Upgrade(w, r, nil)
	if err != nil {
		return
	}
	defer client.Close()
	client.SetReadLimit(2048)
	_ = client.SetReadDeadline(time.Now().Add(8 * time.Second))
	var hello struct {
		Ticket          string `json:"ticket"`
		Audio           bool   `json:"audio"`
		DetectLanguage  bool   `json:"detectLanguage"`
		StrictDirection bool   `json:"strictDirection"`
	}
	if client.ReadJSON(&hello) != nil || len(hello.Ticket) < 20 || len(hello.Ticket) > 120 {
		return
	}
	raw, err := s.redis.GetDel(r.Context(), interpretationTicketKey(hello.Ticket)).Bytes()
	var ticket interpretationTicket
	var sendMu sync.Mutex
	sendBatch := func(events ...any) error {
		sendMu.Lock()
		defer sendMu.Unlock()
		_ = client.SetWriteDeadline(time.Now().Add(5 * time.Second))
		for _, event := range events {
			if err := client.WriteJSON(event); err != nil {
				return err
			}
		}
		return nil
	}
	send := func(event any) error { return sendBatch(event) }
	fail := func() { _ = send(map[string]string{"type": "error"}) }
	report := func(code string, err error) {
		log.Printf("ambient interpretation failure code=%s detail=%s", code, safeTranslationError(err))
		_ = send(map[string]string{"type": "error", "code": code})
	}
	if err != nil || json.Unmarshal(raw, &ticket) != nil || ticket.UserID <= 0 || ticket.SessionID == "" ||
		interpretationLanguage(ticket.Source) != ticket.Source || interpretationLanguage(ticket.Target) != ticket.Target || ticket.Source == ticket.Target {
		fail()
		return
	}
	claims := &authx.Claims{UserID: ticket.UserID, SessionID: ticket.SessionID}
	active, err := authx.SessionActiveCached(r.Context(), s.db, s.redis, claims)
	if err != nil || !active {
		fail()
		return
	}
	// Limit to one ambient session (two provider sockets) per authenticated user.
	key := fmt.Sprintf("chatnet:ambient:active:%d", ticket.UserID)
	acquired, err := s.redis.SetNX(r.Context(), key, hello.Ticket, 32*time.Minute).Result()
	if err != nil || !acquired {
		fail()
		return
	}
	defer func() {
		releaseCtx, releaseCancel := context.WithTimeout(context.Background(), 3*time.Second)
		defer releaseCancel()
		s.redis.Eval(releaseCtx, `if redis.call("GET",KEYS[1])==ARGV[1] then return redis.call("DEL",KEYS[1]) else return 0 end`, []string{key}, hello.Ticket)
	}()
	ctx, cancel := context.WithTimeout(r.Context(), 30*time.Minute)
	defer cancel()
	go func() {
		ticker := time.NewTicker(5 * time.Second)
		defer ticker.Stop()
		for {
			select {
			case <-ctx.Done():
				return
			case <-ticker.C:
				allowed, err := authx.SessionActiveCached(ctx, s.db, s.redis, claims)
				if err != nil || !allowed {
					fail()
					cancel()
					return
				}
			}
		}
	}()
	if ticket.SpeakerAware {
		if !speakerAwareLanguage(ticket.Source) || !speakerAwareLanguage(ticket.Target) {
			fail()
			return
		}
		go func() { <-ctx.Done(); _ = client.Close() }()
		runSpeakerInterpretation(ctx, cancel, client, ticket, send)
		return
	}
	type direction struct {
		source, target string
		conn           *websocket.Conn
		err            error
	}
	directions := []direction{{source: ticket.Source, target: ticket.Target}, {source: ticket.Target, target: ticket.Source}}
	var wg sync.WaitGroup
	for i := range directions {
		wg.Add(1)
		go func(i int) {
			defer wg.Done()
			d := &directions[i]
			d.conn, d.err = connectGeminiLiveWithSetup(ctx, interpretationSetup(d.target))
		}(i)
	}
	wg.Wait()
	for _, d := range directions {
		if d.conn != nil {
			defer d.conn.Close()
		}
	}
	for _, d := range directions {
		if d.err != nil || d.conn == nil {
			report("provider_unavailable", d.err)
			return
		}
	}
	// Close both provider sockets and client when any stream ends or the session
	// is revoked. This also interrupts blocking reads.
	go func() {
		<-ctx.Done()
		_ = client.Close()
		for _, d := range directions {
			_ = d.conn.Close()
		}
	}()
	routed := hello.DetectLanguage && hello.Audio && hello.StrictDirection
	if send(map[string]any{"type": "ready", "audio": hello.Audio, "detectLanguage": routed}) != nil {
		return
	}
	for _, d := range directions {
		go func(d direction) {
			defer cancel()
			d.conn.SetReadLimit(1024 * 1024)
			gate := interpretationDirectionGate{source: d.source, target: d.target}
			for {
				_, raw, err := d.conn.ReadMessage()
				if err != nil {
					if ctx.Err() == nil {
						report("provider_disconnected", err)
					}
					return
				}
				frames := [][]byte{raw}
				if hello.StrictDirection {
					frames = gate.accept(raw)
				}
				for _, frame := range frames {
					if hello.Audio {
						for _, event := range interpretationAudioEvents(frame, d.source, d.target) {
							if send(event) != nil {
								return
							}
						}
					}
					for _, event := range interpretationEventsForDirection(frame, d.source, d.target, hello.StrictDirection) {
						if routed && event.Type != "boundary" {
							continue
						}
						if send(event) != nil {
							return
						}
					}
				}
			}
		}(d)
	}
	// Only the reader writes provider sockets. Each mic tick advances both
	// clocks by exactly one frame, including while language detection runs.
	vad := speakerVAD{shortReplies: true}
	var turns chan []byte
	var replies <-chan routedReply
	var playing routedReply
	if routed {
		turns = make(chan []byte, 4)
		replies = routeReplies(ctx, ticket, turns, spokenLanguage)
	}
	client.SetReadLimit(translationMaxPCM)
	for {
		_ = client.SetReadDeadline(time.Now().Add(20 * time.Second))
		kind, frame, err := client.ReadMessage()
		if err != nil {
			if ctx.Err() == nil {
				log.Printf("ambient interpretation client ended detail=%s", interpretationClientCloseCode(err))
			}
			cancel()
			return
		}
		if kind != websocket.BinaryMessage || len(frame) == 0 || len(frame) > translationMaxPCM || len(frame)%2 != 0 {
			fail()
			return
		}
		if routed {
			if len(playing.pcm) == 0 {
				select {
				case playing = <-replies:
					if playing.err != nil {
						report("provider_unavailable", playing.err)
						return
					}
					if playing.source != "" {
						if sendBatch(interpretationEvent{"original", playing.source, playing.target, playing.original, true}, interpretationEvent{"translated", playing.source, playing.target, playing.translation, true}) != nil {
							return
						}
					}
				default:
				}
			}
			if pcm := vad.push(frame, false); pcm != nil {
				select {
				case turns <- pcm:
				default:
					report("provider_unavailable", fmt.Errorf("interpretation backlog"))
					return
				}
			}
			clear(frame)
		}
		for _, d := range directions {
			pcm := frame
			if routed && len(playing.pcm) > 0 && d.source == playing.source {
				pcm = playing.pcm[:min(len(playing.pcm), len(frame))]
				playing.pcm = playing.pcm[len(pcm):]
			}
			message := map[string]any{"realtimeInput": map[string]any{"audio": map[string]string{"data": base64.StdEncoding.EncodeToString(pcm), "mimeType": "audio/pcm;rate=16000"}}}
			_ = d.conn.SetWriteDeadline(time.Now().Add(3 * time.Second))
			if err := d.conn.WriteJSON(message); err != nil {
				report("provider_disconnected", err)
				return
			}
		}
	}
}

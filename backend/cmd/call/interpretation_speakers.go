package main

import (
	"bytes"
	"context"
	"encoding/base64"
	"encoding/binary"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"log"
	"math"
	"net/http"
	"sort"
	"strconv"
	"strings"
	"time"
	"unicode"
	"unicode/utf8"

	"chatnet/internal/config"
	"github.com/gorilla/websocket"
)

const speakerPCMSecond = 32000
const speakerMaxTurn = 5 * speakerPCMSecond
const speakerMaxSample = 8 * speakerPCMSecond
const speakerCalibrationTimeout = 30 * time.Second

// Intersection of documented Transcribe languages and the text translation catalog.
func speakerAwareLanguage(code string) bool {
	switch code {
	case "af", "am", "ar", "hy", "az", "be", "bn", "bg", "my", "ca", "zh-Hans", "hr", "cs", "da", "nl", "en", "et", "fil", "fi", "fr", "gl", "ka", "de", "el", "gu", "ha", "he", "hi", "hu", "is", "id", "it", "ja", "jv", "kn", "kk", "km", "ko", "lv", "lt", "mk", "ms", "ml", "mr", "mn", "ne", "no", "fa", "pl", "pt-BR", "pa", "ro", "ru", "sr", "sd", "sk", "sl", "es", "sw", "sv", "ta", "te", "th", "tr", "uk", "uz", "vi":
		return true
	}
	return false
}

// Session-local adaptive energy gate. It is not a speaker recognition model:
// actual speaker labels come from Gemini Transcribe's diarization annotations.
type speakerVAD struct {
	shortReplies  bool
	noise, peak   float64
	pre, pcm      []byte
	voiced, quiet int
}

func (v *speakerVAD) reset() { v.pre = nil; v.pcm = nil; v.voiced = 0; v.quiet = 0; v.peak = 0 }
func (v *speakerVAD) push(frame []byte, calibration bool) []byte {
	if len(frame) == 0 || len(frame)%2 != 0 {
		return nil
	}
	var sum, square float64
	for i := 0; i < len(frame); i += 2 {
		x := float64(int16(binary.LittleEndian.Uint16(frame[i:]))) / 32768
		sum += x
		square += x * x
	}
	n := float64(len(frame) / 2)
	rms := math.Sqrt(math.Max(0, square/n-math.Pow(sum/n, 2)))
	if v.noise == 0 {
		v.noise = .002
	}
	threshold := math.Max(.008, math.Min(.035, v.noise*3))
	if v.shortReplies {
		// Allow a pause above the absolute noise floor after a louder phrase.
		v.peak = math.Max(v.peak, rms)
		threshold = math.Max(threshold, math.Min(.025, v.peak/6))
	}
	speech := rms > threshold
	if !speech && len(v.pcm) == 0 {
		v.noise = .95*v.noise + .05*rms
	}
	if len(v.pcm) == 0 && !speech {
		v.pre = append(v.pre, frame...)
		if len(v.pre) > speakerPCMSecond/5 {
			v.pre = append([]byte(nil), v.pre[len(v.pre)-speakerPCMSecond/5:]...)
		}
		return nil
	}
	if len(v.pcm) == 0 {
		v.pcm = append(v.pcm, v.pre...)
		v.pre = nil
	}
	v.pcm = append(v.pcm, frame...)
	if speech {
		v.voiced += len(frame)
		v.quiet = 0
	} else {
		v.quiet += len(frame)
	}
	minVoice := speakerPCMSecond / 2
	if v.shortReplies {
		minVoice = speakerPCMSecond / 5
	}
	maxPCM := speakerMaxTurn
	quietLimit := speakerPCMSecond * 2 / 5
	if v.shortReplies {
		// Preserve brief in-sentence pauses before sending a standalone clip.
		quietLimit = speakerPCMSecond * 48 / 100
	}
	if calibration {
		minVoice = speakerPCMSecond * 3 / 2
		maxPCM = speakerMaxSample
		quietLimit = speakerPCMSecond * 3 / 4
	}
	// Short pauses finalize normal utterances; retain several short phrases in
	// each calibration sample until enough voiced audio has been collected.
	if v.quiet >= quietLimit && v.voiced >= minVoice || len(v.pcm) >= maxPCM {
		out := v.pcm
		enough := v.voiced >= minVoice
		v.reset()
		if enough {
			return out
		}
	}
	if !calibration && v.quiet >= quietLimit && v.voiced < minVoice {
		v.reset()
	}
	return nil
}

type speakerWord struct {
	Type    string `json:"type"`
	Text    string `json:"text"`
	Speaker string `json:"speaker"`
	Start   string `json:"start_offset"`
	End     string `json:"end_offset"`
}
type speakerUtterance struct {
	Type    string `json:"type"`
	Speaker string `json:"speaker"`
	Source  string `json:"source"`
	Target  string `json:"target"`
	Text    string `json:"text"`
}
type timedSpeakerWord struct {
	speakerWord
	start, end float64
}

func speakerOffset(raw string) (float64, bool) {
	if !strings.HasSuffix(raw, "s") {
		return 0, false
	}
	n, err := strconv.ParseFloat(strings.TrimSuffix(raw, "s"), 64)
	return n, err == nil && !math.IsInf(n, 0) && !math.IsNaN(n) && n >= 0
}
func speakerWords(raw []byte, total float64) ([]timedSpeakerWord, error) {
	var response struct {
		Status string `json:"status"`
		Steps  []struct {
			Content []struct {
				Annotations []speakerWord `json:"annotations"`
			} `json:"content"`
		} `json:"steps"`
	}
	if json.Unmarshal(raw, &response) != nil || response.Status != "completed" {
		return nil, errors.New("transcription unavailable")
	}
	words := []timedSpeakerWord{}
	for _, step := range response.Steps {
		for _, c := range step.Content {
			for _, w := range c.Annotations {
				a, ok := speakerOffset(w.Start)
				b, ok2 := speakerOffset(w.End)
				if w.Type != "word_info" || !ok || !ok2 || b < a || b > total+.15 || strings.TrimSpace(w.Text) == "" || len(w.Text) > 512 {
					continue
				}
				words = append(words, timedSpeakerWord{w, a, b})
				if len(words) > 2000 {
					return nil, errors.New("transcript too large")
				}
			}
		}
	}
	sort.SliceStable(words, func(i, j int) bool { return words[i].start < words[j].start })
	return words, nil
}
func sampleSpeaker(words []timedSpeakerWord, start, end float64) string {
	count := map[string]int{}
	total := 0
	for _, w := range words {
		if w.start < start || w.end > end {
			continue
		}
		total++
		if w.Speaker != "" {
			count[w.Speaker]++
		}
	}
	for id, n := range count {
		if n >= 2 && n*5 >= total*4 {
			return id
		}
	}
	return ""
}
func appendSpeakerWord(text, word string) string {
	if text == "" {
		return strings.TrimSpace(word)
	}
	if strings.HasPrefix(word, " ") {
		return text + word
	}
	a, _ := utf8.DecodeLastRuneInString(text)
	b, _ := utf8.DecodeRuneInString(word)
	if unicode.Is(unicode.Han, a) && unicode.Is(unicode.Han, b) || unicode.Is(unicode.Hiragana, b) || unicode.Is(unicode.Katakana, b) || unicode.IsPunct(b) {
		return text + word
	}
	return text + " " + word
}

// Labels are local to each provider request. Map them using timestamps of
// both calibration clips, never assume that spk_1 means the same person.
func calibratedUtterances(words []timedSpeakerWord, selfEnd, otherStart, otherEnd, turnStart float64, ticket interpretationTicket) ([]speakerUtterance, bool) {
	self := sampleSpeaker(words, 0, selfEnd)
	other := sampleSpeaker(words, otherStart, otherEnd)
	calibrated := self != "" && other != "" && self != other
	out := []speakerUtterance{}
	for _, w := range words {
		if w.start < turnStart {
			continue
		}
		side, from, to := "unknown", ticket.Source, ticket.Target
		if calibrated && w.Speaker == self {
			side, from, to = "self", ticket.Target, ticket.Source
		}
		if calibrated && w.Speaker == other {
			side = "other"
		}
		if len(out) == 0 || out[len(out)-1].Speaker != side || len(out[len(out)-1].Text)+len(w.Text) > 2000 {
			out = append(out, speakerUtterance{"utterance", side, from, to, ""})
		}
		out[len(out)-1].Text = appendSpeakerWord(out[len(out)-1].Text, w.Text)
	}
	return out, calibrated
}
func speakerWAV(pcm []byte) []byte {
	wav := make([]byte, 44+len(pcm))
	copy(wav, "RIFF")
	binary.LittleEndian.PutUint32(wav[4:], uint32(len(wav)-8))
	copy(wav[8:], "WAVEfmt ")
	binary.LittleEndian.PutUint32(wav[16:], 16)
	binary.LittleEndian.PutUint16(wav[20:], 1)
	binary.LittleEndian.PutUint16(wav[22:], 1)
	binary.LittleEndian.PutUint32(wav[24:], 16000)
	binary.LittleEndian.PutUint32(wav[28:], 32000)
	binary.LittleEndian.PutUint16(wav[32:], 2)
	binary.LittleEndian.PutUint16(wav[34:], 16)
	copy(wav[36:], "data")
	binary.LittleEndian.PutUint32(wav[40:], uint32(len(pcm)))
	copy(wav[44:], pcm)
	return wav
}
func speakerTranscribe(ctx context.Context, pcm []byte) ([]timedSpeakerWord, error) {
	raw, err := speakerTranscribeRaw(ctx, pcm, true)
	if err != nil {
		return nil, err
	}
	return speakerWords(raw, float64(len(pcm))/speakerPCMSecond)
}

// Recover the current utterance alone, never expose or translate reference samples
// if the provider omits time offsets or does not transcribe the end of the clip.
func speakerPlainText(raw []byte) (string, error) {
	var response struct {
		Status string `json:"status"`
		Steps  []struct {
			Type    string `json:"type"`
			Content []struct {
				Type string `json:"type"`
				Text string `json:"text"`
			} `json:"content"`
		} `json:"steps"`
	}
	if json.Unmarshal(raw, &response) != nil || response.Status != "completed" {
		return "", errors.New("transcription unavailable")
	}
	var parts []string
	for _, step := range response.Steps {
		if step.Type != "model_output" {
			continue
		}
		for _, item := range step.Content {
			if item.Type == "text" && strings.TrimSpace(item.Text) != "" {
				parts = append(parts, strings.TrimSpace(item.Text))
			}
		}
	}
	text := strings.Join(parts, " ")
	if len(text) > 2000 {
		return "", errors.New("transcript too large")
	}
	return text, nil
}

func speakerTranscribeRaw(ctx context.Context, pcm []byte, diarize bool) ([]byte, error) {
	// Official Gemini Transcribe unary API supports speaker and word timestamps.
	// Inline WAV, no file uploads or stored interaction state.
	mode := map[string]any{"type": "verbatim"}
	if diarize {
		mode["diarization_mode"] = "speaker"
		mode["timestamp_granularities"] = []string{"word"}
	}
	body := map[string]any{
		"model":             "models/gemini-3.5-transcribe",
		"store":             false,
		"input":             []any{map[string]any{"type": "audio", "mime_type": "audio/wav", "data": base64.StdEncoding.EncodeToString(speakerWAV(pcm))}},
		"generation_config": map[string]any{"transcription_config": map[string]any{"mode": mode}},
	}
	raw, err := json.Marshal(body)
	if err != nil {
		return nil, err
	}
	request, err := http.NewRequestWithContext(ctx, http.MethodPost, "https://generativelanguage.googleapis.com/v1beta/interactions", bytes.NewReader(raw))
	if err != nil {
		return nil, err
	}
	request.Header.Set("Content-Type", "application/json")
	request.Header.Set("x-goog-api-key", strings.TrimSpace(config.Env("GEMINI_API_KEY", "")))
	resp, err := (&http.Client{Timeout: 15 * time.Second}).Do(request)
	if err != nil {
		return nil, errors.New("speaker transcription unavailable")
	}
	defer resp.Body.Close()
	if resp.StatusCode != 200 {
		if resp.StatusCode == http.StatusTooManyRequests {
			return nil, errGeminiQuota
		}
		log.Printf("ambient speaker transcription provider status=%d", resp.StatusCode)
		return nil, fmt.Errorf("speaker transcription status %d", resp.StatusCode)
	}
	result, err := io.ReadAll(io.LimitReader(resp.Body, 1024*1024+1))
	if err != nil || len(result) > 1024*1024 {
		return nil, errors.New("speaker response unavailable")
	}
	return result, nil
}
func runSpeakerInterpretation(ctx context.Context, cancel context.CancelFunc, client *websocket.Conn, ticket interpretationTicket, send func(any) error) {
	// Capture only after explicit consent + ready. Samples and pending audio are
	// memory-only, bounded, discarded on stop; no voiceprints in account storage.
	fail := func(code string) { _ = send(map[string]string{"type": "error", "code": code}); cancel() }
	phase := 0
	samples := [2][]byte{}
	phaseStart := time.Now()
	gate := speakerVAD{}
	jobs := make(chan []byte, 2)
	workerDone := make(chan struct{})
	workerStarted := false
	checking := make(chan struct{})
	defer func() {
		cancel()
		if workerStarted {
			<-workerDone
		}
	}()
	if send(map[string]string{"type": "ready"}) != nil || send(map[string]string{"type": "calibration", "phase": "self"}) != nil {
		return
	}
	client.SetReadLimit(translationMaxPCM)
	// Token bucket bounds audio-to-provider cost even for a malicious client.
	allowance := float64(speakerPCMSecond * 2)
	last := time.Now()
	for {
		_ = client.SetReadDeadline(time.Now().Add(20 * time.Second))
		kind, frame, err := client.ReadMessage()
		if err != nil {
			return
		}
		now := time.Now()
		allowance = math.Min(float64(speakerPCMSecond*2), allowance+now.Sub(last).Seconds()*speakerPCMSecond*1.1)
		last = now
		if kind != websocket.BinaryMessage || len(frame) == 0 || len(frame) > translationMaxPCM || len(frame)%2 != 0 || float64(len(frame)) > allowance {
			fail("invalid_audio")
			return
		}
		allowance -= float64(len(frame))
		if phase < 2 && now.Sub(phaseStart) > speakerCalibrationTimeout {
			fail("speaker_sample_timeout")
			return
		}
		if phase == 2 {
			select {
			case <-checking:
			default:
				continue
			}
		}
		pcm := gate.push(frame, phase < 2)
		if pcm == nil {
			continue
		}
		if phase < 2 {
			samples[phase] = pcm
			phase++
			phaseStart = now
			if phase == 1 {
				if send(map[string]string{"type": "calibration", "phase": "other"}) != nil {
					return
				}
				continue
			}
			if send(map[string]string{"type": "calibration", "phase": "checking"}) != nil {
				return
			}
			workerStarted = true
			go func() {
				defer close(workerDone)
				sep := make([]byte, speakerPCMSecond/2)
				ref := append([]byte(nil), samples[0]...)
				selfEnd := float64(len(ref)) / speakerPCMSecond
				ref = append(ref, sep...)
				otherStart := float64(len(ref)) / speakerPCMSecond
				ref = append(ref, samples[1]...)
				otherEnd := float64(len(ref)) / speakerPCMSecond
				ref = append(ref, sep...)
				turnStart := float64(len(ref)) / speakerPCMSecond
				initial, err := speakerTranscribe(ctx, ref)
				if err != nil {
					if ctx.Err() == nil {
						fail("speaker_provider")
					}
					return
				}
				_, ok := calibratedUtterances(initial, selfEnd, otherStart, otherEnd, turnStart, ticket)
				initialPhase := "ready"
				if !ok {
					// A short reference clip may not have reliable speaker labels.
					// Keep listening and re-evaluate using the next utterance.
					initialPhase = "uncertain"
					log.Printf("ambient speaker calibration uncertain: annotations=%d", len(initial))
				}
				if send(map[string]string{"type": "calibration", "phase": initialPhase}) != nil {
					cancel()
					return
				}
				close(checking)
				count := 0
				window := time.Now()
				for {
					select {
					case <-ctx.Done():
						return
					case turn := <-jobs:
						if ctx.Err() != nil {
							return
						}
						if time.Since(window) >= time.Minute {
							window = time.Now()
							count = 0
						}
						count++
						if count > 60 {
							fail("speaker_busy")
							return
						}
						combined := append(append([]byte(nil), ref...), turn...)
						words, err := speakerTranscribe(ctx, combined)
						if err != nil {
							if ctx.Err() == nil {
								fail("speaker_provider")
							}
							return
						}
						utterances, calibrated := calibratedUtterances(words, selfEnd, otherStart, otherEnd, turnStart, ticket)
						if len(utterances) == 0 {
							// No usable timestamps in this turn: transcribe only the new
							// audio without diarization. Direction remains unknown.
							raw, err := speakerTranscribeRaw(ctx, turn, false)
							if err != nil {
								if ctx.Err() == nil {
									fail("speaker_provider")
								}
								return
							}
							text, err := speakerPlainText(raw)
							if err != nil {
								if ctx.Err() == nil {
									fail("speaker_provider")
								}
								return
							}
							if text != "" {
								utterances = append(utterances, speakerUtterance{"utterance", "unknown", ticket.Source, ticket.Target, text})
							}
							calibrated = false
						}
						phase := "ready"
						if !calibrated || len(utterances) == 0 {
							phase = "uncertain"
						}
						for _, event := range utterances {
							if event.Speaker == "unknown" {
								phase = "uncertain"
								break
							}
						}
						if send(map[string]string{"type": "calibration", "phase": phase}) != nil {
							cancel()
							return
						}
						for _, event := range utterances {
							if send(event) != nil {
								cancel()
								return
							}
						}
					}
				}
			}()
			continue
		}
		select {
		case jobs <- pcm:
		case <-ctx.Done():
			return
		default:
			fail("speaker_busy")
			return
		}
	}
}

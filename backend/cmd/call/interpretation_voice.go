package main

import (
	"context"
	"encoding/binary"
	"encoding/json"
	"errors"
	"io"
	"math"
	"slices"
)

// Median pitch of periodic 40 ms windows in 16 kHz PCM. This selects a
// register, not an identity. Similar voices may share the same preset.
func interpretationVoice(pcm []byte) string {
	var pitches []int
	sample := func(i int) float64 { return float64(int16(binary.LittleEndian.Uint16(pcm[2*i:]))) }
	for start := 0; start+960 < len(pcm)/2; start += 320 {
		best, hz := 0.55, 0
		for lag := 45; lag <= 222; lag++ {
			var a, b, c float64
			for i := start; i < start+640; i += 3 {
				x, y := sample(i), sample(i+lag)
				a += x * x
				b += y * y
				c += x * y
			}
			if a < 1e7 || b == 0 {
				continue
			}
			score := c/math.Sqrt(a*b) - float64(lag)*7/16000
			if score > best {
				best, hz = score, (16000+lag/2)/lag
			}
		}
		if hz != 0 {
			pitches = append(pitches, hz)
		}
	}
	if len(pitches) < 3 {
		return "Kore"
	}
	slices.Sort(pitches)
	switch hz := pitches[len(pitches)/2]; {
	case hz < 118:
		return "Charon"
	case hz < 170:
		return "Puck"
	case hz < 220:
		return "Kore"
	default:
		return "Aoede"
	}
}

func translatedSpeech(ctx context.Context, turn interpretedTurn, voice string) ([]byte, error) {

	body, err := json.Marshal(map[string]any{
		"contents":         []any{map[string]any{"parts": []any{map[string]string{"text": turn.translation}}}},
		"generationConfig": map[string]any{"responseModalities": []string{"AUDIO"}, "speechConfig": map[string]any{"voiceConfig": map[string]any{"prebuiltVoiceConfig": map[string]string{"voiceName": voice}}}},
	})
	if err != nil {
		return nil, err
	}
	res, err := interpretationRequest(ctx, "gemini-3.8-flash-lite-tts", body)
	if err != nil {
		return nil, err
	}
	defer res.Body.Close()
	var result struct {
		Candidates []struct {
			Content struct {
				Parts []struct {
					InlineData struct {
						MimeType string
						Data     []byte
					}
				}
			}
		}
	}
	if json.NewDecoder(io.LimitReader(res.Body, 2<<20)).Decode(&result) != nil || len(result.Candidates) != 1 || len(result.Candidates[0].Content.Parts) != 1 {
		return nil, errors.New("missing speech")
	}
	audio := result.Candidates[0].Content.Parts[0].InlineData
	if audio.MimeType != "audio/wav" {
		return nil, errors.New("unexpected speech type")
	}
	return speechPCM(audio.Data)
}

// Accept the provider's canonical mono PCM16/24 kHz WAV only.
func speechPCM(b []byte) ([]byte, error) {
	u16, u32 := binary.LittleEndian.Uint16, binary.LittleEndian.Uint32
	if len(b) < 46 || string(b[:4]) != "RIFF" || string(b[8:16]) != "WAVEfmt " || u32(b[16:]) != 16 ||
		u16(b[20:]) != 1 || u16(b[22:]) != 1 || u32(b[24:]) != 24000 || u16(b[32:]) != 2 || u16(b[34:]) != 16 || string(b[36:40]) != "data" {
		return nil, errors.New("invalid speech WAV")
	}
	// Metadata may follow the data chunk. Never play those bytes as PCM.
	n := int(u32(b[40:]))
	if n <= 0 || n%2 != 0 || n > len(b)-44 {
		return nil, errors.New("invalid speech length")
	}
	pcm := b[44 : 44+n]
	for i := 0; i < len(pcm); i += 2 {
		if x := int16(binary.LittleEndian.Uint16(pcm[i:])); x > 256 || x < -256 {
			return pcm, nil
		}
	}
	return nil, errors.New("silent speech")
}

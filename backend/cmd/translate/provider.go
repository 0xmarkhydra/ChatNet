package main

import (
	"bytes"
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"log"
	"net/http"
	"strings"
)

type responsePayload struct {
	OutputText string `json:"output_text"`
	Output     []struct {
		Type    string `json:"type"`
		Content []struct {
			Type string `json:"type"`
			Text string `json:"text"`
		} `json:"content"`
	} `json:"output"`
	Error *struct {
		Message string `json:"message"`
	} `json:"error,omitempty"`
}

type chatCompletionPayload struct {
	Choices []struct {
		Message struct {
			Content string `json:"content"`
		} `json:"message"`
	} `json:"choices"`
	Error *struct {
		Message string `json:"message"`
	} `json:"error,omitempty"`
}

type aiCallError struct {
	Status int
	Err    error
}

func (e *aiCallError) Error() string {
	if e == nil || e.Err == nil {
		return "AI request failed"
	}
	return e.Err.Error()
}

func (s *server) callAI(r *http.Request, text, target string) (string, string, error) {
	return s.callAIWithInstructions(r, translationInstructions(languageName(target)), text, 700)
}

func (s *server) callAIWithInstructions(r *http.Request, instructions, text string, maxTokens int) (string, string, error) {
	if maxTokens < 1 {
		maxTokens = 700
	}
	switch s.apiStyle {
	case "responses":
		value, err := s.callResponsesWithLimit(r.Context(), instructions, text, maxTokens)
		return value, "responses", err
	case "chat_completions":
		value, err := s.callChatCompletionsWithLimit(r.Context(), instructions, text, maxTokens)
		return value, "chat_completions", err
	default:
		value, err := s.callResponsesWithLimit(r.Context(), instructions, text, maxTokens)
		if err == nil {
			return value, "responses", nil
		}

		var callErr *aiCallError
		if errors.As(err, &callErr) && shouldFallbackToChatCompletions(callErr.Status) {
			log.Printf("provider %s does not appear to support /responses (status=%d), falling back to /chat/completions", s.provider, callErr.Status)
			value, fallbackErr := s.callChatCompletionsWithLimit(r.Context(), instructions, text, maxTokens)
			return value, "chat_completions", fallbackErr
		}
		return "", "responses", err
	}
}

func (s *server) callResponses(ctx context.Context, instructions, text string) (string, error) {
	return s.callResponsesWithLimit(ctx, instructions, text, 700)
}

func (s *server) callResponsesWithLimit(ctx context.Context, instructions, text string, maxTokens int) (string, error) {
	payload := map[string]any{
		"model":             s.model,
		"instructions":      instructions,
		"input":             text,
		"max_output_tokens": maxTokens,
	}
	raw, status, err := s.postJSON(ctx, "/responses", payload)
	if err != nil {
		return "", &aiCallError{Status: status, Err: err}
	}

	var parsed responsePayload
	if err := json.Unmarshal(raw, &parsed); err != nil {
		return "", &aiCallError{Status: status, Err: err}
	}
	if parsed.Error != nil && parsed.Error.Message != "" {
		return "", &aiCallError{Status: status, Err: errors.New(parsed.Error.Message)}
	}
	if value := strings.TrimSpace(parsed.OutputText); value != "" {
		return value, nil
	}
	for _, item := range parsed.Output {
		if item.Type != "message" {
			continue
		}
		for _, content := range item.Content {
			if content.Type == "output_text" {
				if value := strings.TrimSpace(content.Text); value != "" {
					return value, nil
				}
			}
		}
	}
	return "", &aiCallError{Status: status, Err: errors.New("AI provider returned no translated text")}
}

func (s *server) callChatCompletions(ctx context.Context, instructions, text string) (string, error) {
	return s.callChatCompletionsWithLimit(ctx, instructions, text, 700)
}

func (s *server) callChatCompletionsWithLimit(ctx context.Context, instructions, text string, maxTokens int) (string, error) {
	payload := map[string]any{
		"model": s.model,
		"messages": []map[string]string{
			{"role": "system", "content": instructions},
			{"role": "user", "content": text},
		},
		"temperature": 0.1,
		"max_tokens":  maxTokens,
	}
	raw, status, err := s.postJSON(ctx, "/chat/completions", payload)
	if err != nil {
		return "", &aiCallError{Status: status, Err: err}
	}

	var parsed chatCompletionPayload
	if err := json.Unmarshal(raw, &parsed); err != nil {
		return "", &aiCallError{Status: status, Err: err}
	}
	if parsed.Error != nil && parsed.Error.Message != "" {
		return "", &aiCallError{Status: status, Err: errors.New(parsed.Error.Message)}
	}
	if len(parsed.Choices) == 0 {
		return "", &aiCallError{Status: status, Err: errors.New("AI provider returned no choices")}
	}
	value := strings.TrimSpace(parsed.Choices[0].Message.Content)
	if value == "" {
		return "", &aiCallError{Status: status, Err: errors.New("AI provider returned empty translation")}
	}
	return value, nil
}

func (s *server) postJSON(ctx context.Context, endpoint string, payload any) ([]byte, int, error) {
	data, err := json.Marshal(payload)
	if err != nil {
		return nil, 0, err
	}
	req, err := http.NewRequestWithContext(ctx, http.MethodPost, s.baseURL+endpoint, bytes.NewReader(data))
	if err != nil {
		return nil, 0, err
	}
	req.Header.Set("Content-Type", "application/json")
	if s.apiKey != "" {
		authValue := strings.TrimSpace(strings.TrimSpace(s.authScheme) + " " + s.apiKey)
		if strings.TrimSpace(s.authScheme) == "" {
			authValue = s.apiKey
		}
		req.Header.Set(s.authHeader, authValue)
	}

	resp, err := s.client.Do(req)
	if err != nil {
		return nil, 0, err
	}
	defer resp.Body.Close()

	raw, err := io.ReadAll(io.LimitReader(resp.Body, 2<<20))
	if err != nil {
		return nil, resp.StatusCode, err
	}
	if resp.StatusCode < 200 || resp.StatusCode >= 300 {
		return raw, resp.StatusCode, providerHTTPError(resp.StatusCode, raw)
	}
	return raw, resp.StatusCode, nil
}

func providerHTTPError(status int, raw []byte) error {
	var generic struct {
		Error any `json:"error"`
	}
	if json.Unmarshal(raw, &generic) == nil && generic.Error != nil {
		switch value := generic.Error.(type) {
		case string:
			if strings.TrimSpace(value) != "" {
				return errors.New(value)
			}
		case map[string]any:
			if message, ok := value["message"].(string); ok && strings.TrimSpace(message) != "" {
				return errors.New(message)
			}
		}
	}
	body := strings.TrimSpace(string(raw))
	if len(body) > 500 {
		body = body[:500]
	}
	if body == "" {
		return fmt.Errorf("AI provider returned HTTP %d", status)
	}
	return fmt.Errorf("AI provider returned HTTP %d: %s", status, body)
}

func shouldFallbackToChatCompletions(status int) bool {
	switch status {
	case http.StatusBadRequest, http.StatusNotFound, http.StatusMethodNotAllowed,
		http.StatusUnprocessableEntity, http.StatusInternalServerError,
		http.StatusBadGateway, http.StatusServiceUnavailable, http.StatusGatewayTimeout:
		// In auto mode, providers can reject or temporarily fail /responses while
		// their /chat/completions endpoint remains available.
		return true
	default:
		return false
	}
}

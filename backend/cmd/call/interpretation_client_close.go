package main

import (
	"errors"
	"fmt"

	"github.com/gorilla/websocket"
)

// Only allow known client diagnostic labels, never arbitrary close text.
func interpretationClientCloseCode(err error) string {
	var closeErr *websocket.CloseError
	if errors.As(err, &closeErr) {
		switch closeErr.Text {
		case "user_stop", "client_error", "network_disconnected", "provider_disconnected", "provider_unavailable", "microphone_ended", "microphone_permission":
			return fmt.Sprintf("close_%d_%s", closeErr.Code, closeErr.Text)
		default:
			return fmt.Sprintf("close_%d", closeErr.Code)
		}
	}
	return safeCallErrorCode(err)
}

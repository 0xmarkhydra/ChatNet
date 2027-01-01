package httpx

import (
	"crypto/rand"
	"encoding/hex"
	"encoding/json"
	"io"
	"net/http"
)

// RequestID assigns a bounded, log-safe ID and forwards it to the next handler.
func RequestID(next http.Handler) http.Handler {
	return http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		id := r.Header.Get("X-Request-ID")
		valid := len(id) == 32
		if valid {
			_, err := hex.DecodeString(id)
			valid = err == nil
		}
		if !valid {
			var value [16]byte
			if _, err := rand.Read(value[:]); err != nil {
				Error(w, http.StatusInternalServerError, "service unavailable")
				return
			}
			id = hex.EncodeToString(value[:])
		}
		r.Header.Set("X-Request-ID", id)
		w.Header().Set("X-Request-ID", id)
		next.ServeHTTP(w, r)
	})
}

func JSON(w http.ResponseWriter, status int, value any) {
	w.Header().Set("Content-Type", "application/json")
	w.WriteHeader(status)
	_ = json.NewEncoder(w).Encode(value)
}

func Error(w http.ResponseWriter, status int, message string) {
	JSON(w, status, map[string]string{"error": message})
}

// CodedError preserves the legacy error string for new API routes.
func CodedError(w http.ResponseWriter, r *http.Request, status int, code, message string) {
	JSON(w, status, map[string]string{"error": message, "code": code, "requestId": r.Header.Get("X-Request-ID")})
}

// DecodeStrictJSON accepts exactly one JSON value and rejects unknown fields.
// Callers own body limits and the HTTP response for invalid input.
func DecodeStrictJSON(r io.Reader, dst any) bool {
	decoder := json.NewDecoder(r)
	decoder.DisallowUnknownFields()
	return decoder.Decode(dst) == nil && decoder.Decode(new(any)) == io.EOF
}

func CORS(next http.Handler) http.Handler {
	return http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		w.Header().Set("Access-Control-Allow-Origin", "*")
		w.Header().Set("Access-Control-Allow-Headers", "Authorization, Content-Type, X-ChatNet-Relay-Token, Idempotency-Key, If-None-Match")
		w.Header().Set("Access-Control-Expose-Headers", "ETag, X-Offline-Expires-At")
		w.Header().Set("Access-Control-Allow-Methods", "GET,POST,PUT,DELETE,OPTIONS")
		if r.Method == http.MethodOptions {
			w.WriteHeader(http.StatusNoContent)
			return
		}
		next.ServeHTTP(w, r)
	})
}

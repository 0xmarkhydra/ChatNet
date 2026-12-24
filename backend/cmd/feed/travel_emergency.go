package main

import (
	_ "embed"
	"encoding/json"
	"net/http"
	"strings"

	"chatnet/internal/httpx"
)

//go:embed traveldata/emergency_contacts.json
var emergencyContactsData []byte

type emergencyContact struct {
	Kind      string `json:"kind"`
	Label     string `json:"label"`
	Phone     string `json:"phone"`
	SourceURL string `json:"sourceUrl"`
	CheckedAt string `json:"checkedAt"`
	Address   string `json:"address,omitempty"`
}
type emergencyCountry struct {
	CountryCode string             `json:"countryCode"`
	Contacts    []emergencyContact `json:"contacts"`
}
type emergencyCatalog struct {
	Version   string             `json:"version"`
	Countries []emergencyCountry `json:"countries"`
}

func (s *server) travelEmergencyContacts(w http.ResponseWriter, r *http.Request) {
	country := strings.ToUpper(r.PathValue("country"))
	var catalog emergencyCatalog
	if err := json.Unmarshal(emergencyContactsData, &catalog); err != nil || catalog.Version == "" {
		httpx.Error(w, http.StatusServiceUnavailable, "emergency contacts unavailable")
		return
	}
	for _, entry := range catalog.Countries {
		if entry.CountryCode == country && len(entry.Contacts) > 0 {
			w.Header().Set("Cache-Control", "private, max-age=86400")
			httpx.JSON(w, http.StatusOK, map[string]any{"version": catalog.Version, "countryCode": entry.CountryCode, "contacts": entry.Contacts})
			return
		}
	}
	httpx.JSON(w, http.StatusNotFound, map[string]string{"error": "emergency contacts unavailable", "countryCode": country})
}

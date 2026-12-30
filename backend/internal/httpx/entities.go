package httpx

import "net/http"

// EntityList only accepts rows already projected for this viewer.
func EntityList[T any](w http.ResponseWriter, r *http.Request, kind, list string, rows []T, id func(T) int64) {
	w.Header().Add("Vary", "Accept")
	w.Header().Set("Cache-Control", "private, no-store")
	if r.URL.Query().Get("format") != "entities-v1" && r.Header.Get("Accept") != "application/json; profile=entities-v1" {
		JSON(w, http.StatusOK, rows)
		return
	}
	ids := make([]int64, 0, len(rows))
	objects := make(map[int64]T, len(rows))
	for _, row := range rows {
		key := id(row)
		if _, exists := objects[key]; exists || key < 1 || key > 1<<53-1 {
			Error(w, http.StatusInternalServerError, "invalid entity list")
			return
		}
		ids = append(ids, key)
		objects[key] = row
	}
	JSON(w, http.StatusOK, map[string]any{
		"has":    map[string][]int64{kind + ":" + list: ids},
		"object": map[string]map[int64]T{kind: objects},
	})
}

package httpx

import "net/http"

type entityListEnvelope[T any] struct {
	Has    map[string][]int64     `json:"has"`
	Object map[string]map[int64]T `json:"object"`
}

// EntityList only accepts rows already projected for this viewer.
func EntityList[T any](w http.ResponseWriter, kind, list string, rows []T, id func(T) int64) {
	w.Header().Set("Cache-Control", "private, no-store")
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
	JSON(w, http.StatusOK, entityListEnvelope[T]{
		Has:    map[string][]int64{kind + ":" + list: ids},
		Object: map[string]map[int64]T{kind: objects},
	})
}

package database

import (
	"io/fs"
	"os"
	"path/filepath"
	"regexp"
	"sort"
	"strings"
	"testing"
)

// SOCCO-237: every referenced table has one declared or inferred owner.
// Cross-service reads require a documented reason. Cross-service writes are
// legacy debt, not an approval to add new writers. Move writes behind their
// owner; reducing the debt registry is expected as boundaries are refactored.

// ownerOverride names the owner of tables that more than one service writes.
// Every other table is owned by its only writer (or only reader).
var ownerOverride = map[string]string{
	"stickers":                  "chat",
	"messages":                  "chat",
	"message_attachments":       "chat",
	"message_pins":              "chat",
	"message_reports":           "chat",
	"safety_alert_recipients":   "chat",
	"user_follow_notifications": "chat",
	"activity_notifications":    "feed",
	"call_revocations":          "call",
	"conversations":             "chat",
	"message_translations":      "translate",
	"users":                     "auth",
}

// crossServiceReads: "table service r" -> documented read dependency.
var crossServiceReads = map[string]string{
	"event_invitees chat r":                      "event group join checks audience",
	"social_event_rsvps chat r":                  "event group join checks RSVP",
	"social_events chat r":                       "event group join checks linked event",
	"places chat r":                              "group discovery validates and displays public place labels without writing the Feed-owned catalogue",
	"friend_request_events feed r":               "the notification center lists friend requests addressed to the current user",
	"market_products auth r":                     "draft account data export (not mounted) copies the user's own rows",
	"saved_custom_places auth r":                 "draft account data export (not mounted) copies the user's own rows",
	"translation_history auth r":                 "draft account data export (not mounted) copies the user's own rows",
	"user_sticker_favorites auth r":              "account export reads only the requesting user's favorites",
	"stickers auth r":                            "account export resolves favorite IDs to public catalog slugs",
	"travel_packing_items auth r":                "draft account data export (not mounted) copies the user's own rows",
	"trusted_contacts auth r":                    "draft account data export (not mounted) copies the user's own rows",
	"event_invitees auth r":                      "draft account data export (not mounted) copies the user's own rows",
	"social_event_rsvps auth r":                  "draft account data export (not mounted) copies the user's own rows",
	"market_order_reviews auth r":                "draft account data export (not mounted) copies the user's own rows",
	"social_events auth r":                       "draft account data export (not mounted) copies the user's own rows",
	"saved_places auth r":                        "draft account data export (not mounted) copies the user's own rows",
	"place_reviews auth r":                       "draft account data export (not mounted) copies the user's own rows",
	"comments auth r":                            "draft account data export (not mounted) copies the user's own rows",
	"travel_documents auth r":                    "draft account data export (not mounted) copies the user's own rows",
	"user_follows auth r":                        "draft account data export (not mounted) copies the user's own rows",
	"translation_history_settings auth r":        "draft account data export (not mounted) copies the user's own rows",
	"user_preferences internal/onesignalx r":     "push notifications use each recipient's app language",
	"auth_sessions chat r":                       "live and trusted locations stop when the sharing session ends",
	"conversations auth r":                       "draft account deletion (not mounted) checks groups the user still owns",
	"feed_reports chat r":                        "orphan avatar cleanup keeps files still held as report evidence",
	"friend_connections auth r":                  "draft account data export (not mounted) copies the user's own rows",
	"group_channels translate r":                 "private channel messages stay out of the shared translation cache",
	"market_order_items auth r":                  "draft account data export (not mounted) copies the user's own rows",
	"market_orders auth r":                       "draft account data export (not mounted) copies the user's own rows",
	"message_attachments auth r":                 "draft account data export (not mounted) copies the user's own rows",
	"message_reports feed r":                     "the shared moderation queue lists chat message reports",
	"notification_preferences auth r":            "draft account data export (not mounted) copies the user's own rows",
	"post_attachments auth r":                    "draft account data export (not mounted) copies the user's own rows",
	"post_attachments chat r":                    "orphan media cleanup keeps files still used by posts",
	"posts auth r":                               "draft account data export (not mounted) copies the user's own rows",
	"safety_alert_recipients feed r":             "the activity inbox lists safety alerts sent to the user",
	"safety_alerts feed r":                       "the activity inbox shows the alert a recipient row points to",
	"stories auth r":                             "draft account data export (not mounted) copies the user's own rows",
	"travel_collections auth r":                  "draft account data export (not mounted) copies the user's own rows",
	"travel_expense_shares auth r":               "draft account data export (not mounted) copies the user's own rows",
	"travel_expenses auth r":                     "draft account data export (not mounted) copies the user's own rows",
	"travel_hub_answers auth r":                  "draft account data export (not mounted) copies the user's own rows",
	"travel_hub_entries auth r":                  "draft account data export (not mounted) copies the user's own rows",
	"travel_hub_members auth r":                  "draft account data export (not mounted) copies the user's own rows",
	"travel_journal_notes auth r":                "draft account data export (not mounted) copies the user's own rows",
	"travel_local_preferences auth r":            "draft account data export (not mounted) copies the user's own rows",
	"travel_memories auth r":                     "draft account data export (not mounted) copies the user's own rows",
	"travel_passport_settings auth r":            "draft account data export (not mounted) copies the user's own rows",
	"travel_trip_members chat r":                 "trip cards are shared only by trip members",
	"travel_trip_stages auth r":                  "draft account data export (not mounted) copies the user's own rows",
	"travel_trip_stages chat r":                  "trip cards show the trip's stages",
	"travel_trips auth r":                        "draft account data export (not mounted) copies the user's own rows",
	"travel_trips chat r":                        "trip cards are shared only by trip members",
	"travel_wishes auth r":                       "draft account data export (not mounted) copies the user's own rows",
	"user_blocks auth r":                         "draft account data export (not mounted) copies the user's own rows",
	"user_follow_notifications feed r":           "the activity inbox lists new followers",
	"user_follows feed r":                        "the following feed includes public posts from followed accounts",
	"user_preferences auth r":                    "draft account data export (not mounted) copies the user's own rows",
	"conversations feed r":                       "posts shared into groups and group moderation read the group",
	"message_translations chat r":                "messages are listed with the caller's saved translation",
	"users chat r":                               "profiles, search and member lists read accounts",
	"conversation_members auth r":                "E2EE key packages are released only to fellow members",
	"conversation_members call r":                "only members may start or join a conversation call",
	"conversation_members feed r":                "sharing a post into a chat checks membership",
	"conversation_members translate r":           "a message is translated only for a member of its conversation",
	"conversations translate r":                  "group messages hidden by a block are not translated, as in the chat history",
	"user_blocks translate r":                    "group messages hidden by a block are not translated, as in the chat history",
	"conversations call r":                       "calls need the conversation type",
	"e2ee_devices chat r":                        "MLS bootstrap reads the registered devices",
	"friend_connections feed r":                  "friends-only posts and stories",
	"group_activities feed r":                    "activity notifications link to the activity",
	"stories chat r":                             "story replies render inside chat",
	"user_blocks call r":                         "blocked users cannot call",
	"user_blocks feed r":                         "blocked users cannot see or react to posts",
	"users feed r":                               "post authors and mentions show names and avatars",
	"auth_sessions internal/authx r":             "the session middleware in every service checks the session row",
	"conversation_members internal/onesignalx r": "push previews are hidden for a recipient who locked that chat",
	"push_subscriptions internal/onesignalx r":   "the push helper used by chat, call and feed reads subscriptions",
	"users internal/onesignalx r":                "push preferences are read per account",
}

// legacyCrossServiceWrites: "table service w" -> reason the legacy atomic
// operation still crosses its owner boundary. This is a migration debt list,
// not an extension point. Any addition requires an explicitly approved
// architecture decision; removing an entry requires eliminating the write.
var legacyCrossServiceWrites = map[string]string{
	"message_attachments feed w":       "feed moderation removes a reported chat message and its pins, files and translations in one decision",
	"message_pins feed w":              "feed moderation removes a reported chat message and its pins, files and translations in one decision",
	"message_reports feed w":           "feed moderation removes a reported chat message and its pins, files and translations in one decision",
	"message_translations feed w":      "feed moderation removes a reported chat message and its pins, files and translations in one decision",
	"messages feed w":                  "feed moderation removes a reported chat message and its pins, files and translations in one decision",
	"safety_alert_recipients feed w":   "marking activity read or hidden includes safety alerts",
	"user_follow_notifications feed w": "marking activity read or hidden includes follow notices",
	"users feed w":                     "sellers edit their storefront introduction on their own account row",
	"activity_notifications chat w":    "group activity events notify members in the same transaction",
	"call_revocations chat w":          "removing a member or blocking a user revokes call access atomically",
	"conversations feed w":             "feed moderation makes a reported public group private",
	"message_translations chat w":      "editing or deleting a message drops its stale translations",
	"users chat w":                     "profile and privacy columns are edited in the chat service",
}

func declaredAccess(key, mode string) bool {
	if mode == "w" {
		_, ok := legacyCrossServiceWrites[key]
		return ok
	}
	_, ok := crossServiceReads[key]
	return mode == "r" && ok
}

// sharedDataPackages lists internal packages whose SQL runs inside several
// services, so their table access is checked like a service's.
var sharedDataPackages = []string{"authx", "onesignalx"}

// The guard is a conservative SQL-source heuristic, not a complete SQL parser.
// Recognize ordinary PostgreSQL identifiers and optional schema qualification.
const sqlOwnershipIdentifier = `(?:"[A-Za-z_][A-Za-z0-9_]*"|[A-Za-z_][A-Za-z0-9_]*)`
const sqlOwnershipTable = `(?:` + sqlOwnershipIdentifier + `\s*\.\s*)?(` + sqlOwnershipIdentifier + `)`

var (
	createTableRe = regexp.MustCompile(`(?i)\bCREATE\s+TABLE\s+(?:IF\s+NOT\s+EXISTS\s+)?` + sqlOwnershipTable)
	tableUseRe    = regexp.MustCompile(`(?i)\b(DELETE\s+FROM|FROM|JOIN|INTO|UPDATE|TRUNCATE(?:\s+TABLE)?)\s+(?:ONLY\s+)?` + sqlOwnershipTable)
)

func ownershipTableName(raw string) string {
	if strings.HasPrefix(raw, "\"") {
		return strings.Trim(raw, "\"")
	}
	return strings.ToLower(raw)
}

func knownTables(t *testing.T) map[string]bool {
	t.Helper()
	files, _ := filepath.Glob("migrations/*.sql")
	files = append(files, "schema.sql")
	tables := map[string]bool{}
	for _, f := range files {
		src, err := os.ReadFile(f)
		if err != nil {
			t.Fatal(err)
		}
		for _, m := range createTableRe.FindAllStringSubmatch(string(src), -1) {
			if !strings.EqualFold(m[1], "IF") {
				tables[ownershipTableName(m[1])] = true
			}
		}
	}
	return tables
}

// runtimeGoFiles scans the full service tree, including future domain modules.
// Test fixtures, generated testdata and hidden directories are not runtime code.
func runtimeGoFiles(dir string) ([]string, error) {
	var files []string
	err := filepath.WalkDir(dir, func(path string, entry fs.DirEntry, err error) error {
		if err != nil {
			return err
		}
		if entry.IsDir() {
			if path != dir && (entry.Name() == "testdata" || strings.HasPrefix(entry.Name(), ".")) {
				return filepath.SkipDir
			}
			return nil
		}
		if strings.HasSuffix(entry.Name(), ".go") && !strings.HasSuffix(entry.Name(), "_test.go") {
			files = append(files, path)
		}
		return nil
	})
	return files, err
}

// tableAccess returns table -> service -> set of modes from service sources.
func tableAccess(t *testing.T, tables map[string]bool) map[string]map[string]map[string]bool {
	t.Helper()
	out := map[string]map[string]map[string]bool{}
	dirs, _ := filepath.Glob("../../cmd/*")
	// Shared helpers that query tables on behalf of several services are
	// scanned as their own reader or writer, named internal/<package>.
	for _, pkg := range sharedDataPackages {
		dirs = append(dirs, filepath.Join("..", pkg))
	}
	for _, dir := range dirs {
		// The sample-data CLI seeds and deletes synthetic fixtures across service tables; it is not a runtime service.
		if filepath.Clean(dir) == filepath.Join("..", "..", "cmd", "sample-data") {
			continue
		}
		service := filepath.Base(dir)
		if filepath.Base(filepath.Dir(dir)) == ".." {
			service = "internal/" + service
		}
		entry, err := os.Stat(dir)
		if err != nil {
			t.Fatal(err)
		}
		if !entry.IsDir() {
			continue
		}
		files, err := runtimeGoFiles(dir)
		if err != nil {
			t.Fatal(err)
		}
		for _, f := range files {
			src, err := os.ReadFile(f)
			if err != nil {
				t.Fatal(err)
			}
			for use := range sourceTableUses(string(src), tables) {
				table, mode := use.table, use.mode
				if out[table] == nil {
					out[table] = map[string]map[string]bool{}
				}
				if out[table][service] == nil {
					out[table][service] = map[string]bool{}
				}
				out[table][service][mode] = true
			}
		}
	}
	return out
}

func owners(access map[string]map[string]map[string]bool) (map[string]string, []string) {
	owner := map[string]string{}
	var ambiguous []string
	for table, services := range access {
		if o, ok := ownerOverride[table]; ok {
			owner[table] = o
			continue
		}
		var writers, users []string
		for svc, modes := range services {
			users = append(users, svc)
			if modes["w"] {
				writers = append(writers, svc)
			}
		}
		switch {
		case len(writers) == 1:
			owner[table] = writers[0]
		case len(writers) == 0 && len(users) == 1:
			owner[table] = users[0]
		default:
			ambiguous = append(ambiguous, table)
		}
	}
	sort.Strings(ambiguous)
	return owner, ambiguous
}

func TestEveryCrossServiceTableAccessIsDeclared(t *testing.T) {
	access := tableAccess(t, knownTables(t))
	if len(access) < 20 {
		t.Fatalf("found only %d tables in service code; scanner broken?", len(access))
	}
	owner, ambiguous := owners(access)
	for _, table := range ambiguous {
		t.Errorf("table %s is written by several services; name its owner in ownerOverride", table)
	}
	seen := map[string]bool{}
	for table, services := range access {
		for svc, modes := range services {
			if svc == owner[table] {
				continue
			}
			for mode := range modes {
				key := table + " " + svc + " " + mode
				seen[key] = true
				if !declaredAccess(key, mode) {
					if mode == "w" {
						t.Errorf("new cross-service write: %s (owner %s); move it behind the owning service, do not add a read exception", key, owner[table])
					} else {
						t.Errorf("undeclared cross-service read: %s (owner %s); document the read dependency or move it behind the owner", key, owner[table])
					}
				}
			}
		}
	}
	for _, registry := range []map[string]string{crossServiceReads, legacyCrossServiceWrites} {
		for key := range registry {
			if !seen[key] {
				t.Errorf("cross-service dependency %q no longer happens; remove it", key)
			}
		}
	}
	for table, o := range ownerOverride {
		if _, ok := access[table]; !ok {
			t.Errorf("ownerOverride names %s (owner %s) but no service uses it", table, o)
		}
	}
}

func TestRuntimeGoFilesIncludesNestedDomainModules(t *testing.T) {
	dir := t.TempDir()
	paths := []string{"entry.go", "marketplace/repository.go", "travel/stages/store.go", "travel/store_test.go", "testdata/fixture.go", ".scratch/old.go", "README.md"}
	for _, name := range paths {
		path := filepath.Join(dir, filepath.FromSlash(name))
		if err := os.MkdirAll(filepath.Dir(path), 0700); err != nil {
			t.Fatal(err)
		}
		if err := os.WriteFile(path, []byte("package fixture"), 0600); err != nil {
			t.Fatal(err)
		}
	}
	files, err := runtimeGoFiles(dir)
	if err != nil {
		t.Fatal(err)
	}
	var got []string
	for _, file := range files {
		rel, err := filepath.Rel(dir, file)
		if err != nil {
			t.Fatal(err)
		}
		got = append(got, filepath.ToSlash(rel))
	}
	sort.Strings(got)
	want := "entry.go,marketplace/repository.go,travel/stages/store.go"
	if strings.Join(got, ",") != want {
		t.Fatalf("runtime sources = %v; want %s", got, want)
	}
}

func TestCrossServiceRegistriesSeparateReadAndLegacyWrite(t *testing.T) {
	for key, reason := range crossServiceReads {
		if !strings.HasSuffix(key, " r") || strings.TrimSpace(reason) == "" || declaredAccess(key, "w") {
			t.Errorf("invalid read dependency %q", key)
		}
	}
	for key, reason := range legacyCrossServiceWrites {
		if !strings.HasSuffix(key, " w") || strings.TrimSpace(reason) == "" || declaredAccess(key, "r") {
			t.Errorf("invalid legacy write %q", key)
		}
	}
	if declaredAccess("new_table other_service w", "w") {
		t.Fatal("new write must not be admitted")
	}
}

package main

import (
	"context"
	"os"
	"strings"
	"testing"
	"time"

	"chatnet/internal/database"
	"github.com/jackc/pgx/v5/pgxpool"
	"github.com/redis/go-redis/v9"
)

// This is an export allowlist, not a deletion policy. Every table with a
// direct users FK must name the exported section or an explicit exclusion.
var exportUserTables = map[string]string{
	"account_security_events":      "security_history",
	"comments":                     "comments",
	"friend_connections":           "friends",
	"market_orders":                "orders",
	"market_products":              "market_products",
	"messages":                     "messages",
	"notification_preferences":     "notifications",
	"place_reviews":                "place_reviews",
	"posts":                        "posts",
	"saved_custom_places":          "saved_custom_places",
	"saved_places":                 "saved_places",
	"user_sticker_favorites":       "sticker_favorites",
	"event_invitees":               "event_invitees",
	"social_event_rsvps":           "event_rsvps",
	"social_events":                "events",
	"stories":                      "stories",
	"translation_history":          "translation_history",
	"translation_history_settings": "translation_history_settings",
	"travel_collections":           "travel_collections",
	"travel_documents":             "trip_documents",
	"travel_hub_answers":           "travel_hub_answers",
	"travel_hub_entries":           "travel_hub_entries",
	"travel_journal_notes":         "travel_journal",
	"travel_local_preferences":     "travel_local_preferences",
	"travel_memories":              "files",
	"travel_packing_items":         "trip_packing",
	"travel_passport_settings":     "travel_passport_settings",
	"travel_trip_stages":           "trip_stages",
	"travel_trips":                 "trips",
	"travel_wishes":                "travel_wishes",
	"trusted_contacts":             "trusted_contacts",
	"user_blocks":                  "blocks",
	"user_follows":                 "follows",
	"user_preferences":             "preferences",
}
var excludedUserTables = map[string]string{
	"contact_sync_heads":             "Contact synchronization revisions are operational metadata. Personal contact data is exported separately.",
	"travel_hub_members":             "Travel hub registrations are memberships of other people's listings, not personal content records; own listings and answers are exported instead.",
	"account_data_exports":           "Export queue/download leases and deletion workflow records are internal operations, not exported recursively.",
	"account_deletion_requests":      "Export queue/download leases and deletion workflow records are internal operations, not exported recursively.",
	"activity_notifications":         "Generated notification records reference other actors' actions; own notification preferences and security history are exported instead.",
	"auth_sessions":                  "Session credentials, device cryptographic state, push tokens and account lock secrets are prohibited in exports.",
	"call_participants":              "Shared call/session or conversation records include other participants' metadata; this allowlist exports only own authored messages, not shared session records.",
	"call_sessions":                  "Shared call/session or conversation records include other participants' metadata; this allowlist exports only own authored messages, not shared session records.",
	"call_translation_settings":      "Private per-chat UI preferences or drafts are not in the approved export groups; review separately before exposing chat-specific state.",
	"chat_quick_replies":             "Private per-chat UI preferences or drafts are not in the approved export groups; review separately before exposing chat-specific state.",
	"comment_likes":                  "Engagement records reference others' content or activity; not in the approved personal content sections.",
	"conversation_categories":        "Private per-chat UI preferences or drafts are not in the approved export groups; review separately before exposing chat-specific state.",
	"conversation_category_defaults": "Private per-chat UI preferences or drafts are not in the approved export groups; review separately before exposing chat-specific state.",
	"conversation_members":           "Shared call/session or conversation records include other participants' metadata; this allowlist exports only own authored messages, not shared session records.",
	"conversations":                  "Shared call/session or conversation records include other participants' metadata; this allowlist exports only own authored messages, not shared session records.",
	"e2ee_devices":                   "Session credentials, device cryptographic state, push tokens and account lock secrets are prohibited in exports.",
	"e2ee_key_packages":              "Session credentials, device cryptographic state, push tokens and account lock secrets are prohibited in exports.",
	"e2ee_mls_events":                "Session credentials, device cryptographic state, push tokens and account lock secrets are prohibited in exports.",
	"feed_create_receipts":           "Internal idempotency receipts, audit, invite secrets or event ledger are operational records, not user-authored export content.",
	"feed_moderators":                "Moderation, abuse reports and feedback can contain allegations, other users' private evidence or staff decisions; exclude from the personal archive.",
	"feed_reports":                   "Moderation, abuse reports and feedback can contain allegations, other users' private evidence or staff decisions; exclude from the personal archive.",
	"friend_contact_metadata":        "Notes and contact metadata about other users can disclose third-party personal information; exclude from the personal archive.",
	"friend_request_events":          "Internal idempotency receipts, audit, invite secrets or event ledger are operational records, not user-authored export content.",
	"group_activities":               "Shared call/session or conversation records include other participants' metadata; this allowlist exports only own authored messages, not shared session records.",
	"group_activity_events":          "Shared call/session or conversation records include other participants' metadata; this allowlist exports only own authored messages, not shared session records.",
	"group_activity_votes":           "Shared call/session or conversation records include other participants' metadata; this allowlist exports only own authored messages, not shared session records.",
	"group_admin_audit":              "Internal idempotency receipts, audit, invite secrets or event ledger are operational records, not user-authored export content.",
	"group_channels":                 "Shared call/session or conversation records include other participants' metadata; this allowlist exports only own authored messages, not shared session records.",
	"group_invite_links":             "Internal idempotency receipts, audit, invite secrets or event ledger are operational records, not user-authored export content.",
	"group_join_requests":            "Shared call/session or conversation records include other participants' metadata; this allowlist exports only own authored messages, not shared session records.",
	"market_cart_items":              "Unpurchased cart state is temporary and outside the order history export contract.",
	"market_product_reports":         "Moderation, abuse reports and feedback can contain allegations, other users' private evidence or staff decisions; exclude from the personal archive.",
	"message_pins":                   "Private per-chat UI preferences or drafts are not in the approved export groups; review separately before exposing chat-specific state.",
	"message_reactions":              "Engagement records reference others' content or activity; not in the approved personal content sections.",
	"message_reports":                "Moderation, abuse reports and feedback can contain allegations, other users' private evidence or staff decisions; exclude from the personal archive.",
	"moderation_decisions":           "Moderation, abuse reports and feedback can contain allegations, other users' private evidence or staff decisions; exclude from the personal archive.",
	"place_feedback":                 "Moderation, abuse reports and feedback can contain allegations, other users' private evidence or staff decisions; exclude from the personal archive.",
	"post_likes":                     "Engagement records reference others' content or activity; not in the approved personal content sections.",
	"post_mentions":                  "Generated notification records reference other actors' actions; own notification preferences and security history are exported instead.",
	"post_views":                     "Engagement records reference others' content or activity; not in the approved personal content sections.",
	"profile_notes":                  "Notes and contact metadata about other users can disclose third-party personal information; exclude from the personal archive.",
	"push_subscriptions":             "Session credentials, device cryptographic state, push tokens and account lock secrets are prohibited in exports.",
	"safety_alert_recipients":        "Safety alerts and live locations may reveal another person's emergency or location; trusted contact relationships only are included.",
	"safety_alerts":                  "Safety alerts and live locations may reveal another person's emergency or location; trusted contact relationships only are included.",
	"saved_collections":              "Saved post collections reference other people's content; the approved saved-place sections are separate.",
	"saved_posts":                    "Saved post collections reference other people's content; the approved saved-place sections are separate.",
	"scheduled_messages":             "Private per-chat UI preferences or drafts are not in the approved export groups; review separately before exposing chat-specific state.",
	"social_event_notifications":     "Generated notification records reference other actors' actions; own notification preferences and security history are exported instead.",
	"story_hidden_viewers":           "Engagement records reference others' content or activity; not in the approved personal content sections.",
	"story_likes":                    "Engagement records reference others' content or activity; not in the approved personal content sections.",
	"story_views":                    "Engagement records reference others' content or activity; not in the approved personal content sections.",
	"topic_merge_audit":              "Internal idempotency receipts, audit, invite secrets or event ledger are operational records, not user-authored export content.",
	"topic_onboarding":               "Topic recommendations and onboarding preferences are outside the explicit export groups; avoid including derived recommendation profiles without review.",
	"topic_preferences":              "Topic recommendations and onboarding preferences are outside the explicit export groups; avoid including derived recommendation profiles without review.",
	"travel_import_receipts":         "Internal idempotency receipts, audit, invite secrets or event ledger are operational records, not user-authored export content.",
	"travel_next_poll_votes":         "Engagement records reference others' content or activity; not in the approved personal content sections.",
	"travel_next_polls":              "Next-trip polls collect friends' votes and are not in the approved export groups; review separately before exposing them.",
	"travel_notifications":           "Generated notification records reference other actors' actions; own notification preferences and security history are exported instead.",
	"travel_trip_join_requests":      "Shared trip membership is not a personal trip content record; exports restrict individual packing/document/expense records to their authors.",
	"travel_trip_members":            "Shared trip membership is not a personal trip content record; exports restrict individual packing/document/expense records to their authors.",
	"trusted_live_locations":         "Safety alerts and live locations may reveal another person's emergency or location; trusted contact relationships only are included.",
	"two_factor_login_tickets":       "Session credentials, device cryptographic state, push tokens and account lock secrets are prohibited in exports.",
	"user_chat_locks":                "Session credentials, device cryptographic state, push tokens and account lock secrets are prohibited in exports.",
	"user_follow_notifications":      "Generated notification records reference other actors' actions; own notification preferences and security history are exported instead.",
	"user_reports":                   "Moderation, abuse reports and feedback can contain allegations, other users' private evidence or staff decisions; exclude from the personal archive.",
	"user_two_factor":                "Session credentials, device cryptographic state, push tokens and account lock secrets are prohibited in exports.",
}

func accountExportSections(t *testing.T) map[string]string {
	t.Helper()
	sections := map[string]string{"files": exportMediaQuery}
	for _, v := range exportJSONQueries {
		if _, exists := sections[v.name]; exists || !strings.Contains(v.query, "$1") {
			t.Fatalf("invalid export section %s", v.name)
		}
		sections[v.name] = v.query
	}
	return sections
}

func TestAccountExportSectionInventory(t *testing.T) {
	sections := accountExportSections(t)
	for table, section := range exportUserTables {
		if _, excluded := excludedUserTables[table]; excluded {
			t.Errorf("user-linked table %s has both an export section and an exclusion", table)
		}
		if !strings.Contains(sections[section], table) || sections[section] == "" {
			t.Errorf("invalid export mapping %s -> %s", table, section)
		}
	}
	for table, reason := range excludedUserTables {
		if strings.TrimSpace(reason) == "" {
			t.Errorf("missing exclusion reason for %s", table)
		}
	}
}

func TestAccountExportUserTableInventory(t *testing.T) {
	dsn, addr := os.Getenv("CHATNET_TEST_DATABASE_URL"), os.Getenv("CHATNET_TEST_REDIS_ADDR")
	if dsn == "" || addr == "" {
		t.Skip("isolated PostgreSQL and Redis required")
	}
	ctx, cancel := context.WithTimeout(context.Background(), 45*time.Second)
	defer cancel()
	db, err := pgxpool.New(ctx, dsn)
	if err != nil {
		t.Fatal(err)
	}
	defer db.Close()
	if err = database.Migrate(ctx, db); err != nil {
		t.Fatal(err)
	}
	// The chat service creates its queue separately from the shared schema.
	if err = database.MigrateScheduledMessages(ctx, db); err != nil {
		t.Fatal(err)
	}
	rdb := redis.NewClient(&redis.Options{Addr: addr})
	defer rdb.Close()
	if err = rdb.Ping(ctx).Err(); err != nil {
		t.Fatal(err)
	}
	sections := accountExportSections(t)
	rows, err := db.Query(ctx, `SELECT DISTINCT conrelid::regclass::text
 FROM pg_constraint WHERE contype='f' AND confrelid='users'::regclass ORDER BY 1`)
	if err != nil {
		t.Fatal(err)
	}
	defer rows.Close()
	actual := map[string]bool{}
	for rows.Next() {
		var name string
		if err = rows.Scan(&name); err != nil {
			t.Fatal(err)
		}
		actual[name] = true
		section, exported := exportUserTables[name]
		reason, excluded := excludedUserTables[name]
		if exported == excluded {
			t.Errorf("user-linked table %s must have exactly one export section or exclusion", name)
			continue
		}
		if exported && (!strings.Contains(sections[section], name) || sections[section] == "") {
			t.Errorf("invalid export mapping %s -> %s", name, section)
		}
		if excluded && strings.TrimSpace(reason) == "" {
			t.Errorf("missing exclusion reason for %s", name)
		}
	}
	if err = rows.Err(); err != nil {
		t.Fatal(err)
	}
	for table := range exportUserTables {
		if !actual[table] {
			t.Errorf("stale export mapping %s", table)
		}
	}
	for table := range excludedUserTables {
		if !actual[table] {
			t.Errorf("stale export exclusion %s", table)
		}
	}
	t.Logf("user-linked tables reviewed: %d (%d export mappings, %d exclusions)", len(actual), len(exportUserTables), len(excludedUserTables))
}

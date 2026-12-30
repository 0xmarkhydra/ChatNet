package main

import (
	"context"
	"crypto/rand"
	"crypto/sha256"
	"fmt"
	"os"
	"strings"
	"testing"
	"time"

	"chatnet/internal/database"
	"github.com/google/uuid"
	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgxpool"
)

type upgradeSnapshot struct {
	Count  int64
	Digest [32]byte
}

// Hash sorted canonical row JSON, including duplicates, instead of printing
// test account credential hashes, precise coordinates or other row contents.
func upgradeTableSnapshot(ctx context.Context, db interface {
	QueryRow(context.Context, string, ...any) pgx.Row
}, schema, table string, withoutVisibility bool) (upgradeSnapshot, error) {
	var n int64
	var raw string
	relation := pgx.Identifier{schema, table}.Sanitize()
	value := "to_jsonb(t)"
	if withoutVisibility {
		value += " - 'visibility'"
	}
	q := fmt.Sprintf("SELECT count(*),coalesce(jsonb_agg(v ORDER BY v::text)::text,'[]') FROM (SELECT %s v FROM %s t) rows", value, relation)
	err := db.QueryRow(ctx, q).Scan(&n, &raw)
	return upgradeSnapshot{n, sha256.Sum256([]byte(raw))}, err
}

func TestStandardUpgradeSnapshotIntegration(t *testing.T) {
	dsn := os.Getenv("CHATNET_TEST_DATABASE_URL")
	if dsn == "" {
		t.Skip("isolated PostgreSQL required")
	}
	ctx, cancel := context.WithTimeout(context.Background(), 90*time.Second)
	defer cancel()
	cfg, err := pgxpool.ParseConfig(dsn)
	if err != nil {
		t.Fatal("invalid isolated database configuration")
	}
	if cfg.ConnConfig.Host != "127.0.0.1" || (cfg.ConnConfig.Database != "test_d" && cfg.ConnConfig.Database != "chatnet_it") {
		t.Fatal("upgrade snapshot requires local test_d or chatnet_it")
	}
	admin, err := pgxpool.NewWithConfig(ctx, cfg)
	if err != nil {
		t.Fatal("cannot connect to isolated database")
	}
	defer admin.Close()
	var actualDB string
	if err := admin.QueryRow(ctx, "SELECT current_database()").Scan(&actualDB); err != nil || actualDB != cfg.ConnConfig.Database {
		t.Fatal("incorrect isolated database")
	}
	schema := "qa_upgrade_" + strings.ReplaceAll(uuid.NewString(), "-", "")
	quoted := pgx.Identifier{schema}.Sanitize()
	if _, err := admin.Exec(ctx, "CREATE SCHEMA "+quoted); err != nil {
		t.Fatal("cannot create owned schema")
	}
	defer func() {
		c, stop := context.WithTimeout(context.Background(), 10*time.Second)
		defer stop()
		if _, err := admin.Exec(c, "DROP SCHEMA "+quoted+" CASCADE"); err != nil {
			t.Error("cannot drop owned synthetic schema")
		}
	}()
	local := cfg.Copy()
	local.ConnConfig.RuntimeParams["search_path"] = schema
	local.ConnConfig.RuntimeParams["timezone"] = "UTC"
	pool := func() *pgxpool.Pool {
		t.Helper()
		p, err := pgxpool.NewWithConfig(ctx, local.Copy())
		if err != nil {
			t.Fatal("cannot open owned schema")
		}
		var actual string
		if err := p.QueryRow(ctx, "SELECT current_schema()").Scan(&actual); err != nil || actual != schema {
			p.Close()
			t.Fatal("fixture not scoped to owned schema")
		}
		return p
	}
	db := pool()
	defer func() { db.Close() }()
	if err := database.Migrate(ctx, db); err != nil {
		t.Fatal("fixture bootstrap migration failed")
	}
	if err := database.MigrateScheduledMessages(ctx, db); err != nil {
		t.Fatal("fixture chat queue migration failed")
	}
	exec := func(q string, args ...any) {
		t.Helper()
		if _, err := db.Exec(ctx, q, args...); err != nil {
			t.Fatalf("fixture statement failed: %s (%T)", strings.Fields(q)[0], err)
		}
	}
	tx, err := db.Begin(ctx)
	if err != nil {
		t.Fatal("cannot start fixture transaction")
	}
	f, err := seed(ctx, tx, rand.Text())
	if err != nil {
		tx.Rollback(ctx)
		t.Fatalf("sample seed failed (%T)", err)
	}
	if err := tx.Commit(ctx); err != nil {
		t.Fatal("sample seed commit failed")
	}
	u := f.Users
	var msgID int64
	if err := db.QueryRow(ctx, "SELECT min(id) FROM messages WHERE conversation_id=$1", f.Group).Scan(&msgID); err != nil {
		t.Fatal("fixture messages missing")
	}
	// Populate the default channel cursors as the current app would, so the
	// historical backfill does not synthesize missing rows in the source data.
	exec(`INSERT INTO group_channel_reads(conversation_id,user_id,channel_id,last_read_message_id)
	SELECT $1,cm.user_id,r.id,cm.last_read_message_id FROM conversation_members cm
	CROSS JOIN (VALUES (0::bigint),($2::bigint)) r(id) WHERE cm.conversation_id=$1 ON CONFLICT DO NOTHING`, f.Group, f.Channel)
	exec("UPDATE group_channel_reads SET last_read_message_id=$3 WHERE conversation_id=$1 AND user_id=$2 AND channel_id=$4", f.Group, u[1], msgID, f.Channel)
	exec("UPDATE conversation_members SET cleared_through_message_id=$3,history_hidden=TRUE WHERE conversation_id=$1 AND user_id=$2", f.Group, u[2], msgID)
	exec("INSERT INTO message_attachments(message_id,storage_ref,original_name,content_type,size_bytes,kind) VALUES($1,'s3://fixture/upgrade-document','旅.pdf','application/pdf',42,'file')", msgID)
	exec("INSERT INTO message_reactions(message_id,user_id,emoji) VALUES($1,$2,'👍'),($1,$3,'❤️')", msgID, u[1], u[2])
	exec("INSERT INTO message_pins(message_id,pinned_by) VALUES($1,$2)", msgID, u[0])
	exec("UPDATE conversation_members SET nickname='Bạn đường',chat_wallpaper='rose',manual_unread=TRUE,pinned_at=NOW() WHERE conversation_id=$1 AND user_id=$2", f.Group, u[1])
	exec("INSERT INTO group_notification_preferences(conversation_id,user_id,message_notifications,mention_notifications,muted_until) VALUES($1,$2,FALSE,TRUE,NOW()+interval '1 day')", f.Group, u[1])
	exec("INSERT INTO group_channel_notification_preferences(conversation_id,user_id,channel_id,muted) VALUES($1,$2,$3,TRUE),($1,$2,0,FALSE)", f.Group, u[1], f.Channel)
	exec("INSERT INTO conversation_archives(conversation_id,user_id) VALUES($1,$2)", f.Group, u[3])
	exec("INSERT INTO conversation_category_assignments(user_id,conversation_id,category_id) SELECT $1,$2,id FROM conversation_categories WHERE user_id=$1 AND name='Bạn bè'", u[0], f.Group)
	var governedGroup, governedChannel, expiredInvite, revokedInvite int64
	if err := db.QueryRow(ctx, "INSERT INTO conversations(type,name,created_by,group_topic) VALUES('group','Nhóm chuyến đi',$1,'Hành trình') RETURNING id", u[0]).Scan(&governedGroup); err != nil {
		t.Fatal("cannot create synthetic governed group")
	}
	exec("INSERT INTO conversation_members(conversation_id,user_id,role) VALUES($1,$2,'owner'),($1,$3,'member')", governedGroup, u[0], u[1])
	if err := db.QueryRow(ctx, "INSERT INTO group_channels(conversation_id,name,created_by,private) VALUES($1,'Lịch trình',$2,TRUE) RETURNING id", governedGroup, u[0]).Scan(&governedChannel); err != nil {
		t.Fatal("cannot create synthetic channel")
	}
	exec("INSERT INTO group_channel_members(channel_id,conversation_id,user_id) VALUES($1,$2,$3)", governedChannel, governedGroup, u[1])
	exec(`INSERT INTO group_channel_reads(conversation_id,user_id,channel_id,last_read_message_id)
        SELECT $1,cm.user_id,r.id,cm.last_read_message_id FROM conversation_members cm
        CROSS JOIN (VALUES (0::bigint),($2::bigint)) r(id) WHERE cm.conversation_id=$1 ON CONFLICT DO NOTHING`, governedGroup, governedChannel)
	exec("INSERT INTO group_settings(conversation_id,require_approval,admin_can_invite,admin_can_approve,admin_can_edit_info) VALUES($1,TRUE,FALSE,FALSE,TRUE)", governedGroup)
	// Expired and revoked invitation metadata, without any usable invitation.
	if err := db.QueryRow(ctx, "INSERT INTO group_invite_links(conversation_id,token_hash,created_by,expires_at,max_uses,use_count) VALUES($1,$2,$3,NOW()-interval '1 day',5,2) RETURNING id", governedGroup, uuid.NewString(), u[0]).Scan(&expiredInvite); err != nil {
		t.Fatal("cannot create synthetic expired invitation")
	}
	if err := db.QueryRow(ctx, "INSERT INTO group_invite_links(conversation_id,token_hash,created_by,expires_at,revoked_at) VALUES($1,$2,$3,NOW()+interval '1 day',NOW()) RETURNING id", governedGroup, uuid.NewString(), u[0]).Scan(&revokedInvite); err != nil {
		t.Fatal("cannot create synthetic revoked invitation")
	}
	exec("INSERT INTO group_join_requests(conversation_id,user_id,invite_id,status,reviewed_by,reviewed_at) VALUES($1,$2,$3,'approved',$4,NOW()),($1,$5,$3,'rejected',$4,NOW()),($1,$6,$7,'pending',NULL,NULL)", governedGroup, u[1], expiredInvite, u[0], u[3], u[2], revokedInvite)
	exec("INSERT INTO group_admin_audit(conversation_id,actor_id,action,target_user_id,details) SELECT conversation_id,reviewed_by,'join.'||status,user_id,jsonb_build_object('requestId',id) FROM group_join_requests WHERE conversation_id=$1 AND status IN ('approved','rejected')", governedGroup)
	exec("INSERT INTO chat_quick_replies(user_id,shortcut,body) VALUES($1,'arrive','Đã đến nơi 🌏'),($2,'later','また後で')", u[0], u[1])
	exec("INSERT INTO scheduled_messages(user_id,conversation_id,channel_id,client_id,request_fingerprint,body,send_at,state,silent,expires_in_seconds) VALUES($1,$2,$3,'upgrade-scheduled-pending','fixture-pending','Tin hẹn giờ 旅行',NOW()+interval '1 day','pending',TRUE,3600)", u[1], f.Group, f.Channel)
	exec("INSERT INTO scheduled_messages(user_id,conversation_id,channel_id,client_id,request_fingerprint,send_at,state,message_id) VALUES($1,$2,$3,'upgrade-scheduled-sent','fixture-sent',NOW()-interval '1 hour','sent',$4)", u[0], f.Group, f.Channel, msgID)
	exec("INSERT INTO scheduled_messages(user_id,conversation_id,channel_id,client_id,request_fingerprint,send_at,state) VALUES($1,$2,$3,'upgrade-scheduled-cancelled','fixture-cancelled',NOW()+interval '2 days','cancelled')", u[2], f.Group, f.Channel)
	exec("INSERT INTO posts(user_id,content,visibility,repost_of,repost_kind) VALUES($1,'Vé du lịch ✈','public',$2,'quote')", u[1], f.Post)
	exec("INSERT INTO post_attachments(post_id,storage_ref,original_name,content_type,size_bytes,kind) VALUES($1,'s3://fixture/upgrade-video','旅行.mp4','video/mp4',64,'video')", f.Post)
	var videoStory int64
	if err := db.QueryRow(ctx, "INSERT INTO stories(user_id,storage_ref,original_name,content_type,size_bytes,kind) VALUES($1,'s3://fixture/upgrade-story','旅行.mp4','video/mp4',64,'video') RETURNING id", u[1]).Scan(&videoStory); err != nil {
		t.Fatal("cannot create synthetic video story")
	}
	exec("INSERT INTO story_views(story_id,user_id) VALUES($1,$2),($1,$3)", videoStory, u[0], u[2])
	exec("INSERT INTO story_likes(story_id,user_id,emoji) VALUES($1,$2,'❤️'),($1,$3,'👍')", videoStory, u[0], u[2])
	exec("INSERT INTO feed_create_receipts(user_id,operation,idempotency_key,request_hash,resource_id) VALUES($1,'post','upgrade-post',decode(repeat('ab',32),'hex'),$2)", u[0], f.Post)
	var commentID int64
	if err := db.QueryRow(ctx, "INSERT INTO comments(post_id,user_id,content) VALUES($1,$2,'Đẹp quá! 日本語 🌏') RETURNING id", f.Post, u[2]).Scan(&commentID); err != nil {
		t.Fatal("cannot create synthetic comment")
	}
	exec(`INSERT INTO comments(post_id,user_id,parent_id,content,attachments) VALUES($1,$2,$3,'Cảm ơn 🌏','[{"storageRef":"s3://fixture/upgrade-comment-photo","name":"旅行.png","contentType":"image/png","sizeBytes":12,"kind":"image"}]'::jsonb)`, f.Post, u[0], commentID)
	exec("INSERT INTO comment_likes(comment_id,user_id) VALUES($1,$2),($1,$3)", commentID, u[0], u[1])
	exec("INSERT INTO post_likes(post_id,user_id,emoji) VALUES($1,$2,'👍'),($1,$3,'❤️')", f.Post, u[1], u[2])
	exec("UPDATE posts SET likes_count=2,topic_keys=ARRAY['du lịch','ẩm thực'],topic_names=ARRAY['Du lịch','Ẩm thực'] WHERE id=$1", f.Post)
	exec("INSERT INTO post_thread_parts(post_id,position,content) VALUES($1,2,'Hành trình ngày hai'),($1,3,'旅行の最終日')", f.Post)
	exec("INSERT INTO topic_preferences(user_id,topic_key,preference) VALUES($1,'du lịch','follow'),($1,'ẩm thực','mute')", u[2])
	exec("INSERT INTO market_cart_items(buyer_id,product_id,quantity) VALUES($1,$2,1),($3,$2,2)", u[2], f.Product, u[3])
	var receivedOrder, cancelledOrder int64
	if err := db.QueryRow(ctx, "INSERT INTO market_orders(buyer_id,seller_id,idempotency_key,amount_total,price_unit,status,inventory_reserved,tracking_code) VALUES($1,$2,'upgrade-received',120000,'VND','received',TRUE,'SYNTHETIC-TRACK') RETURNING id", u[2], u[0]).Scan(&receivedOrder); err != nil {
		t.Fatal("cannot create synthetic received order")
	}
	if err := db.QueryRow(ctx, "INSERT INTO market_orders(buyer_id,seller_id,idempotency_key,amount_total,price_unit,status,inventory_reserved) VALUES($1,$2,'upgrade-cancelled',240000,'VND','cancelled',FALSE) RETURNING id", u[3], u[0]).Scan(&cancelledOrder); err != nil {
		t.Fatal("cannot create synthetic cancelled order")
	}
	exec("INSERT INTO market_order_items(order_id,product_id,title,unit_price,quantity) VALUES($1,$2,'Synthetic kit',120000,1),($3,$2,'Synthetic kit',120000,2)", receivedOrder, f.Product, cancelledOrder)
	exec(`INSERT INTO market_order_history(order_id,status,actor_role,tracking_code,created_at) VALUES
        ($1,'pending_confirmation','buyer','',NOW()-interval '4 days'),
        ($1,'confirmed','seller','',NOW()-interval '3 days'),
        ($1,'shipping','seller','SYNTHETIC-TRACK',NOW()-interval '2 days'),
        ($1,'received','buyer','SYNTHETIC-TRACK',NOW()-interval '1 day'),
        ($2,'pending_confirmation','buyer','',NOW()-interval '2 days'),
        ($2,'cancelled','buyer','',NOW()-interval '1 day')`, receivedOrder, cancelledOrder)
	exec(`INSERT INTO market_order_notifications(order_id,recipient_role,actor_role,status,read_at,dismissed_at) VALUES
        ($1,'seller','buyer','pending_confirmation',NOW(),NOW()),
        ($1,'buyer','seller','confirmed',NOW(),NULL),
        ($1,'buyer','seller','shipping',NOW(),NULL),
        ($1,'seller','buyer','received',NULL,NULL),
        ($2,'seller','buyer','pending_confirmation',NOW(),NULL),
        ($2,'seller','buyer','cancelled',NULL,NULL)`, receivedOrder, cancelledOrder)
	exec("INSERT INTO market_order_reviews(order_id,rating,comment) VALUES($1,5,'Đúng mô tả 🌏')", receivedOrder)
	exec("UPDATE users SET market_introduction='Đồ dùng cho hành trình' WHERE id=$1", u[0])
	exec("INSERT INTO saved_posts(user_id,post_id) VALUES($1,$2)", u[2], f.Post)
	var collection int64
	if err := db.QueryRow(ctx, "INSERT INTO saved_collections(user_id,name) VALUES($1,'旅の思い出 🌏') RETURNING id", u[2]).Scan(&collection); err != nil {
		t.Fatal("cannot create synthetic saved collection")
	}
	exec("INSERT INTO saved_collection_items(collection_id,user_id,post_id) VALUES($1,$2,$3)", collection, u[2], f.Post)
	exec("INSERT INTO travel_packing_items(trip_owner_id,trip_id,user_id,id,name,packed,position) VALUES($1,$2,$1,$3,'Máy ảnh',TRUE,0),($1,$2,$4,$5,'旅行バッグ',FALSE,0),($1,$2,$1,$6,'Vé tàu',FALSE,1)", u[0], tripID, uuid.NewString(), u[1], uuid.NewString(), uuid.NewString())
	exec("INSERT INTO travel_expense_settlements(user_id,trip_id,id,sender_id,recipient_id,currency,amount_minor,status,confirmed_at) VALUES($1,$2,$3,$4,$1,'VND',100000,'confirmed',NOW())", u[0], tripID, uuid.NewString(), u[1])
	exec("INSERT INTO notification_preferences(user_id,post_activity,travel_activity,order_activity,quiet_enabled,quiet_start,quiet_end,time_zone) VALUES($1,FALSE,TRUE,FALSE,TRUE,'22:30','07:15','Asia/Kathmandu')", u[0])
	exec("INSERT INTO call_translation_settings(user_id,spoken_language,target_language,ducking_db,bilingual_subtitles,audio_output) VALUES($1,'vi','zh-Hant',7,FALSE,'earpiece')", u[1])
	sessionID := uuid.NewString()
	// Random fixture hash, never an actual refresh credential.
	exec("INSERT INTO auth_sessions(session_id,user_id,token_hash,expires_at,user_agent) VALUES($1,$2,$3,NOW()+INTERVAL '1 hour','synthetic-device')", sessionID, u[0], uuid.NewString())
	exec("INSERT INTO account_security_events(user_id,kind,browser,device_type,network_hint,new_device) VALUES($1,'login','Fixture','Fixture','192.0.2.0/24',TRUE)", u[0])
	exec("INSERT INTO saved_places(user_id,place_id) SELECT $1,id FROM places ORDER BY id LIMIT 1", u[0])
	var placeID string
	if err := db.QueryRow(ctx, "SELECT place_id FROM saved_places WHERE user_id=$1", u[0]).Scan(&placeID); err != nil {
		t.Fatal("missing synthetic saved place")
	}
	travelCollection := uuid.NewString()
	exec("INSERT INTO travel_collections(user_id,id,title,shared) VALUES($1,$2,'Hành trình mùa đông',FALSE)", u[0], travelCollection)
	exec("INSERT INTO travel_collection_items(user_id,collection_id,id,place_id) VALUES($1,$2,$3,$4)", u[0], travelCollection, uuid.NewString(), placeID)
	exec("INSERT INTO travel_collection_items(user_id,collection_id,id,post_id) VALUES($1,$2,$3,$4)", u[0], travelCollection, uuid.NewString(), f.Post)
	exec("INSERT INTO travel_trip_places(user_id,trip_id,place_id) VALUES($1,$2,$3)", u[0], tripID, placeID)
	exec("INSERT INTO place_reviews(place_id,user_id,rating,comment,original_language) VALUES($1,$2,4,'Điểm dừng chân tuyệt vời','vi')", placeID, u[2])
	exec(`INSERT INTO travel_memories(user_id,id,place,media) VALUES
        ($1,$2,'Hà Nội','{"storageRef":"s3://fixture/upgrade-album-photo","name":"Hồ Tây.png","contentType":"image/png","sizeBytes":32,"kind":"image"}'::jsonb),
        ($3,$4,'東京','{"storageRef":"s3://fixture/upgrade-album-video","name":"旅行.mp4","contentType":"video/mp4","sizeBytes":64,"kind":"video"}'::jsonb)`, u[0], uuid.NewString(), u[1], uuid.NewString())
	var questionID, eventID, companionID int64
	if err := db.QueryRow(ctx, "INSERT INTO travel_hub_entries(owner_id,client_id,kind,title,body,place_id,topic_key,published) VALUES($1,$2,'question','Hỏi đường','Đến ga nào?', $3,'du lịch',TRUE) RETURNING id", u[0], uuid.NewString(), placeID).Scan(&questionID); err != nil {
		t.Fatal("cannot create synthetic travel question")
	}
	if err := db.QueryRow(ctx, "INSERT INTO travel_hub_entries(owner_id,client_id,kind,title,body,place_id,topic_key,start_date,end_date,capacity,published) VALUES($1,$2,'event','Đi bộ cuối tuần','Gặp nhau ở ga', $3,'du lịch',CURRENT_DATE+1,CURRENT_DATE+2,3,TRUE) RETURNING id", u[0], uuid.NewString(), placeID).Scan(&eventID); err != nil {
		t.Fatal("cannot create synthetic travel activity")
	}
	if err := db.QueryRow(ctx, "INSERT INTO travel_hub_entries(owner_id,client_id,kind,title,body,place_id,topic_key,start_date,end_date,capacity,published) VALUES($1,$2,'companion','旅の仲間','旅行の計画',$3,'du lịch',CURRENT_DATE+2,CURRENT_DATE+4,2,TRUE) RETURNING id", u[1], uuid.NewString(), placeID).Scan(&companionID); err != nil {
		t.Fatal("cannot create synthetic companion listing")
	}
	exec("INSERT INTO travel_hub_answers(entry_id,user_id,client_id,body,helpful) VALUES($1,$2,$3,'Ga trung tâm',TRUE),($1,$4,$5,'地下鉄で',FALSE)", questionID, u[1], uuid.NewString(), u[2], uuid.NewString())
	exec("INSERT INTO travel_hub_members(entry_id,user_id,accepted) VALUES($1,$2,TRUE),($3,$4,FALSE)", eventID, u[1], companionID, u[2])
	exec("INSERT INTO travel_local_preferences(user_id,enabled) VALUES($1,TRUE),($2,FALSE)", u[0], u[1])
	exec("INSERT INTO travel_notifications(trip_owner_id,trip_id,user_id,actor_id,kind,stage_day,read_at,dismissed_at) VALUES($1,$2,$3,$1,'travel_invite',NULL,NULL,NULL),($1,$2,$1,$3,'travel_accepted',NULL,NOW(),NULL),($1,$2,$4,$1,'travel_stage_changed',CURRENT_DATE+1,NOW(),NOW())", u[0], tripID, u[1], u[2])
	exec("INSERT INTO saved_custom_places(user_id,place_key,name,note) VALUES($1,'upgrade-place','旅の場所','private synthetic note')", u[0])
	exec("INSERT INTO travel_journal_notes(user_id,id,day,note,title,trip_owner_id,trip_id,shared) VALUES($1,$2,CURRENT_DATE,'synthetic private journal','旅',$1,$3,FALSE)", u[0], uuid.NewString(), tripID)
	exec("INSERT INTO travel_documents(user_id,trip_id,id,creator_id,kind,name,booking_code,shared) VALUES($1,$2,$3,$1,'ticket','Synthetic ticket','TEST-ONLY',FALSE)", u[0], tripID, uuid.NewString())
	openOptionA, openOptionB := uuid.NewString(), uuid.NewString()
	closedOptionA, closedOptionB := uuid.NewString(), uuid.NewString()
	exec("INSERT INTO travel_next_polls(user_id,ends_at,decided_option) VALUES($1,NOW()+interval '2 days',NULL),($2,NOW()-interval '1 day',$3)", u[0], u[1], closedOptionA)
	exec("INSERT INTO travel_next_poll_options(user_id,id,position,place) VALUES($1,$2,0,'Đà Nẵng'),($1,$3,1,'Hà Nội'),($4,$5,0,'東京'),($4,$6,1,'京都')", u[0], openOptionA, openOptionB, u[1], closedOptionA, closedOptionB)
	exec("INSERT INTO travel_next_poll_votes(user_id,voter_id,option_id) VALUES($1,$2,$3),($1,$4,$5),($2,$1,$6)", u[0], u[1], openOptionA, u[2], openOptionB, closedOptionA)
	exec("INSERT INTO travel_trip_join_requests(user_id,trip_id,requester_id,status,answered_at) VALUES($1,$2,$3,'accepted',NOW()),($1,$2,$4,'later',NOW())", u[0], tripID, u[1], u[3])
	exec("INSERT INTO travel_trip_budgets(user_id,trip_id,currency,amount_minor,version) VALUES($1,$2,'VND',2500000,3),($1,$2,'JPY',20000,1)", u[0], tripID)
	exec("INSERT INTO travel_import_receipts(user_id,id,payload_hash) VALUES($1,$2,decode(repeat('ef',32),'hex'))", u[0], uuid.NewString())
	exec("INSERT INTO travel_wishes(user_id,code) VALUES($1,'VN'),($1,'JP')", u[0])
	exec("INSERT INTO travel_passport_settings(user_id,visibility) VALUES($1,'private'),($2,'counts'),($3,'details')", u[0], u[1], u[2])
	callID := "call_" + strings.ReplaceAll(uuid.NewString(), "-", "")
	exec("INSERT INTO call_sessions(id,conversation_id,created_by,media_type,status,livekit_room,ended_at) VALUES($1,$2,$3,'video','cancelled',$4,NOW())", callID, f.Group, u[0], "cn_"+strings.ReplaceAll(uuid.NewString(), "-", ""))
	exec("INSERT INTO call_participants(call_id,user_id,role,joined_at,left_at,declined_at) VALUES($1,$2,'host',NOW(),NOW(),NULL),($1,$3,'participant',NULL,NOW(),NOW())", callID, u[0], u[1])
	exec("INSERT INTO call_callback_reminders(call_id,user_id,due_at) VALUES($1,$2,NOW()+INTERVAL '15 minutes')", callID, u[1])
	exec("INSERT INTO trusted_contacts(owner_id,contact_id,friend_low,friend_high,status,requested_safety,requested_location,receive_safety,receive_location,accepted_at) VALUES($1,$2,LEAST($1::bigint,$2::bigint),GREATEST($1::bigint,$2::bigint),'accepted',TRUE,TRUE,TRUE,TRUE,NOW())", u[0], u[1])
	var alertID int64
	if err := db.QueryRow(ctx, "INSERT INTO safety_alerts(sender_id,client_id,fingerprint,kind) VALUES($1,'synthetic-safe',repeat('c',64),'safe') RETURNING id", u[0]).Scan(&alertID); err != nil {
		t.Fatal("cannot create synthetic alert")
	}
	exec("INSERT INTO safety_alert_recipients(alert_id,user_id,trusted_version,location_granted) SELECT $1,contact_id,version,FALSE FROM trusted_contacts WHERE owner_id=$2", alertID, u[0])
	exec("INSERT INTO social_event_rsvps(event_id,user_id,status) VALUES($1,$2,'going')", f.Event, u[1])
	exec("INSERT INTO user_preferences(user_id,translation_target,auto_translate,app_locale) VALUES($1,'ja',TRUE,'vi'),($2,'en',FALSE,'ja')", u[0], u[1])
	exec("INSERT INTO conversation_translation_preferences(conversation_id,user_id,mode,target_language) VALUES($1,$2,'on','zh-Hant'),($1,$3,'off',NULL)", f.Group, u[0], u[1])
	var translatedMessage, tripCard int64
	if err := db.QueryRow(ctx, "INSERT INTO messages(conversation_id,user_id,channel_id,text,client_id) VALUES($1,$2,$3,'Đã đến ga','upgrade-translate-message') RETURNING id", f.Group, u[0], f.Channel).Scan(&translatedMessage); err != nil {
		t.Fatal("cannot create synthetic translated message")
	}
	if err := db.QueryRow(ctx, "INSERT INTO messages(conversation_id,user_id,text,kind,client_id,request_fingerprint) VALUES($1,$2,'Trip card','trip_card','upgrade-trip-card',$3) RETURNING id", f.Group, u[0], fmt.Sprintf("%x", sha256.Sum256([]byte(fmt.Sprintf("trip-card:%d:%d:%s", f.Group, u[0], tripID))))).Scan(&tripCard); err != nil {
		t.Fatal("cannot create synthetic trip card")
	}
	exec("INSERT INTO message_translations(message_id,target_language,translated_text) VALUES($1,'en','Arrived at the station'),($1,'ja','駅に着きました')", translatedMessage)
	exec("INSERT INTO message_structured_data(message_id,payload) VALUES($1,jsonb_build_object('ownerId',$2::bigint,'tripId',$3::text))", tripCard, u[0], tripID)
	exec("INSERT INTO user_follows(follower_id,followed_id) VALUES($1,$2),($3,$2)", u[1], u[0], u[2])
	exec("INSERT INTO user_follow_notifications(user_id,actor_id,read_at,dismissed_at) VALUES($1,$2,NULL,NULL),($1,$3,NOW(),NOW())", u[0], u[1], u[2])
	exec("INSERT INTO post_views(post_id,viewer_id,view_day,source) VALUES($1,$2,CURRENT_DATE,'friends_following'),($1,$3,CURRENT_DATE,'travel_community'),($1,$2,CURRENT_DATE-1,'search_share')", f.Post, u[1], u[2])
	exec("INSERT INTO topic_onboarding(user_id) VALUES($1),($2)", u[0], u[1])
	exec("INSERT INTO travel_trip_recaps(user_id,trip_id,post_id) VALUES($1,$2,$3)", u[0], tripID, f.Post)

	exec("INSERT INTO profile_notes(user_id,content,visibility) VALUES($1,'Đi du lịch 🌏','friends'),($2,'旅のメモ','private')", u[0], u[1])
	exec("INSERT INTO friend_contact_metadata(owner_id,contact_id,nickname,note,favorite) VALUES($1,$2,'Bạn đường','Cùng đi tàu',TRUE),($2,$1,'旅仲間','集合時間',FALSE)", u[0], u[1])
	exec("INSERT INTO friend_connections(user_low,user_high,requested_by,status) VALUES(LEAST($1::bigint,$2::bigint),GREATEST($1::bigint,$2::bigint),$1,'pending')", u[1], u[3])
	exec("INSERT INTO friend_request_events(sender_id,recipient_id) VALUES($1,$2)", u[1], u[3])
	exec("INSERT INTO story_hidden_viewers(owner_id,viewer_id) VALUES($1,$2)", u[1], u[3])
	exec("INSERT INTO social_event_notifications(event_id,user_id,kind,reminder_version,read_at) VALUES($1,$2,'event_reminder',1,NULL),($1,$2,'event_changed',NULL,NOW())", f.Event, u[1])
	exec("INSERT INTO activity_notifications(user_id,actor_id,kind,post_id,comment_id,event_id,read_at,dismissed_at) VALUES($1,$2,'reaction',$3,NULL,$3,NULL,NULL),($1,$4,'comment',$3,$5,$5,NOW(),NOW())", u[0], u[1], f.Post, u[2], commentID)
	exec("INSERT INTO post_mentions(post_id,user_id,read_at,dismissed_at) VALUES($1,$2,NULL,NULL),($1,$3,NOW(),NOW())", f.Post, u[1], u[2])

	// Synthetic report and review records, with no real user or provider data.
	exec("INSERT INTO feed_moderators(user_id) VALUES($1)", u[3])
	exec("INSERT INTO feed_reports(reporter_id,target_type,target_id,reason,status,reviewed_by,reviewed_at) VALUES($1,'post',$2,'Synthetic report','removed',$3,NOW()),($1,'comment',$4,'Synthetic review pending','pending',NULL,NULL)", u[1], f.Post, u[3], commentID)
	exec("INSERT INTO moderation_decisions(target_type,target_id,author_id,moderator_id,reason,appeal_reason,appeal_at,appeal_state,appeal_reviewer,appeal_reviewed_at,restored_at,read_at) VALUES('post',$1,$2,$3,'Synthetic decision','Synthetic appeal',NOW(),'restored',$3,NOW(),NOW(),NOW())", f.Post, u[0], u[3])
	exec("INSERT INTO message_reports(reporter_id,reported_user_id,conversation_id,target_id,reason,snapshot) SELECT $1,user_id,conversation_id,id,'Synthetic message report',text FROM messages WHERE id=$2", u[2], msgID)
	exec(`INSERT INTO market_product_reports(reporter_id,reported_seller_id,target_id,reason,product_snapshot)
        SELECT $1,seller_id,id,'Synthetic product report',jsonb_build_object('title',title,'description',description,'priceAmount',price_amount,'priceUnit',price_unit,'images',images)
        FROM market_products WHERE id=$2`, u[2], f.Product)
	exec("INSERT INTO user_reports(reporter_id,reported_id,reason,details) VALUES($1,$2,'other','Synthetic account report')", u[2], u[1])
	exec("INSERT INTO place_feedback(user_id,place_id,note,revision,reviewed_by,reviewed_at,decision) VALUES($1,$2,'Tên địa điểm cần đối chiếu',2,$3,NOW(),'verified'),($4,$2,'Thông tin địa điểm cần cập nhật',1,NULL,NULL,NULL)", u[1], placeID, u[3], u[2])
	exec("INSERT INTO topics(key,name,category_key) VALUES('fixture-travel-alias','Synthetic travel alias','travel')")
	exec("INSERT INTO topic_aliases(alias_key,topic_key) VALUES('fixture-travel-alias','du lịch')")
	exec("INSERT INTO topic_merge_audit(actor_id,source_key,target_key,posts_changed,preferences_changed) VALUES($1,'fixture-travel-alias','du lịch',0,0)", u[3])

	// Preserve queue state and translation history without contacting any storage/provider.
	exec("INSERT INTO translation_history_settings(user_id,enabled) VALUES($1,TRUE),($2,FALSE)", u[0], u[1])
	exec("INSERT INTO translation_history(user_id,id,source_text,target_language,translated_text,favorite) VALUES($1,$2,'Đã đến ga','ja','駅に着きました',TRUE),($1,$3,'Hẹn gặp lại','en','See you again',FALSE)", u[0], uuid.NewString(), uuid.NewString())
	exec("INSERT INTO messages(conversation_id,user_id,channel_id,text,client_id,expires_at,expiry_purged_at,expiry_notified_at) VALUES($1,$2,$3,'','upgrade-expired-message',NOW()-interval '1 day',NOW()-interval '20 hours',NOW()-interval '19 hours')", f.Group, u[0], f.Channel)
	exec("INSERT INTO expired_message_media(storage_ref,owner_id,state) VALUES('s3://fixture/upgrade-expired-pending',$1,'pending'),('s3://fixture/upgrade-expired-deleted',$1,'deleted'),('s3://fixture/upgrade-document',$1,'shared'),('s3://fixture/upgrade-expired-unowned',$1,'unowned')", u[0])
	documentID := uuid.NewString()
	exec("INSERT INTO travel_documents(user_id,trip_id,id,creator_id,kind,name,storage_ref,file_name,content_type,size_bytes) VALUES($1,$2,$3,$1,'ticket','Synthetic PDF','s3://fixture/upgrade-ticket-old','old.pdf','application/pdf',42)", u[0], tripID, documentID)
	exec("UPDATE travel_documents SET storage_ref='s3://fixture/upgrade-ticket-current',file_name='new.pdf',size_bytes=44 WHERE user_id=$1 AND trip_id=$2 AND id=$3", u[0], tripID, documentID)
	exec("INSERT INTO travel_document_file_cleanup(storage_ref,creator_id,next_attempt_at) VALUES('s3://fixture/upgrade-ticket-retry',$1,NOW()+interval '10 minutes')", u[0])

	// Verify the source already matches all current schema backfills before
	// simulating the old event layout. This is not a claimed production backup.
	tableNames := func() []string {
		t.Helper()
		rows, err := db.Query(ctx, `SELECT c.relname FROM pg_class c JOIN pg_namespace n ON n.oid=c.relnamespace WHERE n.nspname=$1 AND c.relkind IN ('r','p') ORDER BY c.relname`, schema)
		if err != nil {
			t.Fatal("cannot enumerate owned tables")
		}
		defer rows.Close()
		var names []string
		for rows.Next() {
			var name string
			if rows.Scan(&name) != nil {
				t.Fatal("cannot scan owned table")
			}
			names = append(names, name)
		}
		if rows.Err() != nil {
			t.Fatal("cannot enumerate owned tables")
		}
		return names
	}
	snapshot := func(omitEventVisibility bool) map[string]upgradeSnapshot {
		t.Helper()
		result := map[string]upgradeSnapshot{}
		for _, name := range tableNames() {
			value, err := upgradeTableSnapshot(ctx, db, schema, name, omitEventVisibility && name == "social_events")
			if err != nil {
				t.Fatalf("cannot snapshot %s", name)
			}
			result[name] = value
		}
		return result
	}
	compare := func(label string, before, after map[string]upgradeSnapshot) {
		t.Helper()
		if len(before) != len(after) {
			t.Fatalf("%s table count %d want %d", label, len(after), len(before))
		}
		for name, want := range before {
			got, ok := after[name]
			if !ok || got != want {
				t.Errorf("%s table %s: rows %d expected %d; data digest equal=%t", label, name, got.Count, want.Count, got.Digest == want.Digest)
			}
		}
		if t.Failed() {
			t.FailNow()
		}
	}
	// Model the pre-103/106/107 layout only in this owned synthetic schema.
	// Before removing additive columns/tables, prove that no user data would
	// be discarded. Static catalog seeds may be recreated; compare their
	// logical content and IDs without the newly created timestamps.
	legacy := snapshot(false)
	if legacy["user_sticker_favorites"].Count != 0 || legacy["sticker_packs"].Count != 6 || legacy["stickers"].Count != 78 {
		t.Fatal("unexpected initial sticker catalog")
	}
	var customized int64
	if err := db.QueryRow(ctx, "SELECT count(*) FROM travel_passport_settings WHERE appearance_json IS NOT NULL OR photos_json<>'[]'::jsonb").Scan(&customized); err != nil || customized != 0 {
		t.Fatal("refusing to model old passport schema with user customization")
	}
	seedDigest := func(table string) [32]byte {
		t.Helper()
		var raw string
		if err := db.QueryRow(ctx, "SELECT coalesce(jsonb_agg(v ORDER BY v::text)::text,'[]') FROM (SELECT to_jsonb(t)-'created_at'-'updated_at' v FROM "+pgx.Identifier{schema, table}.Sanitize()+" t) rows").Scan(&raw); err != nil {
			t.Fatal("cannot snapshot catalog seed", table)
		}
		return sha256.Sum256([]byte(raw))
	}
	packs, stickers := seedDigest("sticker_packs"), seedDigest("stickers")
	exec("DROP TABLE " + pgx.Identifier{schema, "user_sticker_favorites"}.Sanitize() + ", " + pgx.Identifier{schema, "stickers"}.Sanitize() + ", " + pgx.Identifier{schema, "sticker_packs"}.Sanitize())
	exec("ALTER TABLE " + pgx.Identifier{schema, "travel_passport_settings"}.Sanitize() + " DROP COLUMN appearance_json, DROP COLUMN photos_json")
	if err := database.Migrate(ctx, db); err != nil {
		t.Fatal("fixture upgrade through 103–107 failed")
	}
	if packs != seedDigest("sticker_packs") || stickers != seedDigest("stickers") {
		t.Fatal("catalog content or identities changed on first upgrade")
	}
	afterAdditive := snapshot(false)
	for _, name := range []string{"sticker_packs", "stickers", "user_sticker_favorites"} {
		if afterAdditive[name].Count != legacy[name].Count {
			t.Fatal("incorrect additive table row count", name)
		}
		delete(legacy, name)
		delete(afterAdditive, name)
	}
	compare("pre-103/106/107 preserved data and passport defaults", legacy, afterAdditive)

	// Two accounts customize independent passports, one legacy account keeps
	// NULL appearance and an empty photo list. Store only synthetic metadata;
	// no storage provider is needed to verify migration preservation.
	const appearanceA = `{"designId":"01","material":"fabric","foil":"gold","tagline":"Hà Nội • 東京 • 서울","stickers":[
	{"id":"id-tr","url":"/stickers/sovi/clean/sovi-hi.webp","target":"identity","x":84,"y":22,"scale":0.85,"rotate":8},
	{"id":"id-br","url":"/stickers/cats/clean/cat-01-curious.webp","target":"identity","x":84,"y":74,"scale":0.85,"rotate":-7},
	{"id":"prov-br","url":"/stickers/sovi/clean/daily-hungry.webp","target":"provinces","x":76,"y":76,"scale":0.9,"rotate":8},
	{"id":"ctry-br","url":"/stickers/sovi/clean/sovi-ok.webp","target":"countries","x":76,"y":76,"scale":0.9,"rotate":-9}]}`
	const appearanceB = `{"designId":null,"material":"plastic","foil":"rose","tagline":"","stickers":[]}`
	photosA := fmt.Sprintf(`[
	{"slot":1,"caption":"Hồ Tây","image":{"storageRef":"s3://fixture/chatnet/feed/%d/passport-1.jpg","name":"Hồ Tây.jpg","sizeBytes":32,"contentType":"image/jpeg","kind":"image"}},
	{"slot":2,"caption":"東京","image":{"storageRef":"s3://fixture/chatnet/feed/%d/passport-2.png","name":"旅.png","sizeBytes":64,"contentType":"image/png","kind":"image"}},
	{"slot":3,"caption":"서울","image":{"storageRef":"s3://fixture/chatnet/feed/%d/passport-3.jpg","name":"서울.jpg","sizeBytes":128,"contentType":"image/jpeg","kind":"image"}},
	{"slot":4,"caption":"","image":{"storageRef":"s3://fixture/chatnet/feed/%d/passport-4.jpg","name":"memory.jpg","sizeBytes":256,"contentType":"image/jpeg","kind":"image"}}]`, u[0], u[0], u[0], u[0])
	photosB := fmt.Sprintf(`[{"slot":4,"caption":"Đà Lạt","image":{"storageRef":"s3://fixture/chatnet/feed/%d/passport-4.png","name":"Đà Lạt.png","sizeBytes":96,"contentType":"image/png","kind":"image"}}]`, u[1])
	exec("UPDATE travel_passport_settings SET appearance_json=$2::jsonb,photos_json=$3::jsonb WHERE user_id=$1", u[0], appearanceA, photosA)
	exec("UPDATE travel_passport_settings SET appearance_json=$2::jsonb,photos_json=$3::jsonb WHERE user_id=$1", u[1], appearanceB, photosB)
	exec(`INSERT INTO user_sticker_favorites(user_id,sticker_id) SELECT v.user_id,s.id FROM
	(VALUES ($1::bigint,'sovi-hi'),($1,'daily-hungry'),($2,'sovi-hi'),($2,'cat-01-curious')) v(user_id,slug)
	JOIN stickers s USING(slug)`, u[0], u[1])
	var correct int64
	if err := db.QueryRow(ctx, `SELECT count(*) FROM travel_passport_settings WHERE
	(user_id=$1 AND visibility='private' AND appearance_json=$4::jsonb AND photos_json=$5::jsonb)
	OR (user_id=$2 AND visibility='counts' AND appearance_json=$6::jsonb AND photos_json=$7::jsonb)
	OR (user_id=$3 AND visibility='details' AND appearance_json IS NULL AND photos_json='[]'::jsonb)`,
		u[0], u[1], u[2], appearanceA, photosA, appearanceB, photosB).Scan(&correct); err != nil || correct != 3 {
		t.Fatal("passport fixture lost customized or legacy values")
	}
	if err := db.QueryRow(ctx, `SELECT count(*) FROM user_sticker_favorites f JOIN stickers s ON s.id=f.sticker_id WHERE
	(f.user_id=$1 AND s.slug IN ('sovi-hi','daily-hungry')) OR (f.user_id=$2 AND s.slug IN ('sovi-hi','cat-01-curious'))`, u[0], u[1]).Scan(&correct); err != nil || correct != 4 {
		t.Fatal("favorite fixture missing expected user/sticker pairs")
	}
	// Ensure the fixture covers the named domains and all nonempty tables.
	baseline := snapshot(false)
	for _, name := range []string{"users", "auth_sessions", "messages", "message_attachments", "group_channel_reads", "posts", "post_attachments", "stories", "story_views", "story_likes", "saved_posts", "saved_collections", "saved_collection_items", "notification_preferences", "call_translation_settings", "travel_packing_items", "travel_expense_settlements", "feed_create_receipts", "saved_places", "saved_custom_places", "travel_trips", "travel_documents", "travel_expenses", "travel_expense_shares", "market_products", "market_orders", "market_order_history", "social_events", "social_event_rsvps", "call_sessions", "call_participants", "call_callback_reminders", "trusted_contacts", "safety_alerts", "safety_alert_recipients"} {
		if baseline[name].Count == 0 {
			t.Fatalf("required domain table %s is empty", name)
		}
	}
	for name, count := range map[string]int64{
		"story_views": 2, "story_likes": 2,
		"saved_collections": 1, "saved_collection_items": 1,
		"travel_packing_items": 3, "travel_expense_settlements": 1,
		"notification_preferences": 1, "call_translation_settings": 1,
		"message_reactions": 2, "message_pins": 1,
		"group_notification_preferences": 1, "group_channel_notification_preferences": 2,
		"conversation_archives": 1, "conversation_category_assignments": 1,
		"chat_quick_replies": 2, "scheduled_messages": 3,
		"comment_likes": 2, "post_likes": 2, "post_thread_parts": 2,
		"post_topics": 2, "topic_preferences": 2, "market_cart_items": 2,
		"travel_collections": 1, "travel_collection_items": 2,
		"travel_trip_places": 1, "place_reviews": 1,
		"travel_memories": 2, "travel_hub_entries": 3, "travel_hub_answers": 2,
		"travel_hub_members": 2, "travel_local_preferences": 2, "travel_notifications": 3,
		"travel_next_polls": 2, "travel_next_poll_options": 4, "travel_next_poll_votes": 3,
		"travel_trip_join_requests": 2, "travel_trip_budgets": 2,
		"travel_import_receipts": 1, "travel_wishes": 2,
		"sticker_packs": 6, "stickers": 78, "user_sticker_favorites": 4, "travel_passport_settings": 3,
		"market_orders": 3, "market_order_items": 3, "market_order_history": 7,
		"market_order_notifications": 7, "market_order_reviews": 1,
		"profile_notes": 2, "friend_contact_metadata": 2, "friend_connections": 4,
		"friend_request_events": 1, "story_hidden_viewers": 1,
		"social_event_notifications": 2, "activity_notifications": 2, "post_mentions": 2,
		"user_preferences": 2, "conversation_translation_preferences": 2,
		"message_translations": 2, "message_structured_data": 1,
		"user_follows": 2, "user_follow_notifications": 2, "post_views": 3,
		"topic_onboarding": 2, "travel_trip_recaps": 1,
		"group_channel_members": 1, "group_settings": 1, "group_invite_links": 2,
		"group_join_requests": 3, "group_admin_audit": 2,
		"feed_moderators": 1, "feed_reports": 2, "moderation_decisions": 1,
		"message_reports": 1, "market_product_reports": 1, "user_reports": 1,
		"place_feedback": 2, "topic_aliases": 1, "topic_merge_audit": 1,
		"translation_history_settings": 2, "translation_history": 2,
		"expired_message_media": 4, "travel_document_file_cleanup": 2, "travel_documents": 2,
	} {
		if baseline[name].Count != count {
			t.Fatalf("extended fixture table %s: %d rows, want %d", name, baseline[name].Count, count)
		}
	}
	// Detect same-row-count damage across independent data types and domains,
	// not just a changed post. Each mutation is rolled back before the next.
	for _, tc := range []struct {
		table, query string
		args         []any
	}{
		{"posts", "UPDATE posts SET content='mutated synthetic value' WHERE id=$1", []any{f.Post}},
		{"message_attachments", "UPDATE message_attachments SET size_bytes=size_bytes+1 WHERE message_id=$1 AND storage_ref='s3://fixture/upgrade-document'", []any{msgID}},
		{"scheduled_messages", "UPDATE scheduled_messages SET send_at=send_at+interval '1 second' WHERE user_id=$1 AND client_id='upgrade-scheduled-pending'", []any{u[1]}},
		{"stories", "UPDATE stories SET size_bytes=size_bytes+1 WHERE id=$1", []any{videoStory}},
		{"saved_collections", "UPDATE saved_collections SET name='旅の思い出' WHERE id=$1", []any{collection}},
		{"market_orders", "UPDATE market_orders SET amount_total=amount_total+1 WHERE id=$1", []any{receivedOrder}},
		{"travel_trip_budgets", "UPDATE travel_trip_budgets SET amount_minor=amount_minor+1 WHERE user_id=$1 AND trip_id=$2 AND currency='JPY'", []any{u[0], tripID}},
		{"translation_history", "UPDATE translation_history SET translated_text='駅に到着' WHERE user_id=$1 AND target_language='ja'", []any{u[0]}},
		{"group_channel_reads", "UPDATE group_channel_reads SET last_read_message_id=0 WHERE conversation_id=$1 AND user_id=$2 AND channel_id=$3", []any{f.Group, u[1], f.Channel}},
		{"sticker_packs", "UPDATE sticker_packs SET sort_order=sort_order+1 WHERE slug='sovi'", nil},
		{"stickers", "UPDATE stickers SET sort_order=sort_order+1 WHERE slug='sovi-hi'", nil},
		{"user_sticker_favorites", "UPDATE user_sticker_favorites SET created_at=created_at+interval '1 second' WHERE user_id=$1 AND sticker_id=(SELECT id FROM stickers WHERE slug='sovi-hi')", []any{u[0]}},
		{"travel_passport_settings", "UPDATE travel_passport_settings SET appearance_json=jsonb_set(appearance_json,'{tagline}',to_jsonb('changed note'::text)) WHERE user_id=$1", []any{u[0]}},
		{"travel_passport_settings", "UPDATE travel_passport_settings SET photos_json=jsonb_set(photos_json,'{0,caption}',to_jsonb('changed caption'::text)) WHERE user_id=$1", []any{u[0]}},
	} {
		t.Run("digest_detects_"+tc.table, func(t *testing.T) {
			mut, err := db.Begin(ctx)
			if err != nil {
				t.Fatal("cannot start digest negative control")
			}
			defer mut.Rollback(ctx)
			tag, err := mut.Exec(ctx, tc.query, tc.args...)
			if err != nil || tag.RowsAffected() != 1 {
				t.Fatalf("negative control must change exactly one synthetic row: %s", tc.table)
			}
			changed, err := upgradeTableSnapshot(ctx, mut, schema, tc.table, false)
			if err := mut.Rollback(ctx); err != nil {
				t.Fatal("cannot roll back digest negative control")
			}
			if err != nil || changed.Count != baseline[tc.table].Count || changed.Digest == baseline[tc.table].Digest {
				t.Fatal("digest failed equal-count corruption control", tc.table)
			}
			restored, err := upgradeTableSnapshot(ctx, db, schema, tc.table, false)
			if err != nil || restored != baseline[tc.table] {
				t.Fatal("negative control rollback changed source", tc.table)
			}
		})
	}
	if t.Failed() {
		t.FailNow()
	}
	compare("negative-control rollback", baseline, snapshot(false))
	t.Run("digest_multiset_and_null_semantics", func(t *testing.T) {
		tx, err := db.Begin(ctx)
		if err != nil {
			t.Fatal(err)
		}
		defer tx.Rollback(ctx)
		const table = "qa_digest_control"
		run := func(query string) {
			t.Helper()
			if _, err := tx.Exec(ctx, query); err != nil {
				t.Fatal("temporary digest fixture statement failed", err)
			}
		}
		run("CREATE TEMP TABLE " + table + " (label text, value numeric(20,4), payload jsonb) ON COMMIT DROP")
		digest := func() upgradeSnapshot {
			t.Helper()
			got, err := upgradeTableSnapshot(ctx, tx, "pg_temp", table, false)
			if err != nil {
				t.Fatal("temporary digest snapshot", err)
			}
			return got
		}
		empty := digest()
		const duplicate = "('旅',9007199254740992.0001,'{\"a\":1,\"b\":2}'::jsonb)"
		const nullRow = "(NULL,0.0000,NULL)"
		const blank = "('',0.0000,'null'::jsonb)"
		run("INSERT INTO " + table + " VALUES " + duplicate + "," + nullRow + "," + blank + "," + duplicate)
		first := digest()
		if empty.Count != 0 || first.Count != 4 || first.Digest == empty.Digest {
			t.Fatal("empty or duplicate row count was not represented")
		}
		run("TRUNCATE pg_temp." + table)
		run("INSERT INTO " + table + " VALUES " + blank + "," + duplicate + "," + duplicate + "," + nullRow)
		if got := digest(); got != first {
			t.Fatal("digest depends on physical insertion order")
		}
		run("UPDATE " + table + " SET value=value+0.0001 WHERE label='旅'")
		if got := digest(); got.Count != first.Count || got.Digest == first.Digest {
			t.Fatal("digest lost exact decimal precision")
		}
		run("TRUNCATE pg_temp." + table)
		run("INSERT INTO " + table + " VALUES " + duplicate + "," + duplicate + "," + blank + "," + blank)
		if got := digest(); got.Count != first.Count || got.Digest == first.Digest {
			t.Fatal("digest collapsed NULL and empty text or duplicate multiplicity")
		}
		run("TRUNCATE pg_temp." + table)
		run("INSERT INTO " + table + " VALUES " + duplicate + "," + nullRow + "," + blank + ",('旅',9007199254740992.0001,'{\"b\":2,\"a\":1}'::jsonb)")
		if got := digest(); got != first {
			t.Fatal("equivalent JSON object order changed canonical digest")
		}
		if err := tx.Rollback(ctx); err != nil {
			t.Fatal(err)
		}
	})
	if t.Failed() {
		t.FailNow()
	}
	compare("digest oracle fixture rollback", baseline, snapshot(false))
	// Explicitly model the pre-102 event table in the fixture only, with no
	// event invitees and every existing event public. No data is discarded.
	var nonPublic int
	if err := db.QueryRow(ctx, "SELECT count(*) FROM social_events WHERE visibility<>'public'").Scan(&nonPublic); err != nil || nonPublic != 0 || baseline["event_invitees"].Count != 0 {
		t.Fatal("refusing to simulate nonempty private-event state")
	}
	exec("DROP TABLE " + pgx.Identifier{schema, "event_invitees"}.Sanitize())
	exec("ALTER TABLE " + pgx.Identifier{schema, "social_events"}.Sanitize() + " DROP COLUMN visibility")
	pre102 := snapshot(false)
	type sequenceState struct {
		Value  int64
		Called bool
	}
	sequenceValues := func() map[string]sequenceState {
		t.Helper()
		rows, err := db.Query(ctx, `SELECT c.relname FROM pg_class c JOIN pg_namespace n ON n.oid=c.relnamespace WHERE n.nspname=$1 AND c.relkind='S' ORDER BY c.relname`, schema)
		if err != nil {
			t.Fatal("cannot enumerate owned sequences")
		}
		var names []string
		for rows.Next() {
			var n string
			if rows.Scan(&n) != nil {
				rows.Close()
				t.Fatal("cannot scan owned sequence")
			}
			names = append(names, n)
		}
		if rows.Err() != nil {
			rows.Close()
			t.Fatal("owned sequence scan failed")
		}
		rows.Close()
		out := map[string]sequenceState{}
		for _, n := range names {
			var v sequenceState
			if err := db.QueryRow(ctx, "SELECT last_value,is_called FROM "+pgx.Identifier{schema, n}.Sanitize()).Scan(&v.Value, &v.Called); err != nil {
				t.Fatal("cannot read owned sequence")
			}
			out[n] = v
		}
		return out
	}
	sequences := sequenceValues()
	if err := database.Migrate(ctx, db); err != nil {
		t.Fatal("actual upgrade migration failed")
	}
	if err := database.MigrateScheduledMessages(ctx, db); err != nil {
		t.Fatal("actual chat queue migration failed")
	}
	after102 := snapshot(true)
	if after102["event_invitees"].Count != 0 {
		t.Fatal("migration created unexpected event invitees")
	}
	delete(after102, "event_invitees")
	compare("pre-102 preserved columns", pre102, after102)
	if err := db.QueryRow(ctx, "SELECT count(*) FROM social_events WHERE visibility<>'public'").Scan(&nonPublic); err != nil || nonPublic != 0 {
		t.Fatal("existing events did not retain public default")
	}
	compare("full source restored", baseline, snapshot(false))
	// Exercise writes that became possible after migration 102, and require
	// the new private event and invitation to survive startup migrations too.
	var privateEvent int64
	if err := db.QueryRow(ctx, "INSERT INTO social_events(creator_id,title,starts_at,visibility) VALUES($1,'synthetic private event',NOW()+INTERVAL '3 days','private') RETURNING id", u[0]).Scan(&privateEvent); err != nil {
		t.Fatal("new private event creation failed")
	}
	exec("INSERT INTO event_invitees(event_id,user_id) VALUES($1,$2)", privateEvent, u[1])
	afterPrivate := snapshot(false)
	if afterPrivate["social_events"].Count != baseline["social_events"].Count+1 || afterPrivate["event_invitees"].Count != 1 {
		t.Fatal("new private event write incorrect")
	}
	for name, value := range baseline {
		if name != "social_events" && name != "event_invitees" && afterPrivate[name] != value {
			t.Fatalf("private event write changed unrelated table %s", name)
		}
	}
	var oldEventRows int64
	var oldEventRaw string
	if err := db.QueryRow(ctx, "SELECT count(*),coalesce(jsonb_agg(v ORDER BY v::text)::text,'[]') FROM (SELECT to_jsonb(t) v FROM "+pgx.Identifier{schema, "social_events"}.Sanitize()+" t WHERE id<>$1) prior", privateEvent).Scan(&oldEventRows, &oldEventRaw); err != nil || (upgradeSnapshot{oldEventRows, sha256.Sum256([]byte(oldEventRaw))}) != baseline["social_events"] {
		t.Fatal("private event write changed previous events")
	}
	baseline = afterPrivate
	// New connections and two actual concurrent migration attempts exercise
	// the common multi-service startup path.
	db.Close()
	db = pool()
	second := pool()
	defer second.Close()
	start := make(chan struct{})
	results := make(chan error, 2)
	for _, p := range []*pgxpool.Pool{db, second} {
		go func(p *pgxpool.Pool) {
			<-start
			if err := database.Migrate(ctx, p); err != nil {
				results <- err
				return
			}
			results <- database.MigrateScheduledMessages(ctx, p)
		}(p)
	}
	close(start)
	for range 2 {
		if err := <-results; err != nil {
			t.Errorf("concurrent migration failed (%T)", err)
		}
	}
	if t.Failed() {
		t.FailNow()
	}
	compare("concurrent replay", baseline, snapshot(false))
	current := sequenceValues()
	if len(current) != len(sequences) {
		t.Fatal("sequence inventory changed")
	}
	for name, old := range sequences {
		now, ok := current[name]
		if !ok || now.Value < old.Value || (now.Value == old.Value && old.Called && !now.Called) {
			t.Fatalf("sequence high-water mark regressed: %s", name)
		}
	}
	// The restored DB accepts a new post and its sequence does not collide.
	var highest, newID int64
	if err := db.QueryRow(ctx, "SELECT max(id) FROM posts").Scan(&highest); err != nil {
		t.Fatal("cannot read old post ID")
	}
	if err := db.QueryRow(ctx, "INSERT INTO posts(user_id,content,visibility) VALUES($1,'new fixture after upgrade','private') RETURNING id", u[0]).Scan(&newID); err != nil || newID <= highest {
		t.Fatal("post-upgrade sequence did not advance")
	}
	afterWrite := snapshot(false)
	if afterWrite["posts"].Count != baseline["posts"].Count+1 {
		t.Fatal("post-upgrade append count incorrect")
	}
	expected := map[string]upgradeSnapshot{}
	for name, value := range baseline {
		if name != "posts" {
			expected[name] = value
		}
	}
	delete(afterWrite, "posts")
	compare("unrelated tables after append", expected, afterWrite)
	var priorCount int64
	var priorRaw string
	if err := db.QueryRow(ctx, "SELECT count(*),coalesce(jsonb_agg(v ORDER BY v::text)::text,'[]') FROM (SELECT to_jsonb(t) v FROM "+pgx.Identifier{schema, "posts"}.Sanitize()+" t WHERE id<>$1) prior", newID).Scan(&priorCount, &priorRaw); err != nil || (upgradeSnapshot{priorCount, sha256.Sum256([]byte(priorRaw))}) != baseline["posts"] {
		t.Fatal("append changed prior posts")
	}
	// Every empty table must be intentional. Keep disabled features and
	// short-lived or sensitive account state out of this general-purpose
	// fixture; specialized integration tests cover those domains.
	intentionallyEmpty := map[string]string{
		"account_data_export_chunks": "account export fixture",
		"account_data_exports":       "account export fixture",
		"account_deletion_requests":  "account deletion fixture",
		"e2ee_devices":               "E2EE fixture",
		"e2ee_key_packages":          "E2EE fixture",
		"e2ee_mls_events":            "MLS fixture",
		"e2ee_mls_groups":            "MLS fixture",
		"e2ee_pilot_consents":        "MLS fixture",
		"call_revocations":           "call revocation fixture",
		"push_subscriptions":         "push subscription fixture",
		"trusted_live_locations":     "trusted location fixture",
		"two_factor_login_tickets":   "two-factor fixture",
		"user_two_factor":            "two-factor fixture",
		"user_blocks":                "block policy fixture",
		"user_chat_locks":            "chat lock fixture",
	}
	for name, reason := range intentionallyEmpty {
		if v, ok := baseline[name]; !ok || v.Count != 0 {
			t.Errorf("expected intentionally empty table %s (%s)", name, reason)
		}
	}
	populated := 0
	var total int64
	for name, v := range baseline {
		if v.Count > 0 {
			populated++
			total += v.Count
		} else if _, ok := intentionallyEmpty[name]; !ok {
			t.Errorf("empty fixture table without explicit coverage decision: %s", name)
		}
	}
	if t.Failed() {
		t.FailNow()
	}
	t.Logf("standard upgrade: %d tables (%d nonempty), %d rows, %d sequences, exact full-value digests, pre-102 projection and pre-103/106/107 upgrade, concurrent replay and append", len(baseline), populated, total, len(sequences))
}

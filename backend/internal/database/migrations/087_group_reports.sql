ALTER TABLE feed_reports ADD COLUMN IF NOT EXISTS group_snapshot JSONB;
ALTER TABLE feed_reports ADD COLUMN IF NOT EXISTS group_report_details TEXT NOT NULL DEFAULT '' CHECK(char_length(group_report_details)<=1000);
CREATE INDEX IF NOT EXISTS idx_feed_reports_group_quota ON feed_reports(reporter_id,created_at) WHERE target_type='community';
CREATE OR REPLACE FUNCTION report_chat_group(reporter BIGINT, room BIGINT, reason_text TEXT, details_text TEXT)
RETURNS TEXT LANGUAGE plpgsql AS $group_report$
DECLARE room_type TEXT; snapshot JSONB; allowed BOOLEAN; current_status TEXT;
BEGIN
 PERFORM pg_advisory_xact_lock(hashtextextended('chatnet:group-report:'||reporter::text,0));
 SELECT c.type,jsonb_build_object('name',COALESCE(c.name,''),'description',c.group_description,'avatarRef',COALESCE(c.group_avatar_ref,''),'adminIds',COALESCE((SELECT jsonb_agg(cm.user_id) FROM conversation_members cm WHERE cm.conversation_id=c.id AND cm.role IN ('owner','admin')),'[]'::jsonb)),
  EXISTS(SELECT 1 FROM conversation_members cm WHERE cm.conversation_id=c.id AND cm.user_id=reporter)
  OR (c.type='group' AND c.group_visibility='public' AND NOT EXISTS(SELECT 1 FROM user_blocks b WHERE
   (b.blocker_id=reporter AND b.blocked_id=c.created_by) OR (b.blocked_id=reporter AND b.blocker_id=c.created_by)))
 INTO room_type,snapshot,allowed FROM conversations c WHERE c.id=room;
 IF NOT FOUND OR NOT allowed THEN RETURN 'not_found'; END IF;
 IF room_type<>'group' THEN RETURN 'direct'; END IF;
 SELECT status INTO current_status FROM feed_reports WHERE reporter_id=reporter AND target_type='community' AND target_id=room FOR UPDATE;
 IF current_status='pending' THEN RETURN 'duplicate'; END IF;
 IF (SELECT count(*) FROM feed_reports WHERE reporter_id=reporter AND target_type='community' AND created_at>NOW()-INTERVAL '24 hours')>=10 THEN
  RETURN 'limited';
 END IF;
 INSERT INTO feed_reports(reporter_id,target_type,target_id,reason,group_report_details,group_snapshot)
 VALUES(reporter,'community',room,reason_text,details_text,snapshot)
 ON CONFLICT(reporter_id,target_type,target_id) DO UPDATE SET reason=EXCLUDED.reason,group_report_details=EXCLUDED.group_report_details,
 group_snapshot=EXCLUDED.group_snapshot,status='pending',created_at=NOW(),reviewed_by=NULL,reviewed_at=NULL;
 RETURN 'created';
END
$group_report$;

CREATE OR REPLACE FUNCTION group_report_reviewer_allowed(room BIGINT, snapshot JSONB, viewer BIGINT)
RETURNS BOOLEAN LANGUAGE sql STABLE AS $group_report_reviewer$
 SELECT NOT COALESCE(snapshot->'adminIds','[]'::jsonb) @> jsonb_build_array(viewer)
  AND NOT EXISTS(SELECT 1 FROM conversation_members cm WHERE cm.conversation_id=room AND cm.user_id=viewer AND cm.role IN ('owner','admin'))
$group_report_reviewer$;

CREATE TABLE IF NOT EXISTS conversation_translation_preferences (
 conversation_id BIGINT NOT NULL,
 user_id BIGINT NOT NULL,
 mode TEXT NOT NULL DEFAULT 'account' CHECK(mode IN ('account','on','off')),
 target_language VARCHAR(16),
 PRIMARY KEY(conversation_id,user_id),
 FOREIGN KEY(conversation_id,user_id) REFERENCES conversation_members(conversation_id,user_id) ON DELETE CASCADE
);
CREATE OR REPLACE FUNCTION conversation_translation_policy(room BIGINT, viewer BIGINT)
RETURNS TABLE(mode TEXT,target_language TEXT,effective_target TEXT,effective_auto BOOLEAN,encrypted BOOLEAN,room_type TEXT)
LANGUAGE sql STABLE AS $translation_policy$
 SELECT COALESCE(cp.mode,'account'),cp.target_language::text,
 COALESCE(cp.target_language,up.translation_target,'en')::text,
 CASE WHEN COALESCE(eg.epoch,0)>0 THEN FALSE
 WHEN cp.mode='on' THEN TRUE WHEN cp.mode='off' THEN FALSE ELSE COALESCE(up.auto_translate,TRUE) END,
 COALESCE(eg.epoch,0)>0,CASE WHEN c.saved_owner_id IS NOT NULL THEN 'saved' ELSE c.type END::text
 FROM conversation_members cm JOIN conversations c ON c.id=cm.conversation_id
 LEFT JOIN user_preferences up ON up.user_id=cm.user_id
 LEFT JOIN conversation_translation_preferences cp ON cp.conversation_id=cm.conversation_id AND cp.user_id=cm.user_id
 LEFT JOIN e2ee_mls_groups eg ON eg.conversation_id=c.id
 WHERE cm.conversation_id=room AND cm.user_id=viewer
$translation_policy$;

CREATE TABLE IF NOT EXISTS users (
    id BIGSERIAL PRIMARY KEY,
    email VARCHAR(254) UNIQUE NOT NULL,
    username VARCHAR(64) UNIQUE NOT NULL,
    password_hash TEXT NOT NULL,
    display_name VARCHAR(100) NOT NULL,
    bio VARCHAR(160) NOT NULL DEFAULT '',
    city VARCHAR(100) NOT NULL DEFAULT '',
    workplace VARCHAR(160) NOT NULL DEFAULT '',
    school VARCHAR(160) NOT NULL DEFAULT '',
    phone_e164 VARCHAR(32),
    searchable_by_username BOOLEAN NOT NULL DEFAULT TRUE,
    searchable_by_name BOOLEAN NOT NULL DEFAULT TRUE,
    searchable_by_email BOOLEAN NOT NULL DEFAULT TRUE,
    searchable_by_phone BOOLEAN NOT NULL DEFAULT FALSE,
    allow_friend_requests BOOLEAN NOT NULL DEFAULT TRUE,
    show_online_status BOOLEAN NOT NULL DEFAULT TRUE,
    avatar_ref TEXT,
    cover_ref TEXT,
    profile_updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    email_verified_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

ALTER TABLE users ADD COLUMN IF NOT EXISTS bio VARCHAR(160) NOT NULL DEFAULT '';
ALTER TABLE users ADD COLUMN IF NOT EXISTS workplace VARCHAR(160) NOT NULL DEFAULT '';
ALTER TABLE users ADD COLUMN IF NOT EXISTS school VARCHAR(160) NOT NULL DEFAULT '';
ALTER TABLE users ADD COLUMN IF NOT EXISTS city VARCHAR(100) NOT NULL DEFAULT '';
ALTER TABLE users ADD COLUMN IF NOT EXISTS avatar_ref TEXT;
ALTER TABLE users ADD COLUMN IF NOT EXISTS cover_ref TEXT;
ALTER TABLE users ADD COLUMN IF NOT EXISTS profile_updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW();
ALTER TABLE users ADD COLUMN IF NOT EXISTS phone_e164 VARCHAR(32);
ALTER TABLE users ADD COLUMN IF NOT EXISTS searchable_by_username BOOLEAN NOT NULL DEFAULT TRUE;
ALTER TABLE users ADD COLUMN IF NOT EXISTS searchable_by_name BOOLEAN NOT NULL DEFAULT TRUE;
ALTER TABLE users ADD COLUMN IF NOT EXISTS searchable_by_email BOOLEAN NOT NULL DEFAULT TRUE;
ALTER TABLE users ADD COLUMN IF NOT EXISTS searchable_by_phone BOOLEAN NOT NULL DEFAULT FALSE;
ALTER TABLE users ADD COLUMN IF NOT EXISTS allow_friend_requests BOOLEAN NOT NULL DEFAULT TRUE;
ALTER TABLE users ADD COLUMN IF NOT EXISTS show_online_status BOOLEAN NOT NULL DEFAULT TRUE;

CREATE INDEX IF NOT EXISTS idx_users_email ON users(email);
CREATE INDEX IF NOT EXISTS idx_users_username ON users(username);
CREATE UNIQUE INDEX IF NOT EXISTS idx_users_phone_e164
ON users(phone_e164) WHERE phone_e164 IS NOT NULL;
CREATE INDEX IF NOT EXISTS idx_users_username_lower ON users(lower(username));
CREATE INDEX IF NOT EXISTS idx_users_display_name_lower ON users(lower(display_name));

CREATE TABLE IF NOT EXISTS auth_sessions (
    token_hash TEXT PRIMARY KEY,
    user_id BIGINT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    expires_at TIMESTAMPTZ NOT NULL,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);
ALTER TABLE auth_sessions ADD COLUMN IF NOT EXISTS session_id UUID NOT NULL DEFAULT gen_random_uuid();
ALTER TABLE auth_sessions ADD COLUMN IF NOT EXISTS user_agent VARCHAR(180) NOT NULL DEFAULT '';
ALTER TABLE auth_sessions ADD COLUMN IF NOT EXISTS last_seen_at TIMESTAMPTZ NOT NULL DEFAULT NOW();
CREATE UNIQUE INDEX IF NOT EXISTS idx_auth_sessions_public_id ON auth_sessions(session_id);
CREATE INDEX IF NOT EXISTS idx_auth_sessions_user_expiry ON auth_sessions(user_id, expires_at DESC);
CREATE INDEX IF NOT EXISTS idx_auth_sessions_expiry ON auth_sessions(expires_at);

CREATE TABLE IF NOT EXISTS conversations (
    id BIGSERIAL PRIMARY KEY,
    type VARCHAR(16) NOT NULL CHECK (type IN ('direct', 'group')),
    name VARCHAR(120),
    direct_key VARCHAR(80) UNIQUE,
    created_by BIGINT REFERENCES users(id) ON DELETE SET NULL,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE TABLE IF NOT EXISTS conversation_members (
    conversation_id BIGINT NOT NULL REFERENCES conversations(id) ON DELETE CASCADE,
    user_id BIGINT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    role VARCHAR(16) NOT NULL DEFAULT 'member',
    last_read_message_id BIGINT NOT NULL DEFAULT 0,
    cleared_through_message_id BIGINT NOT NULL DEFAULT 0,
    joined_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    PRIMARY KEY (conversation_id, user_id)
);

ALTER TABLE conversation_members ADD COLUMN IF NOT EXISTS cleared_through_message_id BIGINT NOT NULL DEFAULT 0;
-- Preserve previously cleared conversations when introducing the per-member visibility flag.
DO $history_visibility$
BEGIN
    IF NOT EXISTS (SELECT 1 FROM pg_attribute WHERE attrelid = 'conversation_members'::regclass AND attname = 'history_hidden' AND NOT attisdropped) THEN
        ALTER TABLE conversation_members ADD COLUMN history_hidden BOOLEAN NOT NULL DEFAULT FALSE;
        UPDATE conversation_members SET history_hidden = TRUE WHERE cleared_through_message_id > 0;
    END IF;
END $history_visibility$;

CREATE INDEX IF NOT EXISTS idx_conversation_members_user
ON conversation_members(user_id, conversation_id);

CREATE TABLE IF NOT EXISTS friend_connections (
    user_low BIGINT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    user_high BIGINT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    requested_by BIGINT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    status VARCHAR(16) NOT NULL DEFAULT 'pending' CHECK (status IN ('pending', 'accepted')),
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    PRIMARY KEY (user_low, user_high),
    CHECK (user_low < user_high),
    CHECK (requested_by = user_low OR requested_by = user_high)
);

CREATE INDEX IF NOT EXISTS idx_friend_connections_low
ON friend_connections(user_low, status, updated_at DESC);

CREATE INDEX IF NOT EXISTS idx_friend_connections_high
ON friend_connections(user_high, status, updated_at DESC);

-- Blocks are directional, but neither party can contact the other directly.
CREATE TABLE IF NOT EXISTS user_blocks (
    blocker_id BIGINT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    blocked_id BIGINT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    PRIMARY KEY (blocker_id, blocked_id),
    CHECK (blocker_id <> blocked_id)
);
CREATE INDEX IF NOT EXISTS idx_user_blocks_target ON user_blocks(blocked_id,blocker_id);

-- Reports are private moderation records. Never include them in public profiles.
CREATE TABLE IF NOT EXISTS user_reports (
    id BIGSERIAL PRIMARY KEY,
    reporter_id BIGINT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    reported_id BIGINT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    reason VARCHAR(24) NOT NULL CHECK (reason IN ('spam','harassment','impersonation','other')),
    details VARCHAR(1000) NOT NULL DEFAULT '',
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    CHECK (reporter_id <> reported_id)
);
CREATE INDEX IF NOT EXISTS idx_user_reports_reporter_time
ON user_reports(reporter_id, created_at DESC);

-- A friend-request ledger persists independently of cancellation/unfriend;
-- otherwise send/cancel loops could bypass anti-harassment controls.
CREATE TABLE IF NOT EXISTS friend_request_events (
    id BIGSERIAL PRIMARY KEY,
    sender_id BIGINT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    recipient_id BIGINT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    CHECK (sender_id <> recipient_id)
);
CREATE INDEX IF NOT EXISTS idx_friend_request_events_sender_time
ON friend_request_events(sender_id, created_at DESC);

-- Personal friend labels are visible only to the owner of the account.
CREATE TABLE IF NOT EXISTS friend_contact_metadata (
    owner_id BIGINT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    contact_id BIGINT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    nickname VARCHAR(60) NOT NULL DEFAULT '',
    note VARCHAR(1500) NOT NULL DEFAULT '',
    favorite BOOLEAN NOT NULL DEFAULT FALSE,
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    PRIMARY KEY (owner_id, contact_id),
    CHECK (owner_id <> contact_id)
);

CREATE TABLE IF NOT EXISTS messages (
    id BIGSERIAL PRIMARY KEY,
    conversation_id BIGINT NOT NULL REFERENCES conversations(id) ON DELETE CASCADE,
    user_id BIGINT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    text TEXT NOT NULL,
    reply_to_message_id BIGINT,
    edited_at TIMESTAMPTZ,
    deleted_at TIMESTAMPTZ,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

ALTER TABLE messages ADD COLUMN IF NOT EXISTS reply_to_message_id BIGINT;
-- Keep the opaque Story reference after expiry/deletion; never retain private media.
ALTER TABLE messages ADD COLUMN IF NOT EXISTS reply_to_story_id BIGINT;
-- Persist the forwarded marker separately so the original message remains unchanged.
ALTER TABLE messages ADD COLUMN IF NOT EXISTS forwarded BOOLEAN NOT NULL DEFAULT FALSE;
ALTER TABLE messages ADD COLUMN IF NOT EXISTS edited_at TIMESTAMPTZ;
ALTER TABLE messages ADD COLUMN IF NOT EXISTS deleted_at TIMESTAMPTZ;
ALTER TABLE messages ADD COLUMN IF NOT EXISTS client_id VARCHAR(64);
-- Immutable fingerprint of the original POST body for loss-of-ACK retries.
-- Unlike messages.text/attachments, this never changes on edit or recall.
ALTER TABLE messages ADD COLUMN IF NOT EXISTS request_fingerprint CHAR(64);
CREATE UNIQUE INDEX IF NOT EXISTS idx_messages_sender_client_id
ON messages(user_id, client_id) WHERE client_id IS NOT NULL;
DO $$
BEGIN
    IF NOT EXISTS (
        SELECT 1
        FROM pg_constraint
        WHERE conrelid='messages'::regclass
          AND conname='messages_reply_to_message_fk'
    ) THEN
        ALTER TABLE messages
            ADD CONSTRAINT messages_reply_to_message_fk
            FOREIGN KEY (reply_to_message_id) REFERENCES messages(id) ON DELETE SET NULL;
    END IF;
END $$;

CREATE INDEX IF NOT EXISTS idx_messages_conversation
ON messages(conversation_id, id DESC);

CREATE TABLE IF NOT EXISTS message_reactions (
    message_id BIGINT NOT NULL REFERENCES messages(id) ON DELETE CASCADE,
    user_id BIGINT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    emoji VARCHAR(16) NOT NULL,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    PRIMARY KEY (message_id, user_id, emoji)
);

CREATE INDEX IF NOT EXISTS idx_message_reactions_message
ON message_reactions(message_id, emoji);

CREATE TABLE IF NOT EXISTS message_attachments (
    id BIGSERIAL PRIMARY KEY,
    message_id BIGINT NOT NULL REFERENCES messages(id) ON DELETE CASCADE,
    storage_ref TEXT NOT NULL,
    original_name VARCHAR(180) NOT NULL,
    content_type VARCHAR(160) NOT NULL,
    size_bytes BIGINT NOT NULL CHECK (size_bytes > 0),
    kind VARCHAR(16) NOT NULL CHECK (kind IN ('image', 'video', 'audio', 'file')),
    position INTEGER NOT NULL DEFAULT 0,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE INDEX IF NOT EXISTS idx_message_attachments_message
ON message_attachments(message_id, position, id);

CREATE TABLE IF NOT EXISTS posts (
    id BIGSERIAL PRIMARY KEY,
    user_id BIGINT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    content TEXT NOT NULL,
    likes_count INTEGER NOT NULL DEFAULT 0,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE INDEX IF NOT EXISTS idx_posts_created_at ON posts(created_at DESC);

ALTER TABLE posts ADD COLUMN IF NOT EXISTS visibility VARCHAR(12) NOT NULL DEFAULT 'public';
ALTER TABLE posts ADD COLUMN IF NOT EXISTS background VARCHAR(16) NOT NULL DEFAULT '';
ALTER TABLE posts ADD COLUMN IF NOT EXISTS publish_location JSONB;
ALTER TABLE posts ADD COLUMN IF NOT EXISTS photo_source TEXT NOT NULL DEFAULT '';
ALTER TABLE posts ADD COLUMN IF NOT EXISTS camera_captured_at TIMESTAMPTZ;
ALTER TABLE posts ADD COLUMN IF NOT EXISTS updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW();
CREATE INDEX IF NOT EXISTS idx_posts_visibility_id ON posts(visibility,id DESC);
ALTER TABLE posts ADD COLUMN IF NOT EXISTS community_id BIGINT REFERENCES conversations(id) ON DELETE CASCADE;
CREATE INDEX IF NOT EXISTS idx_posts_community_id ON posts(community_id,id DESC) WHERE community_id IS NOT NULL;
ALTER TABLE posts ADD COLUMN IF NOT EXISTS topic_name VARCHAR(80) NOT NULL DEFAULT '';
ALTER TABLE posts ADD COLUMN IF NOT EXISTS topic_key VARCHAR(160) NOT NULL DEFAULT '';
CREATE INDEX IF NOT EXISTS idx_posts_topic_key ON posts(topic_key,id DESC) WHERE topic_key <> '' AND visibility='public' AND community_id IS NULL;
ALTER TABLE posts ADD COLUMN IF NOT EXISTS topic_names TEXT[] NOT NULL DEFAULT '{}';
ALTER TABLE posts ADD COLUMN IF NOT EXISTS topic_keys TEXT[] NOT NULL DEFAULT '{}';
UPDATE posts SET topic_names=ARRAY[topic_name::text], topic_keys=ARRAY[topic_key::text] WHERE topic_key<>'' AND cardinality(topic_keys)=0;
CREATE INDEX IF NOT EXISTS idx_posts_topic_keys ON posts USING GIN(topic_keys) WHERE visibility='public' AND community_id IS NULL;

-- Durable per-user notification for an explicit friend tag on a post.
-- Uniqueness prevents duplicate alerts when the post is edited repeatedly.
CREATE TABLE IF NOT EXISTS post_mentions (
    id BIGSERIAL PRIMARY KEY,
    post_id BIGINT NOT NULL REFERENCES posts(id) ON DELETE CASCADE,
    user_id BIGINT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    read_at TIMESTAMPTZ,
    UNIQUE(post_id, user_id)
);
CREATE INDEX IF NOT EXISTS idx_post_mentions_recipient
ON post_mentions(user_id, id DESC);

CREATE TABLE IF NOT EXISTS saved_posts (
    post_id BIGINT NOT NULL REFERENCES posts(id) ON DELETE CASCADE,
    user_id BIGINT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    PRIMARY KEY(post_id,user_id)
);
CREATE INDEX IF NOT EXISTS idx_saved_posts_user ON saved_posts(user_id,post_id DESC);

CREATE TABLE IF NOT EXISTS feed_reports (
    id BIGSERIAL PRIMARY KEY,
    reporter_id BIGINT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    target_type VARCHAR(12) NOT NULL CHECK(target_type IN ('post','comment','story')),
    target_id BIGINT NOT NULL,
    reason VARCHAR(500) NOT NULL,
    status VARCHAR(16) NOT NULL DEFAULT 'pending',
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    UNIQUE(reporter_id,target_type,target_id)
);
CREATE INDEX IF NOT EXISTS idx_feed_reports_status ON feed_reports(status,created_at DESC);

-- A trusted database administrator provisions reviewers; user-controlled profile
-- settings must never be able to grant moderation permissions.
CREATE TABLE IF NOT EXISTS feed_moderators (
    user_id BIGINT PRIMARY KEY REFERENCES users(id) ON DELETE CASCADE,
    granted_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);
ALTER TABLE feed_reports ADD COLUMN IF NOT EXISTS reviewed_by BIGINT REFERENCES users(id) ON DELETE SET NULL;
ALTER TABLE feed_reports ADD COLUMN IF NOT EXISTS reviewed_at TIMESTAMPTZ;



CREATE TABLE IF NOT EXISTS post_attachments (
    id BIGSERIAL PRIMARY KEY,
    post_id BIGINT NOT NULL REFERENCES posts(id) ON DELETE CASCADE,
    storage_ref TEXT NOT NULL,
    original_name VARCHAR(180) NOT NULL,
    content_type VARCHAR(160) NOT NULL,
    size_bytes BIGINT NOT NULL CHECK (size_bytes > 0),
    kind VARCHAR(16) NOT NULL CHECK (kind IN ('image', 'video')),
    position INTEGER NOT NULL DEFAULT 0,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE INDEX IF NOT EXISTS idx_post_attachments_post
ON post_attachments(post_id, position, id);

CREATE TABLE IF NOT EXISTS stories (
    id BIGSERIAL PRIMARY KEY,
    user_id BIGINT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    storage_ref TEXT NOT NULL,
    original_name VARCHAR(180) NOT NULL,
    content_type VARCHAR(160) NOT NULL,
    size_bytes BIGINT NOT NULL CHECK (size_bytes > 0),
    kind VARCHAR(16) NOT NULL CHECK (kind IN ('image', 'video')),
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    expires_at TIMESTAMPTZ NOT NULL DEFAULT (NOW() + INTERVAL '24 hours')
);

CREATE INDEX IF NOT EXISTS idx_stories_active
ON stories(expires_at, created_at DESC);

CREATE TABLE IF NOT EXISTS post_likes (
    post_id BIGINT NOT NULL REFERENCES posts(id) ON DELETE CASCADE,
    user_id BIGINT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    PRIMARY KEY (post_id, user_id)
);

CREATE TABLE IF NOT EXISTS comments (
    id BIGSERIAL PRIMARY KEY,
    post_id BIGINT NOT NULL REFERENCES posts(id) ON DELETE CASCADE,
    user_id BIGINT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    content TEXT NOT NULL,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE INDEX IF NOT EXISTS idx_comments_post_id ON comments(post_id, created_at);
ALTER TABLE comments ADD COLUMN IF NOT EXISTS updated_at TIMESTAMPTZ;

ALTER TABLE comments ADD COLUMN IF NOT EXISTS parent_id BIGINT;
CREATE UNIQUE INDEX IF NOT EXISTS idx_comments_post_comment ON comments(post_id, id);
DO $$
BEGIN
    IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conrelid='comments'::regclass AND conname='comments_parent_post_fk') THEN
        ALTER TABLE comments ADD CONSTRAINT comments_parent_post_fk
            FOREIGN KEY (post_id, parent_id) REFERENCES comments(post_id, id) ON DELETE CASCADE;
        ALTER TABLE comments ADD CONSTRAINT comments_parent_order CHECK (parent_id < id);
    END IF;
END $$;
CREATE INDEX IF NOT EXISTS idx_comments_parent ON comments(parent_id) WHERE parent_id IS NOT NULL;

CREATE TABLE IF NOT EXISTS user_preferences (
    user_id BIGINT PRIMARY KEY REFERENCES users(id) ON DELETE CASCADE,
    translation_target VARCHAR(16) NOT NULL DEFAULT 'en',
    auto_translate BOOLEAN NOT NULL DEFAULT TRUE,
    app_locale VARCHAR(16) NOT NULL DEFAULT 'auto',
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

ALTER TABLE user_preferences
ADD COLUMN IF NOT EXISTS app_locale VARCHAR(16) NOT NULL DEFAULT 'auto';

CREATE TABLE IF NOT EXISTS message_translations (
    message_id BIGINT NOT NULL REFERENCES messages(id) ON DELETE CASCADE,
    target_language VARCHAR(16) NOT NULL,
    translated_text TEXT NOT NULL,
    provider VARCHAR(64) NOT NULL DEFAULT '',
    model VARCHAR(128) NOT NULL DEFAULT '',
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    PRIMARY KEY (message_id, target_language)
);

CREATE INDEX IF NOT EXISTS idx_message_translations_message
ON message_translations(message_id);

CREATE TABLE IF NOT EXISTS push_subscriptions (
    subscription_id UUID PRIMARY KEY,
    user_id BIGINT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE INDEX IF NOT EXISTS idx_push_subscriptions_user
ON push_subscriptions(user_id, updated_at DESC);

CREATE TABLE IF NOT EXISTS call_sessions (
    id VARCHAR(40) PRIMARY KEY,
    conversation_id BIGINT NOT NULL REFERENCES conversations(id) ON DELETE CASCADE,
    created_by BIGINT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    media_type VARCHAR(16) NOT NULL CHECK (media_type IN ('audio', 'video')),
    status VARCHAR(16) NOT NULL CHECK (status IN ('ringing', 'active', 'ended', 'cancelled')),
    livekit_room VARCHAR(40) UNIQUE NOT NULL,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    started_at TIMESTAMPTZ,
    ended_at TIMESTAMPTZ
);

CREATE UNIQUE INDEX IF NOT EXISTS idx_call_sessions_active_conversation
ON call_sessions(conversation_id)
WHERE status IN ('ringing', 'active');

CREATE INDEX IF NOT EXISTS idx_call_sessions_conversation_created
ON call_sessions(conversation_id, created_at DESC);

CREATE TABLE IF NOT EXISTS call_participants (
    call_id VARCHAR(40) NOT NULL REFERENCES call_sessions(id) ON DELETE CASCADE,
    user_id BIGINT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    role VARCHAR(16) NOT NULL CHECK (role IN ('host', 'cohost', 'participant')),
    invited_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    joined_at TIMESTAMPTZ,
    left_at TIMESTAMPTZ,
    declined_at TIMESTAMPTZ,
    PRIMARY KEY (call_id, user_id)
);

ALTER TABLE call_participants ADD COLUMN IF NOT EXISTS invited_at TIMESTAMPTZ NOT NULL DEFAULT NOW();
ALTER TABLE call_participants ADD COLUMN IF NOT EXISTS declined_at TIMESTAMPTZ;
ALTER TABLE call_participants ALTER COLUMN joined_at DROP NOT NULL;

CREATE INDEX IF NOT EXISTS idx_call_participants_user_invited
ON call_participants(user_id, invited_at DESC);

-- Marketplace v1: product price unit is seller-supplied catalog metadata,
-- NOT an approved payment method. No customer funds are held or moved here.
CREATE TABLE IF NOT EXISTS market_products (
    id BIGSERIAL PRIMARY KEY,
    seller_id BIGINT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    title VARCHAR(160) NOT NULL CHECK (length(trim(title)) > 0),
    description TEXT NOT NULL DEFAULT '',
    price_amount BIGINT NOT NULL CHECK (price_amount > 0),
    price_unit VARCHAR(16) NOT NULL CHECK (length(trim(price_unit)) > 0),
    stock INTEGER NOT NULL CHECK (stock >= 0),
    status VARCHAR(16) NOT NULL DEFAULT 'draft'
       CHECK (status IN ('draft','published','archived')),
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);
CREATE INDEX IF NOT EXISTS idx_market_products_published
    ON market_products(id DESC) WHERE status='published';
CREATE INDEX IF NOT EXISTS idx_market_products_seller
    ON market_products(seller_id, id DESC);

CREATE TABLE IF NOT EXISTS market_cart_items (
    buyer_id BIGINT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    product_id BIGINT NOT NULL REFERENCES market_products(id) ON DELETE CASCADE,
    quantity INTEGER NOT NULL CHECK (quantity > 0 AND quantity <= 99),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    PRIMARY KEY (buyer_id, product_id)
);

-- Checkout creates a non-binding preview order until payment method,
-- compliance, funds flow, inventory reservation and refund rules are approved.
CREATE TABLE IF NOT EXISTS market_orders (
    id BIGSERIAL PRIMARY KEY,
    buyer_id BIGINT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    seller_id BIGINT NOT NULL REFERENCES users(id),
    idempotency_key VARCHAR(100) NOT NULL,
    amount_total BIGINT NOT NULL CHECK (amount_total > 0),
    price_unit VARCHAR(16) NOT NULL,
    status VARCHAR(40) NOT NULL DEFAULT 'awaiting_payment_configuration'
        CHECK (status = 'awaiting_payment_configuration'),
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    UNIQUE (buyer_id, idempotency_key)
);
CREATE INDEX IF NOT EXISTS idx_market_orders_buyer
    ON market_orders(buyer_id, id DESC);

CREATE TABLE IF NOT EXISTS market_order_items (
    order_id BIGINT NOT NULL REFERENCES market_orders(id) ON DELETE CASCADE,
    product_id BIGINT NOT NULL REFERENCES market_products(id),
    title VARCHAR(160) NOT NULL,
    unit_price BIGINT NOT NULL CHECK (unit_price > 0),
    quantity INTEGER NOT NULL CHECK (quantity > 0),
    PRIMARY KEY (order_id, product_id)
);
-- See migrations/027_feed_create_receipts.sql for the Feed receipt contract.
-- Durable Feed create receipts. A receipt is inserted and finalized in the
-- SAME transaction as the Post/Comment/Story write. Never commit pending rows.
CREATE TABLE IF NOT EXISTS feed_create_receipts (
    user_id BIGINT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    operation VARCHAR(80) NOT NULL,
    idempotency_key VARCHAR(100) NOT NULL,
    request_hash BYTEA NOT NULL CHECK (octet_length(request_hash) = 32),
    resource_id BIGINT NOT NULL DEFAULT 0 CHECK (resource_id >= 0),
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    PRIMARY KEY (user_id, operation, idempotency_key)
);
CREATE INDEX IF NOT EXISTS idx_feed_create_receipts_created_at
    ON feed_create_receipts(created_at);
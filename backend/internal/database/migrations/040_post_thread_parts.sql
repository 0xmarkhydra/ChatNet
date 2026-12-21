-- Additive migration for self-threads ("1/2 -> 2/2"): text continuations of
-- one post by its own author. The root stays an ordinary post, so feed
-- access, likes, comments and reposts are unchanged; a part is only ever
-- read together with its root. Numbered after main's 039 to avoid a clash.
CREATE TABLE IF NOT EXISTS post_thread_parts (
    id BIGSERIAL PRIMARY KEY,
    post_id BIGINT NOT NULL REFERENCES posts(id) ON DELETE CASCADE,
    position SMALLINT NOT NULL CHECK (position BETWEEN 2 AND 10),
    content TEXT NOT NULL CHECK (char_length(content) BETWEEN 1 AND 5000),
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    UNIQUE (post_id, position)
);

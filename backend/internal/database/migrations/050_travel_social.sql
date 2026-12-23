-- Requests to join a shared current trip. Accepting one adds a travel_trip_members row;
-- prior_accepted keeps that row's earlier value (NULL: no row) so undo can restore it.
-- A withdrawn row is kept so that asking again does not bypass a "later" answer.
CREATE TABLE IF NOT EXISTS travel_trip_join_requests (
    user_id BIGINT NOT NULL,
    trip_id UUID NOT NULL,
    requester_id BIGINT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    status TEXT NOT NULL DEFAULT 'pending' CHECK (status IN ('pending','accepted','later')),
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    answered_at TIMESTAMPTZ,
    prior_accepted BOOLEAN,
    withdrawn_at TIMESTAMPTZ,
    PRIMARY KEY (user_id, trip_id, requester_id),
    FOREIGN KEY (user_id, trip_id) REFERENCES travel_trips(user_id, id) ON DELETE CASCADE,
    CHECK (user_id <> requester_id)
);
CREATE INDEX IF NOT EXISTS idx_travel_join_requester ON travel_trip_join_requests(requester_id);

-- One "where next" poll per person; friends vote for one option each.
CREATE TABLE IF NOT EXISTS travel_next_polls (
    user_id BIGINT PRIMARY KEY REFERENCES users(id) ON DELETE CASCADE,
    ends_at TIMESTAMPTZ NOT NULL,
    decided_option UUID,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);
CREATE TABLE IF NOT EXISTS travel_next_poll_options (
    user_id BIGINT NOT NULL REFERENCES travel_next_polls(user_id) ON DELETE CASCADE,
    id UUID NOT NULL,
    position SMALLINT NOT NULL,
    place TEXT NOT NULL CHECK (char_length(place) BETWEEN 1 AND 80),
    PRIMARY KEY (user_id, id)
);
CREATE TABLE IF NOT EXISTS travel_next_poll_votes (
    user_id BIGINT NOT NULL,
    voter_id BIGINT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    option_id UUID NOT NULL,
    PRIMARY KEY (user_id, voter_id),
    FOREIGN KEY (user_id, option_id) REFERENCES travel_next_poll_options(user_id, id) ON DELETE CASCADE
);
CREATE INDEX IF NOT EXISTS idx_travel_poll_votes_option ON travel_next_poll_votes(user_id, option_id);
CREATE INDEX IF NOT EXISTS idx_travel_poll_votes_voter ON travel_next_poll_votes(voter_id);

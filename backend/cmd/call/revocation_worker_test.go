package main

import (
	"context"
	"errors"
	"testing"
	"time"
)

// fakeRevocationStore lets the worker policy run without Postgres.
type fakeRevocationStore struct {
	jobs        []callRevocation
	claimErr    error
	statsErr    error
	leftFound   bool
	completed   []int64
	retried     map[int64]string
	retryAt     map[int64]time.Time
	deadLetters map[int64]string
	deferred    []int64
}

func newFakeRevocationStore(jobs ...callRevocation) *fakeRevocationStore {
	return &fakeRevocationStore{
		jobs:        jobs,
		retried:     map[int64]string{},
		retryAt:     map[int64]time.Time{},
		deadLetters: map[int64]string{},
	}
}

func (f *fakeRevocationStore) queueStats(context.Context) (int, time.Time, error) {
	return len(f.jobs), time.Now(), f.statsErr
}
func (f *fakeRevocationStore) claim(_ context.Context, limit int) ([]callRevocation, error) {
	if f.claimErr != nil {
		return nil, f.claimErr
	}
	if len(f.jobs) > limit {
		return f.jobs[:limit], nil
	}
	return f.jobs, nil
}
func (f *fakeRevocationStore) complete(_ context.Context, job callRevocation) error {
	f.completed = append(f.completed, job.ID)
	return nil
}
func (f *fakeRevocationStore) retry(_ context.Context, job callRevocation, at time.Time, code string) error {
	f.retried[job.ID] = code
	f.retryAt[job.ID] = at
	return nil
}
func (f *fakeRevocationStore) deadLetter(_ context.Context, job callRevocation, code string) error {
	f.deadLetters[job.ID] = code
	return nil
}
func (f *fakeRevocationStore) deferUntil(_ context.Context, job callRevocation, _, _ time.Time) error {
	f.deferred = append(f.deferred, job.ID)
	return nil
}
func (f *fakeRevocationStore) enqueueCallFinished(context.Context, callSession) error { return nil }
func (f *fakeRevocationStore) markLeftAndEnqueue(context.Context, callSession, int64, bool) error {
	return nil
}
func (f *fakeRevocationStore) blockedCalls(context.Context, callRevocation) ([]revocableCall, error) {
	return nil, nil
}
func (f *fakeRevocationStore) removedMemberCalls(context.Context, callRevocation) ([]callSession, error) {
	return nil, nil
}
func (f *fakeRevocationStore) leftParticipantCall(context.Context, callRevocation) (callSession, bool, error) {
	return callSession{}, f.leftFound, nil
}
func (f *fakeRevocationStore) finishedCall(context.Context, callRevocation) (callSession, []int64, bool, error) {
	return callSession{}, nil, false, nil
}
func (f *fakeRevocationStore) markParticipantRevoked(context.Context, string, int64) (bool, error) {
	return false, nil
}

func TestRevocationWorkerCompletesJobsWithNothingLeftToRevoke(t *testing.T) {
	store := newFakeRevocationStore(
		callRevocation{ID: 1, Reason: "participant_left", CallID: "gone", TargetUserID: 7},
		callRevocation{ID: 2, Reason: "block", ActorUserID: 3, TargetUserID: 4},
		callRevocation{ID: 3, Reason: "member_removed", ConversationID: 9, TargetUserID: 4},
		callRevocation{ID: 4, Reason: "call_finished", CallID: "gone"},
	)
	(&server{revocations: store}).processPendingCallRevocation(context.Background())
	if len(store.completed) != 4 || len(store.retried) != 0 || len(store.deferred) != 0 {
		t.Fatalf("completed=%v retried=%v deferred=%v", store.completed, store.retried, store.deferred)
	}
}

func TestRevocationWorkerRetriesUnknownReasonWithBackoff(t *testing.T) {
	store := newFakeRevocationStore(callRevocation{ID: 5, Reason: "typo", Attempts: 3})
	before := time.Now()
	(&server{revocations: store}).processPendingCallRevocation(context.Background())
	if _, ok := store.retried[5]; !ok || len(store.completed) != 0 {
		t.Fatalf("retried=%v completed=%v", store.retried, store.completed)
	}
	if wait := store.retryAt[5].Sub(before); wait < 4*time.Second || wait > 5*time.Second {
		t.Fatalf("retry delay = %s, want about 4s for attempt 3", wait)
	}
}

func TestRevocationWorkerDeadLettersOnlyMalformedJobsAtTheLimit(t *testing.T) {
	store := newFakeRevocationStore(callRevocation{ID: 6, Reason: "typo", Attempts: maxCallRevocationAttempts - 1})
	(&server{revocations: store}).processPendingCallRevocation(context.Background())
	if _, ok := store.deadLetters[6]; !ok {
		t.Fatalf("malformed job at the attempt limit was not dead-lettered: %v", store.retried)
	}

	// A real revocation keeps retrying: dropping it could leave media running.
	s := &server{revocations: newFakeRevocationStore()}
	valid := callRevocation{ID: 7, Reason: "block", Attempts: maxCallRevocationAttempts + 5}
	s.retryCallRevocation(context.Background(), valid, errors.New("livekit down"))
	fake := s.revocations.(*fakeRevocationStore)
	if _, dead := fake.deadLetters[7]; dead {
		t.Fatal("valid revocation was dead-lettered")
	}
	if _, ok := fake.retried[7]; !ok {
		t.Fatal("valid revocation was not rescheduled")
	}
}

func TestRevocationWorkerRetriesWhenParticipantRevokeFails(t *testing.T) {
	store := newFakeRevocationStore(callRevocation{ID: 8, Reason: "participant_left", CallID: "c", TargetUserID: 7})
	store.leftFound = true
	(&server{revocations: store}).processPendingCallRevocation(context.Background())
	if len(store.completed) != 0 {
		t.Fatalf("job completed although revoke failed: %v", store.completed)
	}
	if _, ok := store.retried[8]; !ok {
		t.Fatalf("job was not retried: %v", store.retried)
	}
}

func TestRevocationWorkerStopsWhenClaimFails(t *testing.T) {
	store := newFakeRevocationStore(callRevocation{ID: 9, Reason: "typo"})
	store.claimErr = errors.New("db down")
	store.statsErr = errors.New("db down")
	(&server{revocations: store}).processPendingCallRevocation(context.Background())
	if len(store.completed)+len(store.retried)+len(store.deadLetters) != 0 {
		t.Fatal("worker touched jobs after a failed claim")
	}
}

type cancellationRevocationStore struct {
	*fakeRevocationStore
	entered chan struct{}
	release chan struct{}
	claims  int
}

func (f *cancellationRevocationStore) claim(ctx context.Context, _ int) ([]callRevocation, error) {
	f.claims++
	if f.claims == 1 {
		close(f.entered)
	}
	select {
	case <-ctx.Done():
		return nil, ctx.Err()
	case <-f.release:
		return nil, errors.New("test cleanup")
	}
}

func TestRevocationWorkerShutdownCancelsPendingClaim(t *testing.T) {
	ctx, cancel := context.WithCancel(context.Background())
	defer cancel()
	store := &cancellationRevocationStore{
		fakeRevocationStore: newFakeRevocationStore(),
		entered:             make(chan struct{}),
		release:             make(chan struct{}),
	}
	defer close(store.release)
	done := make(chan struct{})
	go func() {
		defer close(done)
		(&server{revocations: store}).processCallRevocations(ctx)
	}()
	select {
	case <-store.entered:
	case <-time.After(2 * time.Second):
		t.Fatal("worker did not enter claim")
	}
	cancel()
	select {
	case <-done:
	case <-time.After(2 * time.Second):
		t.Fatal("worker did not stop after canceling claim")
	}
	if store.claims != 1 || len(store.completed) != 0 || len(store.retried) != 0 || len(store.deadLetters) != 0 || len(store.deferred) != 0 {
		t.Fatal("canceled claim must not acknowledge, retry or touch jobs")
	}
}

package main

import (
	"context"
	"errors"
	"fmt"
	"log"
	"net"
	"time"

	"github.com/jackc/pgx/v5/pgconn"
	"github.com/jackc/pgx/v5/pgtype"
	"github.com/livekit/protocol/livekit"
	"github.com/twitchtv/twirp"
	"google.golang.org/protobuf/encoding/protowire"
)

const (
	callRevocationPollInterval           = 5 * time.Second
	callRevocationTokenWindow            = 11 * time.Minute
	callRevocationSafetyWindow           = time.Minute
	callRevocationScheduleDelayTolerance = 30 * time.Second
	callRevocationBatchSize              = 16
	maxCallRevocationAttempts            = 12
)

type liveKitRoomParticipantService interface {
	RemoveParticipant(context.Context, *livekit.RoomParticipantIdentity) (*livekit.RemoveParticipantResponse, error)
}

type callRevocation struct {
	ID                        int64
	Reason                    string
	ConversationID            int64
	CallID                    string
	ActorUserID               int64
	TargetUserID              int64
	Attempts                  int
	CreatedAt                 time.Time
	AvailableAt               time.Time
	LockedUntil               time.Time
	RevocationWindowStartedAt pgtype.Timestamptz
}

type revocableCall struct {
	callSession
	ConversationType string
}

func (s *server) markParticipantLeftAndQueue(ctx context.Context, call callSession, userID int64, declined bool) error {
	return s.revocationStore().markLeftAndEnqueue(ctx, call, userID, declined)
}

func (s *server) ensureCallFinishedJob(ctx context.Context, call callSession) error {
	return s.revocationStore().enqueueCallFinished(ctx, call)
}

func (s *server) processCallRevocations(ctx context.Context) {
	ticker := time.NewTicker(callRevocationPollInterval)
	defer ticker.Stop()
	for {
		s.processPendingCallRevocation(ctx)
		select {
		case <-ctx.Done():
			return
		case <-ticker.C:
		}
	}
}

func (s *server) processPendingCallRevocation(ctx context.Context) {
	store := s.revocationStore()
	s.logCallRevocationQueueStats(ctx)
	jobs, err := s.claimCallRevocations(ctx)
	if err != nil {
		log.Printf("claim call revocation failed code=%s", safeCallErrorCode(err))
		return
	}
	for _, job := range jobs {
		jobCtx, cancel := context.WithTimeout(ctx, 30*time.Second)
		affected, err := s.processCallRevocation(jobCtx, job)
		cancel()
		if err != nil {
			s.retryCallRevocation(ctx, job, err)
			continue
		}
		if affected && !s.liveKitConfigured() {
			s.retryCallRevocation(ctx, job, errors.New("livekit is not configured"))
			continue
		}
		if affected && (job.Reason == "block" || job.Reason == "member_removed") {
			now := time.Now()
			startedAt := callRevocationWindowStart(job, now)
			job.RevocationWindowStartedAt = pgtype.Timestamptz{Time: startedAt, Valid: true}
			if retryAt, wait := callRevocationPollAt(job, now); wait {
				s.deferCallRevocation(ctx, job, retryAt, startedAt)
				continue
			}
		}
		if err := store.complete(ctx, job); err != nil {
			log.Printf("complete call revocation failed id=%d code=%s", job.ID, safeCallErrorCode(err))
		}
	}
}

func (s *server) logCallRevocationQueueStats(ctx context.Context) {
	depth, oldest, err := s.revocationStore().queueStats(ctx)
	if err != nil {
		log.Printf("call revocation queue stats failed code=%s", safeCallErrorCode(err))
		return
	}
	if depth == 0 {
		return
	}
	age := time.Since(oldest).Seconds()
	if age < 0 {
		age = 0
	}
	log.Printf("call revocation queue depth=%d oldest_age_seconds=%.0f", depth, age)
}

func (s *server) claimCallRevocations(ctx context.Context) ([]callRevocation, error) {
	return s.revocationStore().claim(ctx, callRevocationBatchSize)
}

func (s *server) retryCallRevocation(ctx context.Context, job callRevocation, cause error) {
	store := s.revocationStore()
	availableAt := time.Now().Add(callRevocationRetryDelay(job.Attempts))
	code := safeCallErrorCode(cause)
	if job.Attempts+1 >= maxCallRevocationAttempts && shouldDeadLetterCallRevocation(job.Reason) {
		if err := store.deadLetter(ctx, job, code); err != nil {
			log.Printf("dead-letter call revocation failed id=%d code=%s", job.ID, safeCallErrorCode(err))
			return
		}
		log.Printf("call revocation dead-lettered id=%d reason=%s target=%d attempts=%d code=%s", job.ID, job.Reason, job.TargetUserID, job.Attempts+1, code)
		return
	}
	if err := store.retry(ctx, job, availableAt, code); err != nil {
		log.Printf("schedule call revocation retry failed id=%d code=%s", job.ID, safeCallErrorCode(err))
	}
	log.Printf("call revocation failed id=%d reason=%s target=%d code=%s", job.ID, job.Reason, job.TargetUserID, code)
}

func callRevocationRetryDelay(attempts int) time.Duration {
	shift := attempts - 1
	if shift < 0 {
		shift = 0
	}
	if shift > 8 {
		shift = 8
	}
	return time.Duration(1<<shift) * time.Second
}

func shouldDeadLetterCallRevocation(reason string) bool {
	// Valid revocation jobs retry forever; dropping one can leave media active.
	// Dead-letter only malformed reasons, which the database check normally rejects.
	switch reason {
	case "block", "member_removed", "participant_left", "call_finished":
		return false
	default:
		return true
	}
}

func (s *server) deferCallRevocation(ctx context.Context, job callRevocation, retryAt, startedAt time.Time) {
	if err := s.revocationStore().deferUntil(ctx, job, retryAt, startedAt); err != nil {
		log.Printf("defer call revocation failed id=%d code=%s", job.ID, safeCallErrorCode(err))
	}
}

func callRevocationPollAt(job callRevocation, now time.Time) (time.Time, bool) {
	startedAt := callRevocationWindowStart(job, now)
	safeAt := startedAt.Add(callRevocationTokenWindow + callRevocationSafetyWindow)
	if !now.Before(safeAt) {
		return time.Time{}, false
	}
	next := now.Add(callRevocationPollInterval)
	if next.After(safeAt) {
		next = safeAt
	}
	return next, true
}

func callRevocationWindowStart(job callRevocation, now time.Time) time.Time {
	if !job.RevocationWindowStartedAt.Valid || now.Sub(job.AvailableAt) > callRevocationScheduleDelayTolerance {
		return now
	}
	return job.RevocationWindowStartedAt.Time
}

func (s *server) processCallRevocation(ctx context.Context, job callRevocation) (bool, error) {
	switch job.Reason {
	case "block":
		return s.revokeBlockedParticipant(ctx, job)
	case "member_removed":
		return s.revokeRemovedMember(ctx, job)
	case "participant_left":
		return s.revokeLeftParticipant(ctx, job)
	case "call_finished":
		return s.cleanupFinishedCall(ctx, job)
	default:
		return false, fmt.Errorf("unknown call revocation reason %q", job.Reason)
	}
}

func (s *server) revokeBlockedParticipant(ctx context.Context, job callRevocation) (bool, error) {
	calls, err := s.revocationStore().blockedCalls(ctx, job)
	if err != nil {
		return false, err
	}
	for _, call := range calls {
		if call.ConversationType == "direct" {
			if call.Status == "ringing" || call.Status == "active" {
				if err := s.revokeCallParticipant(ctx, call.callSession, job.TargetUserID); err != nil {
					return false, err
				}
				changed, err := s.finishCall(ctx, &call.callSession, "ended")
				if err != nil {
					return false, err
				}
				if changed {
					s.afterCallFinished(ctx, call.callSession)
				}
			} else if err := s.revokeCallParticipant(ctx, call.callSession, job.TargetUserID); err != nil {
				return false, err
			} else if err := s.ensureCallFinishedJob(ctx, call.callSession); err != nil {
				return false, err
			}
			continue
		}
		if call.Status == "ended" || call.Status == "cancelled" {
			if err := s.ensureCallFinishedJob(ctx, call.callSession); err != nil {
				return false, err
			}
			if err := s.revokeCallParticipant(ctx, call.callSession, job.TargetUserID); err != nil {
				return false, err
			}
			continue
		}
		if err := s.revokeCallParticipant(ctx, call.callSession, job.TargetUserID); err != nil {
			return false, err
		}
	}
	return len(calls) > 0, nil
}

func (s *server) revokeRemovedMember(ctx context.Context, job callRevocation) (bool, error) {
	calls, err := s.revocationStore().removedMemberCalls(ctx, job)
	if err != nil {
		return false, err
	}
	for _, call := range calls {
		if call.Status == "ended" || call.Status == "cancelled" {
			if err := s.ensureCallFinishedJob(ctx, call); err != nil {
				return false, err
			}
			if err := s.revokeCallParticipant(ctx, call, job.TargetUserID); err != nil {
				return false, err
			}
			continue
		}
		if err := s.revokeCallParticipant(ctx, call, job.TargetUserID); err != nil {
			return false, err
		}
	}
	return len(calls) > 0, nil
}

func (s *server) revokeLeftParticipant(ctx context.Context, job callRevocation) (bool, error) {
	call, found, err := s.revocationStore().leftParticipantCall(ctx, job)
	if err != nil || !found {
		return false, err
	}
	if err := s.revokeCallParticipant(ctx, call, job.TargetUserID); err != nil {
		return false, err
	}
	return true, nil
}

func (s *server) cleanupFinishedCall(ctx context.Context, job callRevocation) (bool, error) {
	call, users, found, err := s.revocationStore().finishedCall(ctx, job)
	if err != nil || !found {
		return false, err
	}
	for _, userID := range users {
		if err := s.revokeCallParticipant(ctx, call, userID); err != nil {
			return false, err
		}
	}
	if err := s.deleteLiveKitRoom(ctx, call.RoomName); err != nil {
		return false, err
	}
	return true, nil
}

func (s *server) revokeCallParticipant(ctx context.Context, call callSession, userID int64) error {
	kickCtx, cancel := context.WithTimeout(ctx, 5*time.Second)
	defer cancel()
	if err := s.removeLiveKitParticipantAt(kickCtx, call.RoomName, userID); err != nil {
		return err
	}
	if err := s.cleanupCallCrypto(ctx, call.ID, []int64{userID}); err != nil {
		return err
	}
	if err := s.revokeCallTranslationConsent(ctx, call.ID, userID); err != nil {
		return err
	}
	changed, err := s.revocationStore().markParticipantRevoked(ctx, call.ID, userID)
	if err != nil {
		return err
	}
	if changed {
		s.publishCallEvent(ctx, s.callUserIDs(ctx, call.ID), "call.updated", call)
	}
	return nil
}

func revokeParticipantBeforeRoomDelete(ctx context.Context, call callSession, userID int64,
	revoke func(context.Context, callSession, int64) error,
	deleteRoom func(context.Context, string) error,
) error {
	if err := revoke(ctx, call, userID); err != nil {
		return err
	}
	return deleteRoom(ctx, call.RoomName)
}

func removeLiveKitParticipantAndRevoke(ctx context.Context, service liveKitRoomParticipantService, roomName string, userID int64) error {
	request := &livekit.RoomParticipantIdentity{
		Room:     roomName,
		Identity: participantIdentity(userID),
	}
	// The pinned protocol package lacks the generated field; encode wire field 3 for token revocation.
	unknown := protowire.AppendTag(nil, 3, protowire.VarintType)
	unknown = protowire.AppendVarint(unknown, uint64(time.Now().Unix()))
	request.ProtoReflect().SetUnknown(unknown)
	_, err := service.RemoveParticipant(ctx, request)
	if err != nil && !isTwirpNotFound(err) {
		return err
	}
	return nil
}

func isTwirpNotFound(err error) bool {
	var rpcErr twirp.Error
	return errors.As(err, &rpcErr) && rpcErr.Code() == twirp.NotFound
}

func safeCallErrorCode(err error) string {
	if err == nil {
		return "unknown"
	}
	var rpcErr twirp.Error
	if errors.As(err, &rpcErr) {
		return string(rpcErr.Code())
	}
	var postgresErr *pgconn.PgError
	if errors.As(err, &postgresErr) {
		return postgresErr.Code
	}
	if errors.Is(err, context.DeadlineExceeded) {
		return "deadline_exceeded"
	}
	if errors.Is(err, context.Canceled) {
		return "canceled"
	}
	var networkErr net.Error
	if errors.As(err, &networkErr) {
		return "network_error"
	}
	return "internal"
}

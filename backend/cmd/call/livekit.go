package main

import (
	"context"
	"errors"
	"fmt"
	"net/http"
	"strings"
	"time"

	"github.com/livekit/protocol/auth"
	lk "github.com/livekit/protocol/livekit"
)

type bearerTransport struct {
	base  http.RoundTripper
	token string
}

func (t bearerTransport) RoundTrip(req *http.Request) (*http.Response, error) {
	clone := req.Clone(req.Context())
	clone.Header = req.Header.Clone()
	clone.Header.Set("Authorization", "Bearer "+t.token)
	return t.base.RoundTrip(clone)
}

func (s *server) liveKitConfigured() bool {
	return strings.HasPrefix(s.liveKitURL, "wss://") && s.liveKitAPIKey != "" && len(s.liveKitAPISecret) >= 16
}

func (s *server) liveKitJoinToken(roomName, identity string) (string, error) {
	if !s.liveKitConfigured() {
		return "", errors.New("livekit is not configured")
	}
	canPublish, canSubscribe, canPublishData := true, true, true
	grant := &auth.VideoGrant{RoomJoin: true, Room: roomName, CanPublish: &canPublish, CanSubscribe: &canSubscribe, CanPublishData: &canPublishData}
	return auth.NewAccessToken(s.liveKitAPIKey, s.liveKitAPISecret).
		SetVideoGrant(grant).SetRoomConfig(&lk.RoomConfiguration{Name: roomName, MaxParticipants: maxCallParticipants}).
		SetIdentity(identity).SetValidFor(liveKitTokenTTL).ToJWT()
}

func (s *server) liveKitParticipantRemovalToken(roomName string) (string, error) {
	return auth.NewAccessToken(s.liveKitAPIKey, s.liveKitAPISecret).
		SetVideoGrant(&auth.VideoGrant{RoomAdmin: true, Room: roomName}).
		SetValidFor(time.Minute).ToJWT()
}

func (s *server) removeLiveKitParticipant(ctx context.Context, roomName string, userID int64) error {
	return s.removeLiveKitParticipantAt(ctx, roomName, userID)
}

func (s *server) removeLiveKitParticipantAt(ctx context.Context, roomName string, userID int64) error {
	if !s.liveKitConfigured() || roomName == "" {
		return nil
	}
	token, err := s.liveKitParticipantRemovalToken(roomName)
	if err != nil {
		return err
	}
	baseURL := "https://" + strings.TrimPrefix(s.liveKitURL, "wss://")
	client := &http.Client{Timeout: 5 * time.Second, Transport: bearerTransport{base: http.DefaultTransport, token: token}}
	service := lk.NewRoomServiceProtobufClient(baseURL, client)
	return removeLiveKitParticipantAndRevoke(ctx, service, roomName, userID)
}

func (s *server) deleteLiveKitRoom(ctx context.Context, roomName string) error {
	if !s.liveKitConfigured() || roomName == "" {
		return nil
	}
	token, err := auth.NewAccessToken(s.liveKitAPIKey, s.liveKitAPISecret).
		SetVideoGrant(&auth.VideoGrant{RoomCreate: true, RoomList: true}).SetValidFor(time.Minute).ToJWT()
	if err != nil {
		return err
	}
	baseURL := "https://" + strings.TrimPrefix(s.liveKitURL, "wss://")
	client := &http.Client{Timeout: 5 * time.Second, Transport: bearerTransport{base: http.DefaultTransport, token: token}}
	service := lk.NewRoomServiceProtobufClient(baseURL, client)
	rooms, err := service.ListRooms(ctx, &lk.ListRoomsRequest{Names: []string{roomName}})
	if err != nil {
		return err
	}
	if rooms == nil {
		return errors.New("livekit returned no room list")
	}
	for _, room := range rooms.Rooms {
		if room.Name == roomName {
			_, err = service.DeleteRoom(ctx, &lk.DeleteRoomRequest{Room: roomName})
			return err
		}
	}
	return nil
}

func participantIdentity(userID int64) string { return fmt.Sprintf("u_%d", userID) }

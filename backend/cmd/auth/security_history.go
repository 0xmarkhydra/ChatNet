package main

import (
	"context"
	"fmt"
	"log"
	"math"
	"net/http"
	"strconv"
	"time"

	"chatnet/internal/authx"
	"chatnet/internal/httpx"
	"chatnet/internal/mailer"
	"chatnet/internal/onesignalx"
	"chatnet/internal/redisx"
	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgconn"
)

type securityEvent struct {
	ID          int64     `json:"id"`
	Kind        string    `json:"kind"`
	Browser     string    `json:"browser"`
	DeviceType  string    `json:"deviceType"`
	NetworkHint string    `json:"networkHint"`
	NewDevice   bool      `json:"newDevice"`
	Attempts    int       `json:"attempts"`
	CreatedAt   time.Time `json:"createdAt"`
}

// Only the already-sanitized QR browser/OS and masked network prefix reach
// the history; raw user-agent strings, IP addresses and credentials do not.
func (s *server) requestSecurityInfo(r *http.Request) qrDevice {
	_, v := qrClientInfo(r.UserAgent(), clientIP(r, s.trustedProxies))
	return v
}

type securityExecutor interface {
	Exec(context.Context, string, ...any) (pgconn.CommandTag, error)
}

func recordSecurityAction(ctx context.Context, tx securityExecutor, userID int64, kind string, v qrDevice) error {
	_, err := tx.Exec(ctx, `INSERT INTO account_security_events(user_id,kind,browser,device_type,network_hint) VALUES($1,$2,$3,$4,$5)`, userID, kind, v.Browser, v.OS, v.NetworkHint)
	return err
}

func recordSecurityFailure(ctx context.Context, tx securityExecutor, userID int64, v qrDevice) error {
	// Per account and coarse observed device, accumulate failed attempts in
	// a ten-minute bucket so repeated invalid credentials cannot flood rows.
	_, err := tx.Exec(ctx, `INSERT INTO account_security_events(user_id,kind,browser,device_type,network_hint,created_at)
 VALUES($1,'login_failed',$2,$3,$4,$5)
 ON CONFLICT(user_id,browser,device_type,network_hint,created_at) WHERE kind='login_failed'
 DO UPDATE SET attempts=account_security_events.attempts+1`, userID, v.Browser, v.OS, v.NetworkHint, time.Now().UTC().Truncate(10*time.Minute))
	return err
}

// Called inside the existing per-user login transaction/lock, before issuing
// the session. Coarse device profiles are signals, not hardware identifiers.
func recordSecurityLogin(ctx context.Context, tx pgx.Tx, userID int64, kind string, v qrDevice) (int64, bool, error) {
	var prior, known bool
	err := tx.QueryRow(ctx, `SELECT EXISTS(SELECT 1 FROM account_security_events WHERE user_id=$1 AND kind IN ('login','qr_login')),
 EXISTS(SELECT 1 FROM account_security_events WHERE user_id=$1 AND kind IN ('login','qr_login') AND created_at>NOW()-INTERVAL '90 days' AND browser=$2 AND device_type=$3 AND network_hint=$4)`, userID, v.Browser, v.OS, v.NetworkHint).Scan(&prior, &known)
	if err != nil {
		return 0, false, err
	}
	if !prior {
		// On upgrade, active pre-history sessions establish only a coarse legacy
		// baseline; their network is not available. Never infer a location.
		rows, e := tx.Query(ctx, "SELECT user_agent FROM auth_sessions WHERE user_id=$1 AND expires_at>NOW()", userID)
		if e != nil {
			return 0, false, e
		}
		for rows.Next() {
			var agent string
			if e = rows.Scan(&agent); e != nil {
				rows.Close()
				return 0, false, e
			}
			prior = true
			_, old := qrClientInfo(agent, "")
			if old.Browser == v.Browser && old.OS == v.OS {
				known = true
			}
		}
		e = rows.Err()
		rows.Close()
		if e != nil {
			return 0, false, e
		}
	}
	if !prior {
		// Once retention may have removed every login event, account age is
		// enough to require an alert for an otherwise unknown device.
		if err = tx.QueryRow(ctx, "SELECT created_at < NOW()-INTERVAL '90 days' FROM users WHERE id=$1", userID).Scan(&prior); err != nil {
			return 0, false, err
		}
	}
	newDevice := prior && !known
	var id int64
	err = tx.QueryRow(ctx, `INSERT INTO account_security_events(user_id,kind,browser,device_type,network_hint,new_device)
 VALUES($1,$2,$3,$4,$5,$6) RETURNING id`, userID, kind, v.Browser, v.OS, v.NetworkHint, newDevice).Scan(&id)
	return id, newDevice, err
}

func (s *server) notifyNewSecurityDevice(u user, eventID int64) {
	// State and history are committed before alerting. Neither provider failure
	// nor a slow provider may invalidate successful login credentials.
	if s.redis != nil {
		ctx, cancel := context.WithTimeout(context.Background(), 2*time.Second)
		if err := redisx.PublishRealtime(ctx, s.redis, u.ID, `{"type":"security.login","newDevice":true}`); err != nil {
			log.Print("security login realtime notification failed")
		}
		cancel()
	}
	if s.push.Configured() {
		ctx, cancel := context.WithTimeout(context.Background(), 8*time.Second)
		if err := s.push.SendForUsers(ctx, s.db, []int64{u.ID}, onesignalx.SecurityActivity, onesignalx.Notification{Title: "ChatNet", MessageKey: "security.new_device", Data: map[string]any{"type": "security.login"}}); err != nil {
			log.Print("security login push failed")
		}
		cancel()
	}
	if client, err := mailer.New(s.resendKey, s.emailFrom, s.resendBase); err == nil {
		ctx, cancel := context.WithTimeout(context.Background(), 8*time.Second)
		if err = client.Send(ctx, mailer.Message{To: u.Email, Subject: "New sign-in to ChatNet", Text: "A sign-in with a new browser, device type or network was detected. If this was not you, review your account sessions and change your password."}, fmt.Sprintf("security-login-%d", eventID)); err != nil {
			log.Print("security login email failed")
		}
		cancel()
	} else {
		log.Print("security login email unavailable")
	}
}

func (s *server) securityHistory(w http.ResponseWriter, r *http.Request) {
	claims, _ := authx.ClaimsFromContext(r.Context())
	w.Header().Set("Cache-Control", "no-store")
	before := int64(math.MaxInt64)
	limit := 30
	var err error
	if r.URL.Query().Has("before") {
		before, err = strconv.ParseInt(r.URL.Query().Get("before"), 10, 64)
		if err != nil || before < 1 {
			httpx.Error(w, 400, "invalid before cursor")
			return
		}
	}
	if r.URL.Query().Has("limit") {
		limit, err = strconv.Atoi(r.URL.Query().Get("limit"))
		if err != nil || limit < 1 || limit > 100 {
			httpx.Error(w, 400, "invalid limit")
			return
		}
	}
	rows, err := s.db.Query(r.Context(), `SELECT id,kind,browser,device_type,network_hint,new_device,attempts,created_at FROM account_security_events
 WHERE user_id=$1 AND id<$2 AND created_at>NOW()-INTERVAL '90 days' ORDER BY id DESC LIMIT $3`, claims.UserID, before, limit+1)
	if err != nil {
		httpx.Error(w, 503, "cannot load security history")
		return
	}
	defer rows.Close()
	events := []securityEvent{}
	for rows.Next() {
		var v securityEvent
		if err = rows.Scan(&v.ID, &v.Kind, &v.Browser, &v.DeviceType, &v.NetworkHint, &v.NewDevice, &v.Attempts, &v.CreatedAt); err != nil {
			httpx.Error(w, 503, "cannot load security history")
			return
		}
		events = append(events, v)
	}
	if rows.Err() != nil {
		httpx.Error(w, 503, "cannot load security history")
		return
	}
	var next *int64
	if len(events) > limit {
		events = events[:limit]
		next = &events[len(events)-1].ID
	}
	httpx.JSON(w, 200, map[string]any{"events": events, "nextBefore": next})
}

func (s *server) expireSecurityHistory(ctx context.Context) error {
	_, err := s.db.Exec(ctx, "DELETE FROM account_security_events WHERE created_at<=NOW()-INTERVAL '90 days'")
	return err
}
func (s *server) runSecurityHistoryCleanup(ctx context.Context) {
	ticker := time.NewTicker(time.Hour)
	defer ticker.Stop()
	for {
		if ctx.Err() != nil {
			return
		}
		work, cancel := context.WithTimeout(ctx, 30*time.Second)
		if err := s.expireSecurityHistory(work); err != nil && ctx.Err() == nil {
			log.Print("security history cleanup failed")
		}
		cancel()
		select {
		case <-ctx.Done():
			return
		case <-ticker.C:
		}
	}
}

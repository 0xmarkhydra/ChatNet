package main

import (
	"context"
	"crypto/sha256"
	"encoding/hex"
	"encoding/json"
	"errors"
	"io"
	"net/http"
	"net/netip"
	"strconv"
	"strings"
	"time"
	"unicode"

	"chatnet/internal/authx"
	"chatnet/internal/httpx"
	"github.com/jackc/pgx/v5"
	"github.com/redis/go-redis/v9"
)

const qrLoginTTL = 2 * time.Minute

func qrDigest(domain, value string) string {
	h := sha256.Sum256([]byte("chatnet-qr-login-v1:" + domain + "\x00" + value))
	return hex.EncodeToString(h[:])
}
func qrKey(code string) string      { return "chatnet:auth:qr:" + qrDigest("code", code) }
func validQRToken(code string) bool { return len(code) == 43 && tokenRE.MatchString(code) }

type qrDevice struct {
	Browser     string    `json:"browser"`
	OS          string    `json:"os"`
	Region      *string   `json:"region"`
	NetworkHint string    `json:"networkHint"`
	ExpiresAt   time.Time `json:"expiresAt"`
}

func qrClientInfo(agent, ip string) (string, qrDevice) {
	agent = strings.Map(func(r rune) rune {
		if unicode.IsControl(r) {
			return -1
		}
		return r
	}, strings.ToValidUTF8(agent, ""))
	runes := []rune(agent)
	if len(runes) > 180 {
		agent = string(runes[:180])
	}
	v := qrDevice{Browser: "Unknown", OS: "Unknown"}
	ua := strings.ToLower(agent)
	switch {
	case strings.Contains(ua, "edg/") || strings.Contains(ua, "edgios") || strings.Contains(ua, "edga"):
		v.Browser = "Edge"
	case strings.Contains(ua, "opr/") || strings.Contains(ua, "opera"):
		v.Browser = "Opera"
	case strings.Contains(ua, "firefox") || strings.Contains(ua, "fxios"):
		v.Browser = "Firefox"
	case strings.Contains(ua, "chrome") || strings.Contains(ua, "crios"):
		v.Browser = "Chrome"
	case strings.Contains(ua, "safari"):
		v.Browser = "Safari"
	}
	switch {
	case strings.Contains(ua, "iphone") || strings.Contains(ua, "ipad") || strings.Contains(ua, "ipod"):
		v.OS = "iOS"
	case strings.Contains(ua, "android"):
		v.OS = "Android"
	case strings.Contains(ua, "windows"):
		v.OS = "Windows"
	case strings.Contains(ua, "mac os") || strings.Contains(ua, "macintosh"):
		v.OS = "macOS"
	case strings.Contains(ua, "linux"):
		v.OS = "Linux"
	}
	// No network geolocation service is configured. Never invent a geographic
	// region. A masked network prefix helps the authorizer recognize the request.
	if a, e := netip.ParseAddr(ip); e == nil {
		a = a.Unmap()
		bits := 48
		if a.Is4() {
			bits = 24
		}
		v.NetworkHint = netip.PrefixFrom(a, bits).Masked().String()
	}
	return agent, v
}

var createQR = redis.NewScript(`
 if redis.call('EXISTS',KEYS[1])==1 then return 0 end
 redis.call('HSET',KEYS[1],'web',ARGV[1],'state','pending','agent',ARGV[2],
 'browser',ARGV[3],'os',ARGV[4],'network',ARGV[5],'expires',ARGV[6])
 redis.call('PEXPIRE',KEYS[1],ARGV[7]);return 1
`)
var scanQR = redis.NewScript(`
 local state=redis.call('HGET',KEYS[1],'state')
 if not state then return {'missing'} end
 if state=='pending' then
  redis.call('HSET',KEYS[1],'state','scanned','user',ARGV[1],'sid',ARGV[2])
 elseif state~='scanned' or redis.call('HGET',KEYS[1],'user')~=ARGV[1] or redis.call('HGET',KEYS[1],'sid')~=ARGV[2] then
  return {'conflict'}
 end
 return {'scanned',redis.call('HGET',KEYS[1],'browser'),redis.call('HGET',KEYS[1],'os'),redis.call('HGET',KEYS[1],'network'),redis.call('HGET',KEYS[1],'expires')}
`)
var decideQR = redis.NewScript(`
 local state=redis.call('HGET',KEYS[1],'state')
 if not state then return 'missing' end
 if state~='scanned' or redis.call('HGET',KEYS[1],'user')~=ARGV[1] or redis.call('HGET',KEYS[1],'sid')~=ARGV[2] then return 'conflict' end
 redis.call('HSET',KEYS[1],'state',ARGV[3])
 if ARGV[3]=='denied' then redis.call('HDEL',KEYS[1],'user','sid') end
 return ARGV[3]
`)
var pollQR = redis.NewScript(`
 local state=redis.call('HGET',KEYS[1],'state')
 if not state or redis.call('HGET',KEYS[1],'web')~=ARGV[1] then return {'missing'} end
 if state~='approved' then return {state} end
 local user=redis.call('HGET',KEYS[1],'user')
 local sid=redis.call('HGET',KEYS[1],'sid')
 local agent=redis.call('HGET',KEYS[1],'agent')
 local expires=redis.call('HGET',KEYS[1],'expires')
 redis.call('HSET',KEYS[1],'state','consumed')
 redis.call('HDEL',KEYS[1],'user','sid','agent')
 return {'approved',user,sid,agent,expires}
`)

func (s *server) registerQRLogin(mux *http.ServeMux) {
	mux.HandleFunc("POST /api/auth/qr/start", s.qrStart)
	mux.HandleFunc("POST /api/auth/qr/poll", s.qrPoll)
	mux.Handle("POST /api/auth/qr/scan", authx.CachedSessionMiddleware(s.jwtSecret, s.db, s.redis, http.HandlerFunc(s.qrScan)))
	mux.Handle("POST /api/auth/qr/decision", authx.CachedSessionMiddleware(s.jwtSecret, s.db, s.redis, http.HandlerFunc(s.qrDecision)))
}
func qrUnavailable(w http.ResponseWriter) { httpx.Error(w, 503, "QR login unavailable") }
func qrMissing(w http.ResponseWriter)     { httpx.Error(w, 404, "QR code unavailable") }
func readQRBody(w http.ResponseWriter, r *http.Request, dst any) bool {
	w.Header().Set("Cache-Control", "no-store")
	d := json.NewDecoder(http.MaxBytesReader(w, r.Body, 2048))
	d.DisallowUnknownFields()
	if d.Decode(dst) != nil || d.Decode(new(any)) != io.EOF {
		httpx.Error(w, 400, "invalid QR request")
		return false
	}
	return true
}
func qrStrings(r *redis.Cmd, n int) ([]string, bool) {
	parts, e := r.Slice()
	if e != nil || len(parts) < n {
		return nil, false
	}
	out := make([]string, len(parts))
	for i, p := range parts {
		v, ok := p.(string)
		if !ok {
			return nil, false
		}
		out[i] = v
	}
	return out, true
}
func (s *server) qrStart(w http.ResponseWriter, r *http.Request) {
	w.Header().Set("Cache-Control", "no-store")
	if s.redis == nil {
		qrUnavailable(w)
		return
	}
	ip := clientIP(r, s.trustedProxies)
	if !s.allow(w, r, "qr-start-ip", ip, 20, qrLoginTTL) {
		return
	}
	code, e := randomURL(32)
	if e != nil {
		qrUnavailable(w)
		return
	}
	web, e := randomURL(32)
	if e != nil {
		qrUnavailable(w)
		return
	}
	agent, device := qrClientInfo(r.UserAgent(), ip)
	expires := time.Now().UTC().Add(qrLoginTTL)
	n, e := createQR.Run(r.Context(), s.redis, []string{qrKey(code)}, qrDigest("web", web), agent, device.Browser, device.OS, device.NetworkHint, expires.UnixMilli(), qrLoginTTL.Milliseconds()).Int()
	if e != nil || n != 1 {
		qrUnavailable(w)
		return
	}
	httpx.JSON(w, 201, map[string]any{"qrCode": code, "webSecret": web, "expiresAt": expires, "expiresInSeconds": 120})
}
func (s *server) qrScan(w http.ResponseWriter, r *http.Request) {
	var in struct {
		QRCode string `json:"qrCode"`
	}
	if !readQRBody(w, r, &in) {
		return
	}
	if !validQRToken(in.QRCode) {
		httpx.Error(w, 400, "invalid QR code")
		return
	}
	if s.redis == nil {
		qrUnavailable(w)
		return
	}
	c, _ := authx.ClaimsFromContext(r.Context())
	if !s.allow(w, r, "qr-scan-user", strconv.FormatInt(c.UserID, 10), 40, qrLoginTTL) {
		return
	}
	active, e := authx.SessionActive(r.Context(), s.db, c)
	if e != nil {
		qrUnavailable(w)
		return
	}
	if !active {
		httpx.Error(w, 401, "session expired")
		return
	}
	result, ok := qrStrings(scanQR.Run(r.Context(), s.redis, []string{qrKey(in.QRCode)}, strconv.FormatInt(c.UserID, 10), c.SessionID), 1)
	if !ok {
		qrUnavailable(w)
		return
	}
	if result[0] == "missing" {
		qrMissing(w)
		return
	}
	if result[0] == "conflict" {
		httpx.Error(w, 409, "QR code already scanned or used")
		return
	}
	if result[0] != "scanned" || len(result) != 5 {
		qrUnavailable(w)
		return
	}
	expiry, e := strconv.ParseInt(result[4], 10, 64)
	if e != nil {
		qrUnavailable(w)
		return
	}
	httpx.JSON(w, 200, qrDevice{Browser: result[1], OS: result[2], NetworkHint: result[3], ExpiresAt: time.UnixMilli(expiry).UTC()})
}
func qrLockSession(ctx context.Context, tx pgx.Tx, id int64, sid string) error {
	if !sessionIDPattern.MatchString(sid) {
		return pgx.ErrNoRows
	}
	var active bool
	return tx.QueryRow(ctx, "SELECT true FROM auth_sessions WHERE user_id=$1 AND session_id=$2::uuid AND expires_at>NOW() FOR KEY SHARE", id, sid).Scan(&active)
}
func (s *server) qrDecision(w http.ResponseWriter, r *http.Request) {
	var in struct {
		QRCode string `json:"qrCode"`
		Allow  *bool  `json:"allow"`
	}
	if !readQRBody(w, r, &in) {
		return
	}
	if !validQRToken(in.QRCode) || in.Allow == nil {
		httpx.Error(w, 400, "invalid QR decision")
		return
	}
	if s.redis == nil {
		qrUnavailable(w)
		return
	}
	c, _ := authx.ClaimsFromContext(r.Context())
	if !s.allow(w, r, "qr-decision-user", strconv.FormatInt(c.UserID, 10), 40, qrLoginTTL) {
		return
	}
	ctx := r.Context()
	tx, e := s.db.Begin(ctx)
	if e != nil {
		qrUnavailable(w)
		return
	}
	defer tx.Rollback(ctx)
	if e = qrLockSession(ctx, tx, c.UserID, c.SessionID); e != nil {
		if errors.Is(e, pgx.ErrNoRows) {
			httpx.Error(w, 401, "session expired")
		} else {
			qrUnavailable(w)
		}
		return
	}
	decision := "denied"
	if *in.Allow {
		decision = "approved"
	}
	status, e := decideQR.Run(ctx, s.redis, []string{qrKey(in.QRCode)}, strconv.FormatInt(c.UserID, 10), c.SessionID, decision).Text()
	if e != nil {
		qrUnavailable(w)
		return
	}
	if status == "missing" {
		qrMissing(w)
		return
	}
	if status == "conflict" {
		httpx.Error(w, 409, "QR code not available for this session")
		return
	}
	if status != decision || tx.Commit(ctx) != nil {
		qrUnavailable(w)
		return
	}
	httpx.JSON(w, 200, map[string]string{"status": status})
}
func (s *server) qrPoll(w http.ResponseWriter, r *http.Request) {
	var in struct {
		QRCode    string `json:"qrCode"`
		WebSecret string `json:"webSecret"`
	}
	if !readQRBody(w, r, &in) {
		return
	}
	if !validQRToken(in.QRCode) || !validQRToken(in.WebSecret) {
		httpx.Error(w, 400, "invalid QR credentials")
		return
	}
	if s.redis == nil {
		qrUnavailable(w)
		return
	}
	if !s.allow(w, r, "qr-poll-ip", clientIP(r, s.trustedProxies), 240, qrLoginTTL) {
		return
	}
	result, ok := qrStrings(pollQR.Run(r.Context(), s.redis, []string{qrKey(in.QRCode)}, qrDigest("web", in.WebSecret)), 1)
	if !ok {
		qrUnavailable(w)
		return
	}
	switch result[0] {
	case "missing":
		qrMissing(w)
		return
	case "pending", "scanned", "denied":
		httpx.JSON(w, 200, map[string]string{"status": result[0]})
		return
	case "consumed":
		httpx.Error(w, 409, "QR code already used")
		return
	case "approved":
	default:
		qrUnavailable(w)
		return
	}
	if len(result) != 5 {
		qrUnavailable(w)
		return
	}
	id, e := strconv.ParseInt(result[1], 10, 64)
	if e != nil || id <= 0 {
		qrUnavailable(w)
		return
	}
	expiry, e := strconv.ParseInt(result[4], 10, 64)
	if e != nil {
		qrUnavailable(w)
		return
	}
	ctx, cancel := context.WithDeadline(r.Context(), time.UnixMilli(expiry))
	defer cancel()
	if ctx.Err() != nil {
		qrMissing(w)
		return
	}
	tx, e := s.db.Begin(ctx)
	if e != nil {
		qrUnavailable(w)
		return
	}
	defer tx.Rollback(ctx)
	// Keep the same user/session lock ordering as password and 2FA changes.
	// Recheck the approving phone after Redis has consumed the one-time QR.
	u, _, e := lockTwoFactorUser(ctx, tx, id)
	if e != nil {
		if errors.Is(e, pgx.ErrNoRows) {
			qrMissing(w)
		} else {
			qrUnavailable(w)
		}
		return
	}
	if e = qrLockSession(ctx, tx, id, result[2]); e != nil {
		if errors.Is(e, pgx.ErrNoRows) {
			httpx.Error(w, 401, "approving session expired")
		} else {
			qrUnavailable(w)
		}
		return
	}
	_, device := qrClientInfo(result[3], clientIP(r, s.trustedProxies))
	eventID, newDevice, e := recordSecurityLogin(ctx, tx, u.ID, "qr_login", device)
	if e != nil {
		qrUnavailable(w)
		return
	}
	session, e := s.issueSession(ctx, tx, u, result[3])
	if e != nil || tx.Commit(ctx) != nil {
		qrUnavailable(w)
		return
	}
	session["status"] = "approved"
	httpx.JSON(w, 200, session)
	if newDevice {
		go s.notifyNewSecurityDevice(u, eventID)
	}
}

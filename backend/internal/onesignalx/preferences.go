package onesignalx

import (
	"context"
	"errors"
	"time"
	_ "time/tzdata"

	"github.com/jackc/pgx/v5/pgxpool"
)

type QuietHours struct {
	Enabled  bool   `json:"enabled"`
	Start    string `json:"start"`
	End      string `json:"end"`
	TimeZone string `json:"timeZone"`
}
type Preferences struct {
	DirectMessages bool       `json:"directMessages"`
	GroupMessages  bool       `json:"groupMessages"`
	Calls          bool       `json:"calls"`
	FriendRequests bool       `json:"friendRequests"`
	PostActivity   bool       `json:"postActivity"`
	TravelActivity bool       `json:"travelActivity"`
	OrderActivity  bool       `json:"orderActivity"`
	ShowPreview    bool       `json:"showPreview"`
	QuietHours     QuietHours `json:"quietHours"`
}

func DefaultPreferences() Preferences {
	return Preferences{DirectMessages: true, GroupMessages: true, Calls: true, FriendRequests: true, PostActivity: true, TravelActivity: true, OrderActivity: true, ShowPreview: true, QuietHours: QuietHours{false, "22:00", "07:00", "Asia/Ho_Chi_Minh"}}
}

func (q QuietHours) location() (*time.Location, error) {
	if q.TimeZone == "" || q.TimeZone == "Local" {
		return nil, errors.New("invalid timezone")
	}
	for _, v := range []string{q.Start, q.End} {
		t, err := time.Parse("15:04", v)
		if err != nil || t.Format("15:04") != v {
			return nil, errors.New("invalid quiet hours")
		}
	}
	return time.LoadLocation(q.TimeZone)
}
func (p Preferences) Valid() bool { _, err := p.QuietHours.location(); return err == nil }

type Category string

const (
	DirectMessages   Category = "directMessages"
	GroupMessages    Category = "groupMessages"
	Calls            Category = "calls"
	FriendRequests   Category = "friendRequests"
	PostActivity     Category = "postActivity"
	TravelActivity   Category = "travelActivity"
	OrderActivity    Category = "orderActivity"
	SecurityActivity Category = "securityActivity"
)

func (p Preferences) allows(c Category, now time.Time) bool {
	var enabled bool
	switch c {
	case DirectMessages:
		enabled = p.DirectMessages
	case GroupMessages:
		enabled = p.GroupMessages
	case Calls:
		return p.Calls
	case FriendRequests:
		enabled = p.FriendRequests
	case PostActivity:
		enabled = p.PostActivity
	case TravelActivity:
		enabled = p.TravelActivity
	case OrderActivity:
		enabled = p.OrderActivity
	case SecurityActivity:
		// Account security warnings must not be discarded during quiet hours.
		return true
	default:
		return false
	}
	if !enabled {
		return false
	}
	q := p.QuietHours
	if !q.Enabled {
		return true
	}
	zone, err := q.location()
	if err != nil {
		return false
	}
	local := now.In(zone).Format("15:04")
	if q.Start <= q.End {
		return !(local >= q.Start && local < q.End)
	}
	return !(local >= q.Start || local < q.End)
}

const preferenceColumns = `COALESCE(np.direct_messages,TRUE),COALESCE(np.group_messages,TRUE),COALESCE(np.calls,TRUE),
 COALESCE(np.friend_requests,TRUE),COALESCE(np.post_activity,TRUE),COALESCE(np.travel_activity,TRUE),COALESCE(np.order_activity,TRUE),COALESCE(np.show_preview,TRUE),
 COALESCE(np.quiet_enabled,FALSE),COALESCE(np.quiet_start,'22:00'),COALESCE(np.quiet_end,'07:00'),COALESCE(np.time_zone,'Asia/Ho_Chi_Minh')`

func (p *Preferences) columns() []any {
	return []any{&p.DirectMessages, &p.GroupMessages, &p.Calls, &p.FriendRequests, &p.PostActivity, &p.TravelActivity, &p.OrderActivity, &p.ShowPreview,
		&p.QuietHours.Enabled, &p.QuietHours.Start, &p.QuietHours.End, &p.QuietHours.TimeZone}
}

func LoadPreferences(ctx context.Context, db *pgxpool.Pool, userID int64) (Preferences, error) {
	var p Preferences
	err := db.QueryRow(ctx, `SELECT `+preferenceColumns+` FROM users u LEFT JOIN notification_preferences np ON np.user_id=u.id WHERE u.id=$1`, userID).Scan(p.columns()...)
	return p, err
}
func SavePreferences(ctx context.Context, db *pgxpool.Pool, userID int64, p Preferences, travelActivity, orderActivity *bool) (Preferences, error) {
	if !p.Valid() {
		return p, errors.New("invalid quiet hours")
	}
	// Omitted new category preserves the existing choice atomically for old clients.
	err := db.QueryRow(ctx, `INSERT INTO notification_preferences(user_id,direct_messages,group_messages,calls,friend_requests,post_activity,show_preview,quiet_enabled,quiet_start,quiet_end,time_zone,travel_activity,order_activity)
 VALUES($1,$2,$3,$4,$5,$6,$7,$8,$9,$10,$11,COALESCE($12::boolean,TRUE),COALESCE($13::boolean,TRUE))
 ON CONFLICT(user_id) DO UPDATE SET direct_messages=EXCLUDED.direct_messages,group_messages=EXCLUDED.group_messages,calls=EXCLUDED.calls,
 friend_requests=EXCLUDED.friend_requests,post_activity=EXCLUDED.post_activity,show_preview=EXCLUDED.show_preview,
 quiet_enabled=EXCLUDED.quiet_enabled,quiet_start=EXCLUDED.quiet_start,quiet_end=EXCLUDED.quiet_end,time_zone=EXCLUDED.time_zone,
 travel_activity=COALESCE($12::boolean,notification_preferences.travel_activity),order_activity=COALESCE($13::boolean,notification_preferences.order_activity)
 RETURNING travel_activity,order_activity`,
		userID, p.DirectMessages, p.GroupMessages, p.Calls, p.FriendRequests, p.PostActivity, p.ShowPreview, p.QuietHours.Enabled, p.QuietHours.Start, p.QuietHours.End, p.QuietHours.TimeZone, travelActivity, orderActivity).Scan(&p.TravelActivity, &p.OrderActivity)
	return p, err
}

func privateNotification(n Notification) Notification {
	// Keep only existing routing metadata, not sender/group names or text.
	// stageDay stays out: a trip date is itinerary content.
	data := map[string]any{}
	for _, key := range []string{"type", "conversationId", "messageId", "callId", "mediaType", "userId", "activityId", "postId", "orderId", "eventId", "tripId", "tripOwnerId", "notificationSource", "notificationId"} {
		if value, ok := n.Data[key]; ok {
			data[key] = value
		}
	}
	return LocalizeNotification(Notification{Title: "ChatNet", MessageKey: "notification.generic", URL: n.URL, Data: data, Silent: n.Silent}, "en")
}

// SendForUsers applies account-level preferences at delivery time, after the caller's
// group/channel mute logic and independent of realtime or persistent notifications.
func (c *Client) SendForUsers(ctx context.Context, db *pgxpool.Pool, users []int64, category Category, n Notification) error {
	if !c.Configured() || len(users) == 0 {
		return nil
	}
	var conversationID int64
	if category == DirectMessages || category == GroupMessages {
		conversationID, _ = n.Data["conversationId"].(int64)
	}
	rows, err := db.Query(ctx, `SELECT ps.subscription_id::text,cm.locked_at IS NOT NULL,COALESCE(up.app_locale,'auto'),`+preferenceColumns+`
 FROM push_subscriptions ps LEFT JOIN notification_preferences np ON np.user_id=ps.user_id
 LEFT JOIN user_preferences up ON up.user_id=ps.user_id
 LEFT JOIN conversation_members cm ON cm.user_id=ps.user_id AND cm.conversation_id=$2
 WHERE ps.user_id=ANY($1::bigint[])`, users, conversationID)
	if err != nil {
		return err
	}
	defer rows.Close()
	type recipientGroup struct {
		locale  string
		privacy int
	}
	groups := map[recipientGroup][]string{}
	now := time.Now()
	for rows.Next() {
		var id, locale string
		var p Preferences
		var conversationLocked bool
		args := append([]any{&id, &conversationLocked, &locale}, p.columns()...)
		if err := rows.Scan(args...); err != nil {
			return err
		}
		if !p.allows(category, now) {
			continue
		}
		key := recipientGroup{locale: normalizePushLocale(locale)}
		if conversationLocked {
			key.privacy = 2
		} else if !p.ShowPreview {
			key.privacy = 1
		}
		groups[key] = append(groups[key], id)
	}
	if err := rows.Err(); err != nil {
		return err
	}
	rows.Close()
	var errs []error
	for _, locale := range pushLocales {
		for privacy := 0; privacy < 3; privacy++ {
			ids := groups[recipientGroup{locale, privacy}]
			if len(ids) == 0 {
				continue
			}
			notice := n
			if privacy == 1 {
				notice = privateNotification(n)
			} else if privacy == 2 {
				notice = Notification{Title: "ChatNet", MessageKey: "notification.locked", Silent: n.Silent}
			}
			errs = append(errs, c.SendToSubscriptions(ctx, ids, LocalizeNotification(notice, locale)))
		}
	}
	return errors.Join(errs...)
}

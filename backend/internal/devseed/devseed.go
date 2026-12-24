// Package devseed fills a local database with a small synthetic data set for
// development and manual testing (SOCCO-225). It only targets loopback hosts
// and never touches rows it did not create: every seeded account uses the
// reserved example.invalid mail domain and a seed_ username prefix.
package devseed

import (
	"context"
	"errors"
	"fmt"
	"net"
	"net/url"

	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgxpool"
	"golang.org/x/crypto/bcrypt"
)

// Users are the seeded accounts, in a fixed order so IDs map to people.
var Users = []struct{ Username, Name string }{
	{"seed_an", "An Nguyễn"},
	{"seed_binh", "Bình Trần"},
	{"seed_chi", "Chi Lê"},
	{"seed_dung", "Dũng Phạm"},
}

const groupName = "Seed: nhóm thử nghiệm"

// Summary reports what Seed created or found.
type Summary struct {
	UserIDs       map[string]int64 `json:"userIds"`
	DirectID      int64            `json:"directConversationId"`
	GroupID       int64            `json:"groupConversationId"`
	Messages      int              `json:"messages"`
	Posts         int              `json:"posts"`
	AlreadySeeded bool             `json:"alreadySeeded"`
}

// LoopbackOnly rejects any database URL whose host is not a loopback address.
func LoopbackOnly(dsn string) error {
	u, err := url.Parse(dsn)
	if err != nil {
		return errors.New("invalid database URL")
	}
	host := u.Hostname()
	if host == "localhost" {
		return nil
	}
	if ip := net.ParseIP(host); ip != nil && ip.IsLoopback() {
		return nil
	}
	return fmt.Errorf("refusing to seed non-loopback host %q", host)
}

// Seed creates the data set in one transaction. Running it again is a no-op
// that returns the existing IDs.
func Seed(ctx context.Context, db *pgxpool.Pool, password string) (Summary, error) {
	if len(password) < 12 {
		return Summary{}, errors.New("seed password must be at least 12 characters")
	}
	hash, err := bcrypt.GenerateFromPassword([]byte(password), bcrypt.DefaultCost)
	if err != nil {
		return Summary{}, err
	}
	tx, err := db.Begin(ctx)
	if err != nil {
		return Summary{}, err
	}
	defer tx.Rollback(ctx)
	// Serialize concurrent seed runs.
	if _, err := tx.Exec(ctx, `SELECT pg_advisory_xact_lock(hashtext('chatnet-devseed'))`); err != nil {
		return Summary{}, err
	}

	sum := Summary{UserIDs: map[string]int64{}}
	ids := make([]int64, len(Users))
	for i, u := range Users {
		var created bool
		err := tx.QueryRow(ctx, `
			INSERT INTO users(email,username,password_hash,display_name)
			VALUES($1,$2,$3,$4)
			ON CONFLICT(username) DO UPDATE SET username=EXCLUDED.username
			RETURNING id, xmax = 0`, u.Username+"@example.invalid", u.Username, string(hash), u.Name).Scan(&ids[i], &created)
		if err != nil {
			return Summary{}, fmt.Errorf("user %s: %w", u.Username, err)
		}
		if !created {
			sum.AlreadySeeded = true
		}
		sum.UserIDs[u.Username] = ids[i]
	}
	if sum.AlreadySeeded {
		if err := existing(ctx, tx, ids, &sum); err != nil {
			return Summary{}, err
		}
		return sum, tx.Commit(ctx)
	}

	for i := 0; i < len(ids); i++ {
		for j := i + 1; j < len(ids); j++ {
			lo, hi := min(ids[i], ids[j]), max(ids[i], ids[j])
			if _, err := tx.Exec(ctx, `INSERT INTO friend_connections(user_low,user_high,requested_by,status)
				VALUES($1,$2,$1,'accepted') ON CONFLICT DO NOTHING`, lo, hi); err != nil {
				return Summary{}, err
			}
		}
	}

	key := fmt.Sprintf("%d:%d", min(ids[0], ids[1]), max(ids[0], ids[1]))
	if err := tx.QueryRow(ctx, `INSERT INTO conversations(type,direct_key,created_by) VALUES('direct',$1,$2) RETURNING id`,
		key, ids[0]).Scan(&sum.DirectID); err != nil {
		return Summary{}, err
	}
	if err := tx.QueryRow(ctx, `INSERT INTO conversations(type,name,created_by) VALUES('group',$1,$2) RETURNING id`,
		groupName, ids[0]).Scan(&sum.GroupID); err != nil {
		return Summary{}, err
	}
	members := []struct {
		conv, user int64
		role       string
	}{
		{sum.DirectID, ids[0], "member"}, {sum.DirectID, ids[1], "member"},
		{sum.GroupID, ids[0], "owner"}, {sum.GroupID, ids[1], "member"}, {sum.GroupID, ids[2], "member"},
	}
	for _, m := range members {
		if _, err := tx.Exec(ctx, `INSERT INTO conversation_members(conversation_id,user_id,role) VALUES($1,$2,$3)`, m.conv, m.user, m.role); err != nil {
			return Summary{}, err
		}
	}
	messages := []struct {
		conv, user int64
		text       string
	}{
		{sum.DirectID, ids[0], "Chào Bình, tối nay rảnh không?"},
		{sum.DirectID, ids[1], "Rảnh nè, đi cà phê nhé ☕"},
		{sum.DirectID, ids[0], "Ok, 7 giờ ở chỗ cũ."},
		{sum.GroupID, ids[0], "Chào cả nhóm 👋"},
		{sum.GroupID, ids[2], "Hello! Tuần này mình họp lúc nào?"},
		{sum.GroupID, ids[1], "Thứ Năm 9h sáng được không?"},
	}
	for _, m := range messages {
		if _, err := tx.Exec(ctx, `INSERT INTO messages(conversation_id,user_id,text) VALUES($1,$2,$3)`, m.conv, m.user, m.text); err != nil {
			return Summary{}, err
		}
	}
	sum.Messages = len(messages)

	posts := []struct {
		user    int64
		content string
	}{
		{ids[0], "Bài viết thử nghiệm đầu tiên từ dữ liệu seed."},
		{ids[1], "Hôm nay Hà Nội se lạnh, ai đi dạo hồ Gươm không?"},
		{ids[3], "Seed post: kiểm tra hiển thị nhiều dòng\nDòng thứ hai\nDòng thứ ba"},
	}
	var firstPost int64
	for i, p := range posts {
		var id int64
		if err := tx.QueryRow(ctx, `INSERT INTO posts(user_id,content) VALUES($1,$2) RETURNING id`, p.user, p.content).Scan(&id); err != nil {
			return Summary{}, err
		}
		if i == 0 {
			firstPost = id
		}
	}
	sum.Posts = len(posts)
	if _, err := tx.Exec(ctx, `INSERT INTO comments(post_id,user_id,content) VALUES($1,$2,$3)`, firstPost, ids[2], "Bình luận seed 👍"); err != nil {
		return Summary{}, err
	}
	return sum, tx.Commit(ctx)
}

func existing(ctx context.Context, tx pgx.Tx, ids []int64, sum *Summary) error {
	key := fmt.Sprintf("%d:%d", min(ids[0], ids[1]), max(ids[0], ids[1]))
	_ = tx.QueryRow(ctx, `SELECT id FROM conversations WHERE direct_key=$1`, key).Scan(&sum.DirectID)
	_ = tx.QueryRow(ctx, `SELECT id FROM conversations WHERE type='group' AND name=$1 AND created_by=$2 ORDER BY id LIMIT 1`,
		groupName, ids[0]).Scan(&sum.GroupID)
	if err := tx.QueryRow(ctx, `SELECT count(*) FROM messages WHERE conversation_id = ANY($1)`,
		[]int64{sum.DirectID, sum.GroupID}).Scan(&sum.Messages); err != nil {
		return err
	}
	return tx.QueryRow(ctx, `SELECT count(*) FROM posts WHERE user_id = ANY($1)`, ids).Scan(&sum.Posts)
}

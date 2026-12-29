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
	"strings"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgconn"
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

// LoopbackOnly checks the effective connection parameters before migrations.
func LoopbackOnly(dsn string) error {
	cfg, err := pgx.ParseConfig(dsn)
	if err != nil {
		return errors.New("invalid database URL")
	}
	return checkTarget(cfg)
}

func checkTarget(cfg *pgx.ConnConfig) error {
	if !strings.HasPrefix(cfg.Database, "test_") {
		return errors.New("seed requires a test_ database")
	}
	for _, host := range append([]*pgconn.FallbackConfig{{Host: cfg.Host}}, cfg.Fallbacks...) {
		if host.Host != "localhost" && !net.ParseIP(host.Host).IsLoopback() {
			return fmt.Errorf("refusing to seed non-loopback host %q", host.Host)
		}
	}
	return nil
}

// Seed creates the data set in one transaction. Running it again is a no-op
// that returns the existing IDs.
func Seed(ctx context.Context, db *pgxpool.Pool, password string) (Summary, error) {
	if len(password) < 12 {
		return Summary{}, errors.New("seed password must be at least 12 characters")
	}
	if err := checkTarget(db.Config().ConnConfig); err != nil {
		return Summary{}, err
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

	if _, err := tx.Exec(ctx, `CREATE TABLE IF NOT EXISTS devseed_fixture (
 singleton boolean PRIMARY KEY CHECK(singleton), users bigint[] NOT NULL, rooms bigint[] NOT NULL, order_id bigint NOT NULL)`); err != nil {
		return Summary{}, err
	}
	sum := Summary{UserIDs: map[string]int64{}}
	var ids []int64
	err = tx.QueryRow(ctx, "SELECT users FROM devseed_fixture WHERE singleton").Scan(&ids)
	if err == nil {
		if len(ids) != len(Users) {
			return Summary{}, errors.New("incomplete seed fixture")
		}
		sum.AlreadySeeded = true
		for i, u := range Users {
			sum.UserIDs[u.Username] = ids[i]
		}
		if err := existing(ctx, tx, ids, &sum); err != nil {
			return Summary{}, err
		}
		return sum, tx.Commit(ctx)
	}
	if !errors.Is(err, pgx.ErrNoRows) {
		return Summary{}, err
	}
	ids = make([]int64, len(Users))
	for i, u := range Users {
		err := tx.QueryRow(ctx, `INSERT INTO users(email,username,password_hash,display_name)
 VALUES($1,$2,$3,$4) RETURNING id`, u.Username+"@example.invalid", u.Username, string(hash), u.Name).Scan(&ids[i])
		if err != nil {
			return Summary{}, fmt.Errorf("user %s: %w", u.Username, err)
		}
		sum.UserIDs[u.Username] = ids[i]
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
	trip, expense := uuid.New(), uuid.New()
	batch := &pgx.Batch{}
	batch.Queue(`INSERT INTO group_channels(conversation_id,name,created_by) VALUES($1,'Du lịch',$2)`, sum.GroupID, ids[0])
	batch.Queue(`INSERT INTO group_activities(conversation_id,creator_id,kind,title,options) VALUES($1,$2,'poll','Đi đâu cuối tuần?','["Huế","Đà Nẵng"]')`, sum.GroupID, ids[0])
	batch.Queue(`INSERT INTO stories(user_id,kind,text_content,text_background,expires_at) VALUES($1,'text','Hẹn gặp ở Huế','berry',now()+interval '24 hours')`, ids[1])
	batch.Queue(`INSERT INTO social_events(creator_id,title,starts_at) VALUES($1,'Cà phê cuối tuần',now()+interval '1 day')`, ids[0])
	batch.Queue(`INSERT INTO travel_trips(user_id,id,title,destination,start_date,end_date) VALUES($1,$2,'Ba ngày ở Huế','Huế',current_date,current_date+2)`, ids[0], trip)
	batch.Queue(`INSERT INTO travel_trip_members(user_id,trip_id,member_id,accepted) VALUES($1,$2,$3,true)`, ids[0], trip, ids[1])
	batch.Queue(`INSERT INTO travel_expenses(user_id,trip_id,id,creator_id,paid_by,name,amount_minor,currency,day,split_method,create_hash) VALUES($1,$2,$3,$1,$1,'Bữa trưa',120000,'VND',current_date,'equal',repeat('a',64))`, ids[0], trip, expense)
	batch.Queue(`INSERT INTO travel_expense_shares(user_id,trip_id,expense_id,participant_id,amount_minor) VALUES($1,$2,$3,$1,60000),($1,$2,$3,$4,60000)`, ids[0], trip, expense, ids[1])
	if err := tx.SendBatch(ctx, batch).Close(); err != nil {
		return Summary{}, err
	}
	_, err = tx.Exec(ctx, `WITH product AS (
 INSERT INTO market_products(seller_id,title,price_amount,price_unit,stock,status) VALUES($1,'Balo du lịch',250000,'VND',4,'published') RETURNING id,title,price_amount
 ), purchase AS (
 INSERT INTO market_orders(buyer_id,seller_id,idempotency_key,amount_total,price_unit,inventory_reserved) VALUES($2,$1,'devseed-order',250000,'VND',true) RETURNING id
 ), line AS (
 INSERT INTO market_order_items(order_id,product_id,title,unit_price,quantity) SELECT purchase.id,product.id,product.title,product.price_amount,1 FROM purchase,product
 ) INSERT INTO devseed_fixture SELECT true,$3,$4,id FROM purchase`, ids[0], ids[1], ids, []int64{sum.DirectID, sum.GroupID})
	if err != nil {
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

// Clean removes only the recorded fixture, never accounts matched by name.
func Clean(ctx context.Context, db *pgxpool.Pool) error {
	if err := checkTarget(db.Config().ConnConfig); err != nil {
		return err
	}
	tx, err := db.Begin(ctx)
	if err != nil {
		return err
	}
	defer tx.Rollback(ctx)
	if _, err = tx.Exec(ctx, "SELECT pg_advisory_xact_lock(hashtext('chatnet-devseed'))"); err != nil {
		return err
	}
	var exists bool
	if err = tx.QueryRow(ctx, "SELECT to_regclass('devseed_fixture') IS NOT NULL").Scan(&exists); err != nil || !exists {
		return err
	}
	_, err = tx.Exec(ctx, `DELETE FROM market_orders WHERE id=(SELECT order_id FROM devseed_fixture);
 DELETE FROM conversations WHERE id IN (SELECT unnest(rooms) FROM devseed_fixture);
 DELETE FROM users WHERE id IN (SELECT unnest(users) FROM devseed_fixture);
 DELETE FROM devseed_fixture`)
	if err != nil {
		return err
	}
	return tx.Commit(ctx)
}

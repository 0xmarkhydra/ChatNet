package main

import (
	"context"
	"errors"
	"log"
	"time"

	"chatnet/internal/onesignalx"
	"github.com/jackc/pgx/v5"
)

// Recipient rights are derived from the authoritative order, not a supplied user ID.
const marketNoticeVisibilitySQL = `EXISTS(SELECT 1 FROM market_orders o WHERE o.id=n.order_id
 AND ((n.recipient_role='buyer' AND o.buyer_id=$2) OR (n.recipient_role='seller' AND o.seller_id=$2)))`

func insertMarketOrderNotice(ctx context.Context, tx pgx.Tx, orderID int64, recipient, actor, status string) (int64, error) {
	var id int64
	err := tx.QueryRow(ctx, `INSERT INTO market_order_notifications(order_id,recipient_role,actor_role,status)
 VALUES($1,$2,$3,$4) ON CONFLICT(order_id,recipient_role,status) DO NOTHING RETURNING id`, orderID, recipient, actor, status).Scan(&id)
	if errors.Is(err, pgx.ErrNoRows) {
		return 0, nil
	}
	return id, err
}

func (s *server) publishMarketOrderNotices(ctx context.Context, ids []int64) {
	if len(ids) == 0 {
		return
	}
	ctx, cancel := context.WithTimeout(context.WithoutCancel(ctx), 8*time.Second)
	defer cancel()
	rows, err := s.db.Query(ctx, `SELECT n.order_id,n.status,CASE WHEN n.recipient_role='buyer' THEN o.buyer_id ELSE o.seller_id END
 FROM market_order_notifications n JOIN market_orders o ON o.id=n.order_id WHERE n.id=ANY($1::bigint[]) AND n.dismissed_at IS NULL`, ids)
	if err != nil {
		log.Printf("order notice recipients: %T", err)
		return
	}
	type notice struct {
		order, user int64
		status      string
	}
	var notices []notice
	for rows.Next() {
		var n notice
		if err = rows.Scan(&n.order, &n.status, &n.user); err != nil {
			rows.Close()
			return
		}
		notices = append(notices, n)
	}
	err = rows.Err()
	rows.Close()
	if err != nil {
		return
	}
	for _, n := range notices {
		s.publishFeedNotificationUpdate(ctx, []int64{n.user})
		if s.push == nil || !s.push.Configured() {
			continue
		}
		body := "Đơn hàng có cập nhật."
		switch n.status {
		case marketOrderPending:
			body = "Bạn có đơn hàng mới."
		case marketOrderConfirmed:
			body = "Đơn hàng đã được xác nhận."
		case marketOrderShipping:
			body = "Đơn hàng đang giao."
		case marketOrderReceived:
			body = "Đơn hàng đã hoàn tất."
		case marketOrderCancelled:
			body = "Đơn hàng đã bị hủy."
		}
		if err = s.push.SendForUsers(ctx, s.db, []int64{n.user}, onesignalx.OrderActivity, onesignalx.Notification{Title: "ChatNet", Body: body, Data: map[string]any{"type": "order_status", "orderId": n.order, "orderStatus": n.status}}); err != nil {
			log.Printf("order notice push: %T", err)
		}
	}
}

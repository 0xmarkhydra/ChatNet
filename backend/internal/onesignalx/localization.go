package onesignalx

import (
	"context"
	"strings"

	"github.com/jackc/pgx/v5/pgxpool"
)

// Order of variants: en, vi, zh (Simplified), ja, ko. Placeholders are user
// data and are replaced once, without translating or recursively formatting it.
var pushLocales = [...]string{"en", "vi", "zh", "ja", "ko"}

var pushText = map[string][5]string{
	"safety.safe":                {"A trusted contact checked in.", "Một liên hệ tin cậy đã báo an toàn.", "一位可信联系人已报平安。", "信頼できる連絡先から無事の知らせが届きました。", "신뢰하는 연락처가 무사함을 알렸습니다."},
	"safety.help":                {"A trusted contact needs help.", "Một liên hệ tin cậy đang cần hỗ trợ.", "一位可信联系人需要帮助。", "信頼できる連絡先が助けを必要としています。", "신뢰하는 연락처가 도움이 필요합니다."},
	"security.new_device":        {"New sign-in detected. Review your account security.", "Phát hiện đăng nhập mới. Hãy kiểm tra bảo mật tài khoản.", "检测到新的登录。请检查账户安全。", "新しいログインを検出しました。アカウントの安全性を確認してください。", "새 로그인이 감지되었습니다. 계정 보안을 확인하세요."},
	"notification.generic":       {"You have a new notification.", "Bạn có thông báo mới.", "您有一条新通知。", "新しい通知があります。", "새 알림이 있습니다."},
	"notification.locked":        {"You have a new message.", "Bạn có tin nhắn mới.", "您有一条新消息。", "新しいメッセージがあります。", "새 메시지가 있습니다."},
	"message":                    {"You have a new message.", "Bạn có một tin nhắn mới.", "您有一条新消息。", "新しいメッセージがあります。", "새 메시지가 있습니다."},
	"message.image":              {"You received an image.", "Bạn nhận được một ảnh.", "您收到一张图片。", "画像が届きました。", "사진이 도착했습니다."},
	"message.video":              {"You received a video.", "Bạn nhận được một video.", "您收到一个视频。", "動画が届きました。", "동영상이 도착했습니다."},
	"message.audio":              {"You received an audio message.", "Bạn nhận được một tin âm thanh.", "您收到一条语音消息。", "音声メッセージが届きました。", "음성 메시지가 도착했습니다."},
	"message.file":               {"You received a file.", "Bạn nhận được một tệp.", "您收到一个文件。", "ファイルが届きました。", "파일이 도착했습니다."},
	"friend.request":             {"@{0} sent you a friend request.", "@{0} đã gửi lời mời kết bạn.", "@{0} 向您发送了好友请求。", "@{0} から友達申請が届きました。", "@{0}님이 친구 요청을 보냈습니다."},
	"friend.accepted":            {"@{0} accepted your friend request.", "@{0} đã chấp nhận lời mời kết bạn.", "@{0} 接受了您的好友请求。", "@{0} が友達申請を承認しました。", "@{0}님이 친구 요청을 수락했습니다."},
	"group.member.added":         {"@{0} added you to a group.", "@{0} đã thêm bạn vào nhóm.", "@{0} 将您加入了群组。", "@{0} があなたをグループに追加しました。", "@{0}님이 회원님을 그룹에 추가했습니다."},
	"group.member.removed":       {"@{0} removed you from a group.", "@{0} đã xóa bạn khỏi nhóm.", "@{0} 将您移出了群组。", "@{0} があなたをグループから削除しました。", "@{0}님이 회원님을 그룹에서 제외했습니다."},
	"group.activity":             {"There is new activity in your group.", "Bạn có hoạt động mới trong nhóm.", "您的群组有新动态。", "グループに新しいアクティビティがあります。", "그룹에 새 활동이 있습니다."},
	"group.reminder":             {"It's time for your group reminder.", "Đến giờ nhắc hẹn trong nhóm.", "群组提醒时间到了。", "グループのリマインダーの時間です。", "그룹 알림 시간이 되었습니다."},
	"conversation.created":       {"You were added to a new group chat.", "Bạn vừa được thêm vào một nhóm chat mới.", "您已加入一个新的群聊。", "新しいグループチャットに追加されました。", "새 그룹 채팅에 추가되었습니다."},
	"call.audio":                 {"Incoming voice call.", "Bạn có cuộc gọi thoại đến.", "您有一个语音来电。", "音声通話の着信です。", "음성 통화가 걸려 왔습니다."},
	"call.video":                 {"Incoming video call.", "Bạn có cuộc gọi video đến.", "您有一个视频来电。", "ビデオ通話の着信です。", "영상 통화가 걸려 왔습니다."},
	"call.invite":                {"You were invited to a group call.", "Bạn được mời tham gia cuộc gọi nhóm.", "您受邀加入群组通话。", "グループ通話に招待されました。", "그룹 통화에 초대되었습니다."},
	"call.reminder":              {"It's time to call back.", "Đến giờ gọi lại.", "该回拨电话了。", "折り返し電話の時間です。", "다시 전화할 시간입니다."},
	"push.test":                  {"ChatNet notifications are working.", "Thông báo ChatNet đang hoạt động.", "ChatNet 通知功能正常。", "ChatNet の通知は正常に動作しています。", "ChatNet 알림이 정상 작동합니다."},
	"post.mention":               {"{0} tagged you in a post.", "{0} đã gắn thẻ bạn trong một bài viết.", "{0} 在帖子中标记了您。", "{0} が投稿であなたをタグ付けしました。", "{0}님이 게시물에서 회원님을 태그했습니다."},
	"post.comment":               {"Someone commented on your post.", "Có người vừa bình luận bài viết của bạn.", "有人评论了您的帖子。", "あなたの投稿にコメントがありました。", "회원님의 게시물에 댓글이 달렸습니다."},
	"post.reply":                 {"Someone replied to your comment.", "Có người vừa trả lời bình luận của bạn.", "有人回复了您的评论。", "あなたのコメントに返信がありました。", "회원님의 댓글에 답글이 달렸습니다."},
	"post.reaction":              {"Someone reacted to your post.", "Có người đã bày tỏ cảm xúc về bài viết của bạn.", "有人回应了您的帖子。", "あなたの投稿にリアクションがありました。", "회원님의 게시물에 반응이 있습니다."},
	"post.repost":                {"Someone shared your post.", "Có người đã chia sẻ bài viết của bạn.", "有人分享了您的帖子。", "あなたの投稿が共有されました。", "회원님의 게시물이 공유되었습니다."},
	"event_reminder":             {"Your event is starting soon.", "Sự kiện sắp bắt đầu.", "您的活动即将开始。", "イベントがまもなく始まります。", "이벤트가 곧 시작됩니다."},
	"event_changed":              {"Your event time or location changed.", "Sự kiện đã đổi lịch hoặc địa điểm.", "您的活动时间或地点已更改。", "イベントの日時または場所が変更されました。", "이벤트 시간 또는 장소가 변경되었습니다."},
	"event_cancelled":            {"Your event was cancelled.", "Sự kiện đã bị hủy.", "您的活动已取消。", "イベントがキャンセルされました。", "이벤트가 취소되었습니다."},
	"travel_invite":              {"{0} invited you to a trip.", "{0} đã mời bạn vào chuyến đi.", "{0} 邀请您加入旅行。", "{0} があなたを旅行に招待しました。", "{0}님이 회원님을 여행에 초대했습니다."},
	"travel_accepted":            {"{0} accepted your trip invitation.", "{0} đã nhận lời mời chuyến đi.", "{0} 接受了您的旅行邀请。", "{0} が旅行の招待を承認しました。", "{0}님이 여행 초대를 수락했습니다."},
	"travel_stage_changed":       {"{0} updated the itinerary for {1}.", "{0} vừa sửa lịch trình ngày {1}.", "{0} 更新了 {1} 的行程。", "{0} が {1} の旅程を更新しました。", "{0}님이 {1} 일정을 수정했습니다."},
	"order.pending_confirmation": {"You have a new order.", "Bạn có đơn hàng mới.", "您有一个新订单。", "新しい注文があります。", "새 주문이 있습니다."},
	"order.confirmed":            {"Your order was confirmed.", "Đơn hàng đã được xác nhận.", "您的订单已确认。", "注文が確認されました。", "주문이 확인되었습니다."},
	"order.shipping":             {"Your order is shipping.", "Đơn hàng đang giao.", "您的订单正在配送。", "注文は配送中です。", "주문이 배송 중입니다."},
	"order.received":             {"Your order is complete.", "Đơn hàng đã hoàn tất.", "您的订单已完成。", "注文が完了しました。", "주문이 완료되었습니다."},
	"order.cancelled":            {"Your order was cancelled.", "Đơn hàng đã bị hủy.", "您的订单已取消。", "注文がキャンセルされました。", "주문이 취소되었습니다."},
}

func normalizePushLocale(raw string) string {
	locale := strings.ToLower(strings.TrimSpace(raw))
	for _, v := range pushLocales {
		if locale == v {
			return v
		}
	}
	return "en"
}

// LocalizeNotification preserves the recipient-selected language regardless of
// the provider's device locale. An unknown production key fails closed to generic copy.
func LocalizeNotification(n Notification, locale string) Notification {
	n.locale = normalizePushLocale(locale)
	if n.MessageKey == "" {
		return n
	}
	variants, ok := pushText[n.MessageKey]
	if !ok {
		variants = pushText["notification.generic"]
	}
	index := 0
	for i, v := range pushLocales {
		if n.locale == v {
			index = i
			break
		}
	}
	body := variants[index]
	pairs := []string{}
	if len(n.Args) > 0 {
		pairs = append(pairs, "{0}", n.Args[0])
	}
	if len(n.Args) > 1 {
		pairs = append(pairs, "{1}", n.Args[1])
	}
	if len(pairs) > 0 {
		body = strings.NewReplacer(pairs...).Replace(body)
	}
	n.Body = body
	return n
}

func LoadPushLocale(ctx context.Context, db *pgxpool.Pool, userID int64) (string, error) {
	var locale string
	err := db.QueryRow(ctx, `SELECT COALESCE(up.app_locale,'auto') FROM users u LEFT JOIN user_preferences up ON up.user_id=u.id WHERE u.id=$1`, userID).Scan(&locale)
	return normalizePushLocale(locale), err
}

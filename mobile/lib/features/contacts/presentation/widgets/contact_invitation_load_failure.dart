import 'package:flutter/material.dart';
import 'package:soco/localization.dart';

class ContactInvitationLoadFailure extends StatelessWidget {
  const ContactInvitationLoadFailure({super.key, required this.onRetry});
  final VoidCallback onRetry;

  static const _copy = <String, (String, String)>{
    'vi': ('Không tải được lời mời kết bạn.', 'Thử lại'),
    'en': ('Could not load friend invitations.', 'Try again'),
    'zh': ('无法加载好友邀请。', '重试'),
    'ja': ('友だちリクエストを読み込めませんでした。', '再試行'),
    'ko': ('친구 요청을 불러오지 못했습니다.', '다시 시도'),
  };

  @override
  Widget build(BuildContext context) {
    final (message, retry) =
        _copy[UiTranslations.localeOf(context)] ?? _copy['en']!;
    return Padding(
      padding: const EdgeInsets.all(20),
      child: Column(
        children: [
          Text(message, textAlign: TextAlign.center),
          const SizedBox(height: 12),
          FilledButton(
            key: const ValueKey('invitations-retry'),
            onPressed: onRetry,
            child: Text(retry),
          ),
        ],
      ),
    );
  }
}

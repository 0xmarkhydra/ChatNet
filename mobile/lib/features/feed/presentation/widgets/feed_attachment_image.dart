import 'package:flutter/material.dart';

import '../../../../api.dart';
import '../../../../core/theme/dark_mode.dart';

/// Preserve absolute signed URLs, including their exact query string.
String feedAttachmentImageUrl(String raw) {
  if (raw.trim().isEmpty) return '';
  final uri = Uri.tryParse(raw);
  if (uri == null || uri.hasScheme) return raw;
  return Uri.parse(Api.baseUrl).resolveUri(uri).toString();
}

class FeedAttachmentImage extends StatelessWidget {
  const FeedAttachmentImage({
    super.key,
    required this.attachment,
    required this.fit,
    required this.errorBuilder,
  });

  final Json attachment;
  final BoxFit fit;
  final ImageErrorWidgetBuilder errorBuilder;

  @override
  Widget build(BuildContext context) {
    final url = feedAttachmentImageUrl(attachment['url']?.toString() ?? '');
    if (url == 'asset:skyline' || url == 'asset:coast') {
      return Image.asset(
        url == 'asset:coast'
            ? 'assets/travel/coast.jpg'
            : 'assets/travel/skyline.jpg',
        fit: fit,
        errorBuilder: errorBuilder,
      );
    }
    if (url.isEmpty) {
      return errorBuilder(
        context,
        const FormatException('Missing image URL'),
        null,
      );
    }
    return DarkImageGuard(
      child: Image.network(
        url,
        fit: fit,
        gaplessPlayback: true,
        // Signed object-storage images may be displayable in an HTML img
        // even when the Flutter web renderer cannot fetch their bytes via CORS.
        webHtmlElementStrategy: WebHtmlElementStrategy.fallback,
        errorBuilder: errorBuilder,
      ),
    );
  }
}

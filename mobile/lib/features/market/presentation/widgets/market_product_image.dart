import 'package:flutter/material.dart';

import '../../../../api.dart';
import '../../../../core/theme/dark_mode.dart';
import '../../../../core/widgets/app_icon.dart';
import '../../../../theme.dart';

/// Shows the listing's own photo when it has a safe `imageUrl`.
///
/// Without one, or when the photo fails to load, [fallback] is shown, or a
/// neutral placeholder when no fallback is given.
class MarketProductImage extends StatelessWidget {
  const MarketProductImage({
    super.key,
    required this.product,
    this.fit = BoxFit.cover,
    this.fallback,
  });

  final Json product;
  final BoxFit fit;
  final Widget? fallback;

  @override
  Widget build(BuildContext context) {
    final placeholder =
        fallback ??
        const ColoredBox(
          key: ValueKey('market-image-placeholder'),
          color: socoSoftBlue,
          child: Center(
            child: AppIcon(LucideIcons.shoppingBag, color: socoBlue),
          ),
        );
    final raw = product['imageUrl'];
    if (raw is! String) return placeholder;
    final path = raw.trim();
    final uri = Uri.tryParse(path);
    if (uri == null || (!uri.hasScheme && !path.startsWith('/'))) {
      return placeholder;
    }
    final url = Uri.parse(Api.baseUrl).resolveUri(uri);
    if (!{'http', 'https'}.contains(url.scheme) || url.host.isEmpty) {
      return placeholder;
    }
    return Image.network(
      uri.hasScheme ? path : url.toString(),
      fit: fit,
      excludeFromSemantics: true,
      frameBuilder: DarkImageGuard.frame,
      errorBuilder: (_, _, _) => placeholder,
    );
  }
}

import 'package:flutter/material.dart';

import '../../../../api.dart';
import '../../../../core/theme/dark_mode.dart';
import '../../../../core/widgets/app_icon.dart';
import '../../../../core/theme/sovo_colors.dart';

class MarketProductImage extends StatelessWidget {
  const MarketProductImage({
    super.key,
    required this.product,
    this.fit = BoxFit.cover,
  });

  final Json product;
  final BoxFit fit;

  @override
  Widget build(BuildContext context) {
    final placeholder = ColoredBox(
      key: const ValueKey('market-image-placeholder'),
      color: context.sovo.primarySoft,
      child: Center(
        child: AppIcon(LucideIcons.shoppingBag, color: context.sovo.accent),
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

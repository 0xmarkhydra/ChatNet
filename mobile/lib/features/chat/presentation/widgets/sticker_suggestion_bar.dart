import 'package:flutter/material.dart';

import '../../../../core/theme/soco_tokens.dart';
import '../../../../core/theme/sovo_colors.dart';
import '../../../../core/widgets/app_icon.dart';
import '../../../../localization.dart';
import '../../data/sovi_stickers.dart';

/// Compact horizontal suggestion strip shown directly above the chat composer
/// when the draft matches sticker trigger phrases.
class StickerSuggestionBar extends StatelessWidget {
  const StickerSuggestionBar({
    super.key,
    required this.items,
    required this.onSelect,
    required this.onDismiss,
  });

  final List<CatalogSticker> items;
  final ValueChanged<String> onSelect;
  final VoidCallback onDismiss;

  @override
  Widget build(BuildContext context) {
    if (items.isEmpty) return const SizedBox.shrink();
    final localeCode = Localizations.localeOf(context).languageCode;
    final useMemeVi = localeCode == 'vi';
    final sovo = context.sovo;
    return Container(
      margin: const EdgeInsets.only(bottom: SocoTokens.space2),
      padding: const EdgeInsets.symmetric(
        horizontal: SocoTokens.space2,
        vertical: SocoTokens.space1,
      ),
      decoration: BoxDecoration(
        color: sovo.surface,
        borderRadius: BorderRadius.circular(SocoTokens.radiusLg),
        border: Border.all(color: sovo.line),
      ),
      child: Row(
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: SocoTokens.space1),
            child: AppIcon(
              LucideIcons.sparkles,
              size: SocoTokens.iconSm,
              color: sovo.accent,
            ),
          ),
          Expanded(
            child: SizedBox(
              height: 56,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                itemCount: items.length,
                separatorBuilder: (_, _) =>
                    const SizedBox(width: SocoTokens.space1),
                itemBuilder: (context, index) {
                  final item = items[index];
                  final label = item.labelFor(localeCode);
                  final url = item.imageFor(memeCaptionVi: useMemeVi);
                  final asset = stickerAssetPath(url);
                  final selection = asset != null ? 'asset:$asset' : 'url:$url';
                  return Semantics(
                    button: true,
                    label: label,
                    child: InkWell(
                      key: ValueKey('suggest-sticker-${item.slug}'),
                      borderRadius: BorderRadius.circular(SocoTokens.radiusMd),
                      onTap: () => onSelect(selection),
                      child: Container(
                        width: 56,
                        height: 56,
                        padding: const EdgeInsets.all(SocoTokens.space1),
                        decoration: BoxDecoration(
                          color: sovo.surface2,
                          borderRadius:
                              BorderRadius.circular(SocoTokens.radiusMd),
                        ),
                        child: asset != null
                            ? Image.asset(
                                asset,
                                fit: BoxFit.contain,
                                errorBuilder: (_, _, _) =>
                                    const AppIcon(LucideIcons.imageOff),
                              )
                            : Image.network(
                                url,
                                fit: BoxFit.contain,
                                errorBuilder: (_, _, _) =>
                                    const AppIcon(LucideIcons.imageOff),
                              ),
                      ),
                    ),
                  );
                },
              ),
            ),
          ),
          SizedBox(
            width: SocoTokens.touch,
            height: SocoTokens.touch,
            child: IconButton(
              tooltip: tr(context, 'chat.sticker.suggestDismiss'),
              onPressed: onDismiss,
              icon: AppIcon(
                LucideIcons.x,
                size: SocoTokens.iconSm,
                color: sovo.text2,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

import 'package:flutter/material.dart';

import 'package:soco/localization.dart';
import 'package:soco/presentation/mobile_shell_state.dart';
import 'package:soco/presentation/soco_nav_icons.dart';

/// The compact Feed dock reveals the existing five tabs without navigation.
class SocoCollapsedFeedNavigation extends StatelessWidget {
  const SocoCollapsedFeedNavigation({super.key, required this.onExpand});

  final VoidCallback onExpand;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final expand = tr(context, 'nav.expand');
    return SizedBox(
      width: 190,
      child: Semantics(
        button: true,
        label: expand,
        child: Material(
          color: colors.surface,
          elevation: 2,
          shape: StadiumBorder(side: BorderSide(color: colors.outline)),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: onExpand,
            child: ExcludeSemantics(
              child: Container(
                constraints: const BoxConstraints(minHeight: 56),
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 4,
                ),
                alignment: Alignment.center,
                child: Row(
                  children: [
                    SocoNavIcon(
                      tab: SocoTab.feed,
                      size: 20,
                      color: colors.primary,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            tr(context, 'nav.feed'),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: Theme.of(context).textTheme.labelLarge,
                          ),
                          Text(
                            expand,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: Theme.of(context).textTheme.labelSmall,
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

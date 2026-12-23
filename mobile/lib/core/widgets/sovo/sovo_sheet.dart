import 'package:flutter/material.dart';

import '../../theme/sovo_tokens.dart';

/// Opens a bottom sheet with the Sovo surface, radius and drag handle.
Future<T?> showSovoSheet<T>({
  required BuildContext context,
  required WidgetBuilder builder,
  String? title,
}) {
  final c = context.sovo;
  return showModalBottomSheet<T>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    useSafeArea: true,
    backgroundColor: c.surface,
    shape: const RoundedRectangleBorder(borderRadius: SovoRadius.sheet),
    builder: (context) => SovoSheet(title: title, child: builder(context)),
  );
}

/// The content layout of a Sovo bottom sheet: an optional title above the
/// body, padded and kept above the keyboard and the home indicator.
class SovoSheet extends StatelessWidget {
  const SovoSheet({super.key, required this.child, this.title});

  final String? title;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final insets = MediaQuery.viewInsetsOf(context).bottom;
    return SafeArea(
      top: false,
      child: Padding(
        padding: EdgeInsets.fromLTRB(
          SovoSpace.page,
          0,
          SovoSpace.page,
          SovoSpace.s4 + insets,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (title != null) ...[
              Semantics(
                header: true,
                child: Text(title!, style: SovoText.sectionTitle(context)),
              ),
              const SizedBox(height: SovoSpace.s3),
            ],
            Flexible(child: child),
          ],
        ),
      ),
    );
  }
}

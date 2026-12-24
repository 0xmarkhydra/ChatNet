import 'package:flutter/material.dart';

import '../../../../api.dart';
import '../../../../core/theme/soco_tokens.dart';
import '../../../../core/theme/sovo_colors.dart';
import '../../../../core/widgets/sovo_card.dart';
import '../../../../localization.dart';

const _reasons = ['spam', 'harassment', 'impersonation', 'other'];

/// Asks for a reason and sends the report. Stays open when sending fails.
/// Pops with `true` once the server has it.
Future<bool> showReportSheet(
  BuildContext context, {
  required String title,
  required Future<void> Function(String reason, String details) send,
}) async =>
    await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: context.sovo.surface,
      builder: (_) => _ReportSheet(title: title, send: send),
    ) ??
    false;

class _ReportSheet extends StatefulWidget {
  const _ReportSheet({required this.title, required this.send});

  final String title;
  final Future<void> Function(String reason, String details) send;

  @override
  State<_ReportSheet> createState() => _ReportSheetState();
}

class _ReportSheetState extends State<_ReportSheet> {
  final details = TextEditingController();
  String reason = _reasons.first, errorKey = '';
  bool busy = false;

  @override
  void dispose() {
    details.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    setState(() {
      busy = true;
      errorKey = '';
    });
    try {
      await widget.send(reason, details.text.trim());
      if (mounted) Navigator.pop(context, true);
    } catch (error) {
      if (!mounted) return;
      setState(() {
        busy = false;
        errorKey = error is ApiError && error.status == 429
            ? 'chatx.reportLimit'
            : 'friend.reportFailed';
      });
    }
  }

  @override
  Widget build(BuildContext context) => SingleChildScrollView(
    key: const ValueKey('chat-report-sheet'),
    padding: EdgeInsets.fromLTRB(
      SocoTokens.space4,
      0,
      SocoTokens.space4,
      SocoTokens.space6 + MediaQuery.viewInsetsOf(context).bottom,
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          widget.title,
          style: TextStyle(
            fontSize: SocoTokens.section,
            fontWeight: FontWeight.w700,
            color: context.sovo.text,
          ),
        ),
        SovoSectionTitle(tr(context, 'friend.reportReason')),
        SovoCard(
          child: Column(
            children: [
              for (final value in _reasons)
                SovoRow(
                  key: ValueKey('chat-report-$value'),
                  title: tr(context, 'friend.reason.$value'),
                  trailing: SovoCheckMark(selected: reason == value),
                  onTap: busy ? null : () => setState(() => reason = value),
                ),
            ],
          ),
        ),
        const SizedBox(height: SocoTokens.space3),
        TextField(
          controller: details,
          enabled: !busy,
          maxLength: 450,
          minLines: 1,
          maxLines: 3,
          decoration: InputDecoration(
            labelText: tr(context, 'friend.reportDetails'),
          ),
        ),
        if (errorKey.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(bottom: SocoTokens.space2),
            child: Text(
              tr(context, errorKey),
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
          ),
        FilledButton(
          key: const ValueKey('chat-report-send'),
          onPressed: busy ? null : _send,
          child: Text(tr(context, 'friend.reportSend')),
        ),
      ],
    ),
  );
}

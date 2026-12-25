import 'package:flutter/material.dart';

import '../../../api.dart';
import '../../../core/theme/soco_dark_theme.dart';
import '../../../core/theme/soco_tokens.dart';
import '../../../core/theme/sovo_colors.dart';
import '../../../core/widgets/app_icon.dart';
import '../../../core/widgets/sky_app_bar.dart';
import '../../../core/widgets/sky_scene.dart';
import '../../../core/widgets/sovo_card.dart';
import '../../../localization.dart';
import '../../profile/profile.dart';
import '../data/trip_money.dart';
import '../data/trip_records.dart';
import 'travel_widgets.dart';
import 'trip_expense_editor.dart';

part 'travel_expenses_screen/travel_expenses_data.dart';
part 'travel_expenses_screen/travel_expenses_views.dart';

/// TV-08 Shared costs of one trip and TV-09 Travel utilities.
class TravelExpensesScreen extends StatefulWidget {
  const TravelExpensesScreen({
    super.key,
    required this.api,
    this.trip,
    this.initialUtilities = false,
  });

  final Api api;

  /// Without a trip only the utilities have content.
  final Json? trip;
  final bool initialUtilities;

  @override
  State<TravelExpensesScreen> createState() => _TravelExpensesScreenState();
}

class _TravelExpensesScreenState extends State<TravelExpensesScreen> {
  /// Part files extend this state; they rebuild through here because
  /// setState is protected.
  void _rebuild(VoidCallback fn) => setState(fn);

  late bool _showUtilities = widget.initialUtilities;
  late final TripRecords? _records = widget.trip == null
      ? null
      : TripRecords(widget.api, widget.trip!);
  TripLedger? _ledger;
  bool _busy = false, _failed = false;

  /// Ids of "already sent" records, kept so that a retry never adds a second.
  final _sentIds = <String, String>{};

  final _amountCtrl = TextEditingController(text: '1000');
  String _fromCurrency = 'JPY';
  String _toCurrency = 'VND';

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _amountCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final colors = Theme.of(context).colorScheme;
    final accent = dark ? SocoDarkColors.accentText : colors.primary;
    return Scaffold(
      key: const ValueKey('travel-expenses-screen'),
      backgroundColor: context.sovo.bg,
      appBar: SkyAppBar(
        scene: SkyScene.explore,
        title: tr(
          context,
          _showUtilities ? 'travelHub.utilities' : 'travelHub.expenses',
        ),
        subtitle: _showUtilities ? '' : '${widget.trip?['title'] ?? ''}',
      ),
      bottomNavigationBar: _showUtilities || _ledger == null
          ? null
          : SovoBottomBar(
              child: FilledButton.icon(
                key: const ValueKey('trip-expense-add'),
                onPressed: _busy ? null : _edit,
                icon: const AppIcon(LucideIcons.plus, size: SocoTokens.iconSm),
                label: Text(tr(context, 'travelHub.addExpense')),
              ),
            ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: SocoTokens.space4),
            child: SovoSegmented(
              items: {
                false: tr(context, 'travelHub.expenses'),
                true: tr(context, 'travelHub.utilities'),
              },
              value: _showUtilities,
              onChanged: (tab) => setState(() => _showUtilities = tab),
            ),
          ),
          if (_busy && !_showUtilities) const LinearProgressIndicator(),
          Expanded(
            child: _showUtilities
                ? _buildUtilities(dark, colors, accent)
                : RefreshIndicator(
                    onRefresh: _load,
                    child: ListView(
                      physics: const AlwaysScrollableScrollPhysics(),
                      padding: const EdgeInsets.all(SocoTokens.space4),
                      children: [
                        if (_records == null)
                          TravelNotice(tr(context, 'travelHub.noTrip')),
                        if (_failed)
                          TravelNotice(
                            tr(context, 'travelHub.planFailed'),
                            onRetry: _load,
                          ),
                        if (_ledger case final ledger?) ..._expenses(ledger),
                      ],
                    ),
                  ),
          ),
        ],
      ),
    );
  }
}

const _ratesToVnd = <String, double>{
  'JPY': 168,
  'USD': 25400,
  'KRW': 18.5,
  'EUR': 27300,
  'VND': 1,
};

class _BudgetDialog extends StatefulWidget {
  const _BudgetDialog({this.budget});

  final Json? budget;

  @override
  State<_BudgetDialog> createState() => _BudgetDialogState();
}

class _BudgetDialogState extends State<_BudgetDialog> {
  late String _currency =
      '${widget.budget?['currency'] ?? tripCurrencies.first}';
  late final _amount = TextEditingController(
    text: widget.budget == null
        ? ''
        : editMoney(asId(widget.budget!['amountMinor']), _currency),
  );
  bool _invalid = false;

  @override
  void dispose() {
    _amount.dispose();
    super.dispose();
  }

  void _save() {
    final minor = parseMoney(_amount.text, _currency);
    if (minor == null) return setState(() => _invalid = true);
    Navigator.pop(context, (_currency, minor));
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(tr(context, 'money.setBudget')),
    content: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        TextField(
          key: const ValueKey('trip-budget-amount'),
          controller: _amount,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          decoration: InputDecoration(
            labelText: tr(context, 'travelHub.amount'),
            errorText: _invalid ? tr(context, 'money.amountInvalid') : null,
            errorMaxLines: 2,
          ),
        ),
        const SizedBox(height: SocoTokens.space3),
        DropdownButtonFormField<String>(
          initialValue: _currency,
          decoration: InputDecoration(labelText: tr(context, 'money.currency')),
          items: [
            for (final code in {...tripCurrencies, _currency})
              DropdownMenuItem(value: code, child: Text(code)),
          ],
          // The currency identifies an existing budget.
          onChanged: widget.budget != null
              ? null
              : (code) => setState(() => _currency = code!),
        ),
      ],
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: Text(tr(context, 'common.cancel')),
      ),
      FilledButton(
        key: const ValueKey('trip-budget-save'),
        onPressed: _save,
        child: Text(tr(context, 'common.save')),
      ),
    ],
  );
}

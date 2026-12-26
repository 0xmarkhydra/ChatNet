import 'package:flutter/material.dart';

import '../../../api.dart';
import '../../../core/theme/soco_tokens.dart';
import '../../../core/theme/sovo_colors.dart';
import '../../../core/widgets/app_icon.dart';
import '../../../core/widgets/sky_app_bar.dart';
import '../../../core/widgets/sky_scene.dart';
import '../../../core/widgets/sovo_card.dart';
import '../../../localization.dart';
import '../../../core/utils/locale_number.dart';
import '../../profile/profile.dart';
import '../data/trip_money.dart';
import '../data/trip_records.dart';
import 'travel_widgets.dart';
import 'trip_expense_editor.dart';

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
  static const _ratesToVnd = <String, double>{
    'JPY': 168,
    'USD': 25400,
    'KRW': 18.5,
    'EUR': 27300,
    'VND': 1,
  };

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

  Future<void> _load() async {
    final records = _records;
    if (records == null) return;
    setState(() {
      _busy = true;
      _failed = false;
    });
    try {
      final ledger = await records.ledger();
      if (mounted) setState(() => _ledger = ledger);
    } catch (_) {
      // Rows from an earlier load stay visible under the notice.
      if (mounted) setState(() => _failed = true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  int get _me => asId(widget.api.user['id']);

  String _nameOf(int id) {
    if (id == _me) return tr(context, 'money.you');
    final person = _ledger?.people[id];
    final name = '${person?['displayName'] ?? ''}';
    if (name.isNotEmpty) return name;
    return '${person?['username'] ?? tr(context, 'money.formerMember')}';
  }

  String _money(int minor, Object? currency) =>
      formatMoney(minor, '$currency', locale: UiTranslations.localeOf(context));

  /// Runs one write, then reloads. A conflict also reloads.
  Future<void> _write(Future<void> Function() write) async {
    if (_busy) return;
    setState(() => _busy = true);
    var reload = true;
    try {
      await write();
    } on ApiError catch (error) {
      reload = error.status == 409;
      if (mounted) {
        travelSnack(
          context,
          tr(context, reload ? 'travelHub.conflict' : 'travelHub.saveFailed'),
        );
      }
    }
    if (!mounted) return;
    setState(() => _busy = false);
    if (reload) await _load();
  }

  Future<void> _edit([Json? expense]) async {
    final ledger = _ledger, records = _records;
    if (ledger == null || records == null) return;
    final today = DateTime.now().toIso8601String().substring(0, 10);
    final start = '${widget.trip!['startDate']}';
    final end = '${widget.trip!['endDate']}';
    final inTrip = today.compareTo(start) >= 0 && today.compareTo(end) <= 0;
    final reload = await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) => TripExpenseEditor(
          records: records,
          ledger: ledger,
          nameOf: _nameOf,
          expense: expense,
          day: inTrip || DateTime.tryParse(start) == null ? today : start,
          currency:
              '${ledger.expenses.firstOrNull?['currency'] ?? ledger.budgets.firstOrNull?['currency'] ?? tripCurrencies.first}',
        ),
      ),
    );
    if (reload == true && mounted) await _load();
  }

  Future<void> _editBudget([Json? budget]) async {
    final next = await showDialog<(String, int)>(
      context: context,
      builder: (_) => _BudgetDialog(budget: budget),
    );
    if (next == null || !mounted) return;
    final (currency, minor) = next;
    final existing = _ledger!.budgets
        .where((b) => b['currency'] == currency)
        .firstOrNull;
    await _write(
      () => _records!.saveBudget(currency, minor, asId(existing?['version'])),
    );
  }

  Future<void> _markSent(int to, int minor, String currency) async {
    final values = {'amount': _money(minor, currency), 'name': _nameOf(to)};
    final yes = await travelConfirm(
      context,
      title: tr(context, 'money.markSent'),
      text: fill(tr(context, 'money.markSentConfirm'), values),
      action: tr(context, 'money.markSent'),
    );
    if (!yes || !mounted) return;
    final id = _sentIds.putIfAbsent('$to:$minor:$currency', TravelTrips.newId);
    await _write(() async {
      await _records!.markSent(id, to, minor, currency);
      _sentIds.remove('$to:$minor:$currency');
    });
  }

  Future<void> _toChat(int other, String key, String amount) async {
    final person = _ledger!.people[other]!;
    final text = fill(tr(context, key), {
      'trip': widget.trip!['title'],
      'name': _nameOf(other),
      'amount': amount,
    });
    final yes = await travelConfirm(
      context,
      title: fill(tr(context, 'money.chatTitle'), {'name': _nameOf(other)}),
      text: text,
      action: tr(context, 'money.toChat'),
    );
    if (!yes || !mounted) return;
    try {
      await _records!.message('${person['username']}', text);
      if (mounted) travelSnack(context, tr(context, 'money.chatSent'));
    } catch (_) {
      if (mounted) travelSnack(context, tr(context, 'money.chatFailed'));
    }
  }

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final colors = Theme.of(context).colorScheme;
    final accent = dark ? context.sovo.accent : colors.primary;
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

  List<Widget> _expenses(TripLedger ledger) {
    final totals = <String, int>{}, mine = <String, int>{};
    for (final budget in ledger.budgets) {
      totals['${budget['currency']}'] = 0;
    }
    for (final expense in ledger.expenses) {
      final currency = '${expense['currency']}';
      totals.update(
        currency,
        (sum) => sum + asId(expense['amountMinor']),
        ifAbsent: () => asId(expense['amountMinor']),
      );
      for (final share in objects(expense['participants'])) {
        if (asId(share['userId']) != _me) continue;
        mine[currency] = (mine[currency] ?? 0) + asId(share['amountMinor']);
      }
    }
    final own = <Widget>[], others = <Widget>[];
    for (final balance in ledger.balances) {
      final currency = '${balance['currency']}';
      for (final transfer in objects(balance['transfers'])) {
        final from = asId(transfer['fromUserId']);
        final to = asId(transfer['toUserId']);
        final minor = asId(transfer['amountMinor']);
        if (from == _me || to == _me) {
          own.add(_transfer(ledger, from, to, minor, currency));
        } else {
          others.add(
            SovoRow(
              title: fill(tr(context, 'money.between'), {
                'from': _nameOf(from),
                'to': _nameOf(to),
              }),
              value: _money(minor, currency),
            ),
          );
        }
      }
    }
    final waiting = ledger.settlements.where((s) => s['status'] == 'sent');
    return [
      for (final currency in totals.keys)
        Padding(
          padding: const EdgeInsets.only(bottom: SocoTokens.space3),
          child: _total(
            currency,
            totals[currency]!,
            mine[currency] ?? 0,
            ledger.budgets.where((b) => b['currency'] == currency).firstOrNull,
          ),
        ),
      if (ledger.budgets.isEmpty)
        Padding(
          padding: const EdgeInsets.only(bottom: SocoTokens.space3),
          child: SovoCard(
            child: SovoRow(
              key: const ValueKey('trip-budget-add'),
              icon: LucideIcons.wallet,
              color: SovoTileColors.teal,
              title: tr(context, 'money.setBudget'),
              onTap: _editBudget,
            ),
          ),
        ),
      ...own,
      for (final settlement in waiting) _settlement(settlement),
      if (others.isNotEmpty) ...[
        SovoSectionTitle(tr(context, 'money.others')),
        SovoCard(child: Column(children: others)),
      ],
      SovoSectionTitle(tr(context, 'money.recent')),
      if (ledger.expenses.isEmpty)
        TravelNotice(tr(context, 'money.empty'))
      else
        SovoCard(
          child: Column(
            children: [
              for (final expense in ledger.expenses)
                SovoRow(
                  key: ValueKey('trip-expense-${expense['id']}'),
                  icon: LucideIcons.receipt,
                  color: SovoTileColors.orange,
                  title: '${expense['name']}',
                  subtitle: _expenseHint(expense),
                  subtitleMaxLines: null,
                  value: _money(
                    asId(expense['amountMinor']),
                    expense['currency'],
                  ),
                  onTap: () => _edit(expense),
                ),
            ],
          ),
        ),
    ];
  }

  String _expenseHint(Json expense) {
    final day = DateTime.tryParse('${expense['day']}');
    final method = switch (expense['splitMethod']) {
      'amount' => 'money.splitAmount',
      'parts' => 'money.splitParts',
      _ => 'money.splitEqual',
    };
    return [
      if (day != null)
        MaterialLocalizations.of(context).formatShortMonthDay(day),
      fill(tr(context, 'money.paidBy'), {
        'name': _nameOf(asId(expense['paidBy'])),
      }),
      fill(tr(context, method), {'n': objects(expense['participants']).length}),
    ].join(' · ');
  }

  Widget _total(String currency, int total, int mine, Json? budget) {
    final limit = asId(budget?['amountMinor']);
    final used = limit <= 0 ? 0.0 : total / limit;
    final muted = TextStyle(
      fontSize: SocoTokens.label,
      color: context.sovo.text2,
    );
    return SovoCard(
      padding: const EdgeInsets.all(SocoTokens.space4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(tr(context, 'money.total'), style: muted),
          const SizedBox(height: SocoTokens.space1),
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              _money(total, currency),
              style: TextStyle(
                fontSize: SocoTokens.display,
                fontWeight: FontWeight.w700,
                color: context.sovo.text,
              ),
            ),
          ),
          const SizedBox(height: SocoTokens.space1),
          Text(
            fill(tr(context, 'money.yourShare'), {
              'amount': _money(mine, currency),
            }),
            style: muted,
          ),
          if (budget != null)
            InkWell(
              key: ValueKey('trip-budget-$currency'),
              onTap: () => _editBudget(budget),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  vertical: SocoTokens.space3,
                ),
                child: Column(
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            fill(tr(context, 'money.budget'), {
                              'amount': _money(limit, currency),
                            }),
                            style: muted,
                          ),
                        ),
                        if (limit > 0)
                          Text(
                            '${(used * 100).round()}%',
                            style: muted.copyWith(
                              fontWeight: FontWeight.w700,
                              color: used > 1
                                  ? Theme.of(context).colorScheme.error
                                  : context.sovo.text,
                            ),
                          ),
                      ],
                    ),
                    if (limit > 0) ...[
                      const SizedBox(height: SocoTokens.space2),
                      LinearProgressIndicator(
                        value: used.clamp(0, 1).toDouble(),
                        color: used > 1
                            ? Theme.of(context).colorScheme.error
                            : null,
                      ),
                    ],
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _transfer(
    TripLedger ledger,
    int from,
    int to,
    int minor,
    String currency,
  ) {
    final owing = from == _me;
    final other = owing ? to : from;
    final amount = _money(minor, currency);
    final sent = ledger.settlements.any(
      (s) =>
          s['status'] == 'sent' &&
          s['currency'] == currency &&
          asId(s['fromUserId']) == from &&
          asId(s['toUserId']) == to,
    );
    final canPay = owing && !sent && ledger.members.contains(other);
    final canChat = ledger.people[other] != null;
    return Padding(
      padding: const EdgeInsets.only(bottom: SocoTokens.space3),
      child: SovoCard(
        padding: const EdgeInsets.all(SocoTokens.space4),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              fill(tr(context, owing ? 'money.youSend' : 'money.youReceive'), {
                'name': _nameOf(other),
              }),
              style: TextStyle(
                fontSize: SocoTokens.label,
                color: context.sovo.text2,
              ),
            ),
            Text(
              amount,
              style: TextStyle(
                fontSize: SocoTokens.page,
                fontWeight: FontWeight.w700,
                color: context.sovo.text,
              ),
            ),
            if (canPay || canChat) const SizedBox(height: SocoTokens.space3),
            IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (canPay)
                    Expanded(
                      child: FilledButton(
                        key: ValueKey('trip-sent-$other-$currency'),
                        onPressed: _busy
                            ? null
                            : () => _markSent(other, minor, currency),
                        child: Text(
                          tr(context, 'money.markSent'),
                          textAlign: TextAlign.center,
                        ),
                      ),
                    ),
                  if (canPay && canChat)
                    const SizedBox(width: SocoTokens.space2),
                  if (canChat)
                    Expanded(
                      child: OutlinedButton(
                        key: ValueKey('trip-chat-$other-$currency'),
                        style: OutlinedButton.styleFrom(
                          foregroundColor: context.sovo.accent,
                          padding: const EdgeInsets.symmetric(
                            horizontal: SocoTokens.space2,
                          ),
                        ),
                        onPressed: () => _toChat(
                          other,
                          owing ? 'money.chatOwe' : 'money.chatDue',
                          amount,
                        ),
                        child: Text(
                          tr(context, 'money.toChat'),
                          textAlign: TextAlign.center,
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _settlement(Json settlement) {
    final from = asId(settlement['fromUserId']);
    final to = asId(settlement['toUserId']);
    final toMe = to == _me;
    if (!toMe && from != _me) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(bottom: SocoTokens.space3),
      child: SovoCard(
        child: Column(
          children: [
            SovoRow(
              icon: LucideIcons.arrowLeftRight,
              color: SovoTileColors.teal,
              title: _money(
                asId(settlement['amountMinor']),
                settlement['currency'],
              ),
              subtitle: fill(
                tr(context, toMe ? 'money.received' : 'money.waiting'),
                {'name': _nameOf(toMe ? from : to)},
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(
                SocoTokens.space3,
                0,
                SocoTokens.space3,
                SocoTokens.space3,
              ),
              child: Row(
                children: [
                  if (toMe) ...[
                    Expanded(
                      child: FilledButton(
                        key: ValueKey('trip-received-${settlement['id']}'),
                        onPressed: _busy
                            ? null
                            : () => _write(
                                () => _records!.changeSettlement(
                                  settlement,
                                  confirm: true,
                                ),
                              ),
                        child: Text(tr(context, 'money.confirmReceived')),
                      ),
                    ),
                    const SizedBox(width: SocoTokens.space2),
                  ],
                  Expanded(
                    child: OutlinedButton(
                      key: ValueKey('trip-unsent-${settlement['id']}'),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: context.sovo.accent,
                      ),
                      onPressed: _busy
                          ? null
                          : () => _write(
                              () => _records!.changeSettlement(
                                settlement,
                                confirm: false,
                              ),
                            ),
                      child: Text(
                        tr(
                          context,
                          toMe ? 'money.notReceived' : 'money.cancelSent',
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  String _formatVnd(double vnd) =>
      formatMoney(vnd.round(), 'VND', locale: UiTranslations.localeOf(context));

  Widget _buildUtilities(bool dark, ColorScheme colors, Color accent) {
    final amount = double.tryParse(_amountCtrl.text.trim()) ?? 0;
    final converted =
        amount *
        (_ratesToVnd[_fromCurrency] ?? 1) /
        (_ratesToVnd[_toCurrency] ?? 1);
    final nowUtc = DateTime.now().toUtc();
    String clock(int offsetHours) {
      final dt = nowUtc.add(Duration(hours: offsetHours));
      return '${dt.hour.toString().padLeft(2, '0')}:${dt.minute.toString().padLeft(2, '0')}';
    }

    return ListView(
      padding: const EdgeInsets.all(SocoTokens.space4),
      children: [
        SovoCard(
          padding: const EdgeInsets.all(SocoTokens.space4),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                tr(context, 'travelHub.converter'),
                style: TextStyle(
                  fontWeight: FontWeight.w700,
                  color: colors.onSurface,
                ),
              ),
              const SizedBox(height: SocoTokens.space3),
              TextField(
                controller: _amountCtrl,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                onChanged: (_) => setState(() {}),
                decoration: InputDecoration(
                  labelText: tr(context, 'travelHub.amount'),
                ),
              ),
              const SizedBox(height: SocoTokens.space2),
              Row(
                children: [
                  Expanded(
                    child: DropdownButtonFormField<String>(
                      initialValue: _fromCurrency,
                      items: [
                        for (final c in _ratesToVnd.keys)
                          DropdownMenuItem(value: c, child: Text(c)),
                      ],
                      onChanged: (v) {
                        if (v != null) setState(() => _fromCurrency = v);
                      },
                    ),
                  ),
                  IconButton(
                    tooltip: tr(context, 'travelHub.swap'),
                    onPressed: () => setState(() {
                      final tmp = _fromCurrency;
                      _fromCurrency = _toCurrency;
                      _toCurrency = tmp;
                    }),
                    icon: AppIcon(LucideIcons.arrowLeftRight, color: accent),
                  ),
                  Expanded(
                    child: DropdownButtonFormField<String>(
                      initialValue: _toCurrency,
                      items: [
                        for (final c in _ratesToVnd.keys)
                          DropdownMenuItem(value: c, child: Text(c)),
                      ],
                      onChanged: (v) {
                        if (v != null) setState(() => _toCurrency = v);
                      },
                    ),
                  ),
                ],
              ),
              const SizedBox(height: SocoTokens.space3),
              Text(
                '≈ ${_toCurrency == 'VND' ? _formatVnd(converted) : '${localeDecimal(context, converted, digits: 2)} $_toCurrency'}',
                style: TextStyle(
                  fontSize: SocoTokens.page,
                  fontWeight: FontWeight.w700,
                  color: accent,
                ),
              ),
              const SizedBox(height: SocoTokens.space1),
              Text(
                tr(context, 'travelHub.ratesNote'),
                style: TextStyle(
                  fontSize: SocoTokens.caption,
                  color: colors.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: SocoTokens.space3),
        SovoCard(
          padding: const EdgeInsets.all(SocoTokens.space4),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                tr(context, 'travelHub.worldClock'),
                style: TextStyle(
                  fontWeight: FontWeight.w700,
                  color: colors.onSurface,
                ),
              ),
              const SizedBox(height: SocoTokens.space2),
              for (final city in const [
                ('Ho Chi Minh City', 'UTC+7', 7),
                ('Tokyo', 'UTC+9', 9),
                ('Seoul', 'UTC+9', 9),
                ('London', 'UTC+0', 0),
              ])
                Padding(
                  padding: const EdgeInsets.symmetric(
                    vertical: SocoTokens.space1,
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          '${city.$1} (${city.$2})',
                          style: TextStyle(color: colors.onSurface),
                        ),
                      ),
                      Text(
                        clock(city.$3),
                        style: TextStyle(
                          fontSize: SocoTokens.subtitle,
                          fontWeight: FontWeight.w700,
                          color: accent,
                        ),
                      ),
                    ],
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }
}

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

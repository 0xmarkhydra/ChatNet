part of '../travel_expenses_screen.dart';

/// Loading, editing, budgets and the expense list.
extension _ExpensesData on _TravelExpensesScreenState {
  Future<void> _load() async {
    final records = _records;
    if (records == null) return;
    _rebuild(() {
      _busy = true;
      _failed = false;
    });
    try {
      final ledger = await records.ledger();
      if (mounted) _rebuild(() => _ledger = ledger);
    } catch (_) {
      // Rows from an earlier load stay visible under the notice.
      if (mounted) _rebuild(() => _failed = true);
    } finally {
      if (mounted) _rebuild(() => _busy = false);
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
    _rebuild(() => _busy = true);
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
    _rebuild(() => _busy = false);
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
}

part of '../travel_expenses_screen.dart';

/// Totals, transfers, settlement and utilities.
extension _ExpensesViews on _TravelExpensesScreenState {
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
                onChanged: (_) => _rebuild(() {}),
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
                        if (v != null) _rebuild(() => _fromCurrency = v);
                      },
                    ),
                  ),
                  IconButton(
                    tooltip: tr(context, 'travelHub.swap'),
                    onPressed: () => _rebuild(() {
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
                        if (v != null) _rebuild(() => _toCurrency = v);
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

import 'package:flutter/material.dart';

import '../../../core/theme/soco_dark_theme.dart';
import '../../../core/theme/soco_tokens.dart';
import '../../../core/widgets/app_icon.dart';
import '../../../localization.dart';

/// TV-08 Multi-currency split expenses and TV-09 Travel utilities.
class TravelExpensesScreen extends StatefulWidget {
  const TravelExpensesScreen({super.key, this.initialUtilities = false});

  final bool initialUtilities;

  @override
  State<TravelExpensesScreen> createState() => _TravelExpensesScreenState();
}

class _ExpenseEntry {
  const _ExpenseEntry({
    required this.title,
    required this.payer,
    required this.amount,
    required this.currency,
  });
  final String title;
  final String payer;
  final double amount;
  final String currency;
}

class _TravelExpensesScreenState extends State<TravelExpensesScreen> {
  static const _ratesToVnd = <String, double>{
    'JPY': 168,
    'USD': 25400,
    'KRW': 18.5,
    'EUR': 27300,
    'VND': 1,
  };
  static const _members = ['You', 'Linh', 'Minh Anh', 'Alex'];

  late bool _showUtilities = widget.initialUtilities;
  final List<_ExpenseEntry> _expenses = [
    const _ExpenseEntry(
      title: 'Ichiran Ramen',
      payer: 'Linh',
      amount: 5400,
      currency: 'JPY',
    ),
    const _ExpenseEntry(
      title: 'JR Pass & Suica',
      payer: 'You',
      amount: 12000,
      currency: 'JPY',
    ),
    const _ExpenseEntry(
      title: 'Shibuya Hotel (2 nights)',
      payer: 'Minh Anh',
      amount: 96000,
      currency: 'JPY',
    ),
  ];

  final _amountCtrl = TextEditingController(text: '1000');
  String _fromCurrency = 'JPY';
  String _toCurrency = 'VND';

  @override
  void dispose() {
    _amountCtrl.dispose();
    super.dispose();
  }

  double _toVnd(double amount, String currency) =>
      amount * (_ratesToVnd[currency] ?? 1);

  String _formatVnd(double vnd) {
    final rounded = vnd.round();
    final raw = rounded.abs().toString();
    final buf = StringBuffer();
    for (var i = 0; i < raw.length; i++) {
      if (i > 0 && (raw.length - i) % 3 == 0) buf.write('.');
      buf.write(raw[i]);
    }
    return '${rounded < 0 ? '-' : ''}$bufđ';
  }

  Future<void> _addExpense() async {
    final entry = await showDialog<_ExpenseEntry>(
      context: context,
      builder: (_) => const _AddExpenseDialog(),
    );
    if (entry != null && mounted) {
      setState(() => _expenses.insert(0, entry));
    }
  }

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final colors = Theme.of(context).colorScheme;
    final accent = dark ? SocoDarkColors.accentText : colors.primary;
    return Scaffold(
      key: const ValueKey('travel-expenses-screen'),
      backgroundColor: dark ? SocoDarkColors.canvas : colors.surface,
      appBar: AppBar(
        backgroundColor: dark ? SocoDarkColors.canvas : colors.surface,
        surfaceTintColor: Colors.transparent,
        title: Text(
          tr(
            context,
            _showUtilities ? 'travelHub.utilities' : 'travelHub.expenses',
          ),
          style: const TextStyle(fontWeight: FontWeight.w800),
        ),
      ),
      floatingActionButton: _showUtilities
          ? null
          : FloatingActionButton.extended(
              onPressed: _addExpense,
              icon: const AppIcon(LucideIcons.plus, size: SocoTokens.iconSm),
              label: Text(tr(context, 'travelHub.addExpense')),
            ),
      body: Column(
        children: [
          DecoratedBox(
            decoration: BoxDecoration(
              border: Border(
                bottom: BorderSide(
                  color: dark ? SocoDarkColors.line : colors.outlineVariant,
                ),
              ),
            ),
            child: Row(
              children: [
                for (final tab in [false, true])
                  Expanded(
                    child: InkWell(
                      onTap: () => setState(() => _showUtilities = tab),
                      child: Container(
                        height: SocoTokens.touch,
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          border: Border(
                            bottom: BorderSide(
                              color: _showUtilities == tab
                                  ? accent
                                  : Colors.transparent,
                              width: _showUtilities == tab ? 2 : 0,
                            ),
                          ),
                        ),
                        child: Text(
                          tr(
                            context,
                            tab ? 'travelHub.utilities' : 'travelHub.expenses',
                          ),
                          style: TextStyle(
                            fontSize: SocoTokens.body,
                            fontWeight: _showUtilities == tab
                                ? FontWeight.w700
                                : FontWeight.w500,
                            color: _showUtilities == tab
                                ? colors.onSurface
                                : colors.onSurfaceVariant,
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
          Expanded(
            child: _showUtilities
                ? _buildUtilities(dark, colors, accent)
                : _buildExpenses(dark, colors, accent),
          ),
        ],
      ),
    );
  }

  Widget _buildExpenses(bool dark, ColorScheme colors, Color accent) {
    final totalVnd = _expenses.fold<double>(
      0,
      (sum, item) => sum + _toVnd(item.amount, item.currency),
    );
    final perPerson = totalVnd / _members.length;
    final paidByYou = _expenses
        .where((item) => item.payer == 'You')
        .fold<double>(
          0,
          (sum, item) => sum + _toVnd(item.amount, item.currency),
        );
    final netYou = paidByYou - perPerson;
    return ListView(
      padding: const EdgeInsets.fromLTRB(
        SocoTokens.space4,
        SocoTokens.space4,
        SocoTokens.space4,
        96,
      ),
      children: [
        Container(
          padding: const EdgeInsets.all(SocoTokens.space4),
          decoration: BoxDecoration(
            color: dark ? SocoDarkColors.surface : colors.surfaceContainerLow,
            borderRadius: BorderRadius.circular(SocoTokens.radiusLg),
            border: Border.all(
              color: dark ? SocoDarkColors.line : colors.outlineVariant,
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                tr(context, 'travelHub.groupTotal'),
                style: TextStyle(
                  fontSize: SocoTokens.caption,
                  fontWeight: FontWeight.w700,
                  color: colors.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: SocoTokens.space1),
              Text(
                _formatVnd(totalVnd),
                style: TextStyle(
                  fontSize: SocoTokens.display,
                  fontWeight: FontWeight.w800,
                  color: colors.onSurface,
                ),
              ),
              const SizedBox(height: SocoTokens.space2),
              Text(
                '${tr(context, 'travelHub.perPerson')}: ${_formatVnd(perPerson)}',
                style: TextStyle(
                  fontSize: SocoTokens.label,
                  color: colors.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: SocoTokens.space2),
              Text(
                '${tr(context, netYou >= 0 ? 'travelHub.youGetBack' : 'travelHub.youOwe')}: ${_formatVnd(netYou.abs())}',
                style: TextStyle(
                  fontSize: SocoTokens.label,
                  fontWeight: FontWeight.w700,
                  color: netYou >= 0
                      ? (dark ? SocoDarkColors.emeraldText : SocoTokens.emerald)
                      : accent,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: SocoTokens.space3),
        for (final item in _expenses)
          Container(
            margin: const EdgeInsets.only(bottom: SocoTokens.space2),
            padding: const EdgeInsets.all(SocoTokens.space3),
            decoration: BoxDecoration(
              color: dark ? SocoDarkColors.surface : colors.surface,
              borderRadius: BorderRadius.circular(SocoTokens.radiusLg),
              border: Border.all(
                color: dark ? SocoDarkColors.line : colors.outlineVariant,
              ),
            ),
            child: Row(
              children: [
                Container(
                  width: SocoTokens.controlMd,
                  height: SocoTokens.controlMd,
                  decoration: BoxDecoration(
                    color: dark
                        ? SocoDarkColors.accentSoft
                        : colors.primary.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(SocoTokens.radiusMd),
                  ),
                  child: Center(
                    child: AppIcon(
                      LucideIcons.receipt,
                      color: accent,
                      size: SocoTokens.iconMd,
                    ),
                  ),
                ),
                const SizedBox(width: SocoTokens.space3),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        item.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontWeight: FontWeight.w700,
                          color: colors.onSurface,
                        ),
                      ),
                      Text(
                        '${item.payer} · ${_members.length}',
                        style: TextStyle(
                          fontSize: SocoTokens.caption,
                          color: colors.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: SocoTokens.space2),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Text(
                      '${item.amount.round()} ${item.currency}',
                      style: TextStyle(
                        fontWeight: FontWeight.w700,
                        color: colors.onSurface,
                      ),
                    ),
                    Text(
                      '≈ ${_formatVnd(_toVnd(item.amount, item.currency))}',
                      style: TextStyle(
                        fontSize: SocoTokens.caption,
                        color: colors.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        Padding(
          padding: const EdgeInsets.only(top: SocoTokens.space2),
          child: Text(
            tr(context, 'travelHub.ratesNote'),
            style: TextStyle(
              fontSize: SocoTokens.caption,
              color: colors.onSurfaceVariant,
            ),
          ),
        ),
      ],
    );
  }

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
        Container(
          padding: const EdgeInsets.all(SocoTokens.space4),
          decoration: BoxDecoration(
            color: dark ? SocoDarkColors.surface : colors.surface,
            borderRadius: BorderRadius.circular(SocoTokens.radiusLg),
            border: Border.all(
              color: dark ? SocoDarkColors.line : colors.outlineVariant,
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                tr(context, 'travelHub.converter'),
                style: TextStyle(
                  fontWeight: FontWeight.w800,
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
                '≈ ${_toCurrency == 'VND' ? _formatVnd(converted) : '${converted.toStringAsFixed(2)} $_toCurrency'}',
                style: TextStyle(
                  fontSize: SocoTokens.page,
                  fontWeight: FontWeight.w800,
                  color: accent,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: SocoTokens.space3),
        Container(
          padding: const EdgeInsets.all(SocoTokens.space4),
          decoration: BoxDecoration(
            color: dark ? SocoDarkColors.surface : colors.surface,
            borderRadius: BorderRadius.circular(SocoTokens.radiusLg),
            border: Border.all(
              color: dark ? SocoDarkColors.line : colors.outlineVariant,
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                tr(context, 'travelHub.worldClock'),
                style: TextStyle(
                  fontWeight: FontWeight.w800,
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
                          fontWeight: FontWeight.w800,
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

class _AddExpenseDialog extends StatefulWidget {
  const _AddExpenseDialog();

  @override
  State<_AddExpenseDialog> createState() => _AddExpenseDialogState();
}

class _AddExpenseDialogState extends State<_AddExpenseDialog> {
  final _titleCtrl = TextEditingController();
  final _amtCtrl = TextEditingController();
  String _payer = 'You';
  String _currency = 'JPY';

  @override
  void dispose() {
    _titleCtrl.dispose();
    _amtCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(tr(context, 'travelHub.addExpense')),
    content: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        TextField(
          controller: _titleCtrl,
          decoration: InputDecoration(
            labelText: tr(context, 'travelHub.expenseTitle'),
          ),
        ),
        const SizedBox(height: SocoTokens.space2),
        TextField(
          controller: _amtCtrl,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          decoration: InputDecoration(
            labelText: tr(context, 'travelHub.amount'),
          ),
        ),
        const SizedBox(height: SocoTokens.space2),
        Row(
          children: [
            Expanded(
              child: DropdownButtonFormField<String>(
                initialValue: _currency,
                items: [
                  for (final c in _TravelExpensesScreenState._ratesToVnd.keys)
                    DropdownMenuItem(value: c, child: Text(c)),
                ],
                onChanged: (v) {
                  if (v != null) setState(() => _currency = v);
                },
              ),
            ),
            const SizedBox(width: SocoTokens.space2),
            Expanded(
              child: DropdownButtonFormField<String>(
                initialValue: _payer,
                items: [
                  for (final m in _TravelExpensesScreenState._members)
                    DropdownMenuItem(value: m, child: Text(m)),
                ],
                onChanged: (v) {
                  if (v != null) setState(() => _payer = v);
                },
              ),
            ),
          ],
        ),
      ],
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: Text(tr(context, 'common.cancel')),
      ),
      FilledButton(
        onPressed: () {
          final title = _titleCtrl.text.trim();
          final amt = double.tryParse(_amtCtrl.text.trim());
          if (title.isEmpty || amt == null || amt <= 0) return;
          Navigator.pop(
            context,
            _ExpenseEntry(
              title: title,
              payer: _payer,
              amount: amt,
              currency: _currency,
            ),
          );
        },
        child: Text(tr(context, 'common.save')),
      ),
    ],
  );
}

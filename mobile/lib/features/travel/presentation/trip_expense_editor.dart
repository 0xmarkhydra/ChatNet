import 'package:flutter/material.dart';

import '../../../api.dart';
import '../../../core/theme/soco_tokens.dart';
import '../../../core/theme/sovo_colors.dart';
import '../../../core/widgets/app_icon.dart';
import '../../../core/widgets/sky_app_bar.dart';
import '../../../core/widgets/sovo_card.dart';
import '../../../localization.dart';
import '../../profile/profile.dart';
import '../data/trip_money.dart';
import '../data/trip_records.dart';
import 'travel_widgets.dart';

/// Adds or edits one cost. Pops true when the caller must reload.
class TripExpenseEditor extends StatefulWidget {
  const TripExpenseEditor({
    super.key,
    required this.records,
    required this.ledger,
    required this.nameOf,
    required this.day,
    required this.currency,
    this.expense,
  });

  final TripRecords records;
  final TripLedger ledger;
  final String Function(int id) nameOf;
  final String day, currency;
  final Json? expense;

  @override
  State<TripExpenseEditor> createState() => _TripExpenseEditorState();
}

class _TripExpenseEditorState extends State<TripExpenseEditor> {
  late final Json? _old = widget.expense;
  late final String _id = '${_old?['id'] ?? TravelTrips.newId()}';
  late String _currency = '${_old?['currency'] ?? widget.currency}';
  late String _day = '${_old?['day'] ?? widget.day}';
  late String _method = '${_old?['splitMethod'] ?? 'equal'}';
  late int _payer = _old == null ? widget.records.me : asId(_old['paidBy']);
  late final _name = TextEditingController(text: '${_old?['name'] ?? ''}');
  late final _amount = TextEditingController(
    text: _old == null ? '' : editMoney(asId(_old['amountMinor']), _currency),
  );

  /// Members, plus people who left but already share this cost.
  late final List<int> _people = {
    ...widget.ledger.members,
    if (_old != null) asId(_old['paidBy']),
    for (final share in objects(_old?['participants'])) asId(share['userId']),
  }.toList();
  late final Set<int> _sharing = _old == null
      ? widget.ledger.members.toSet()
      : {for (final s in objects(_old['participants'])) asId(s['userId'])};
  late final Map<int, TextEditingController> _shares = {
    for (final id in _people) id: TextEditingController(text: _oldShare(id)),
  };
  bool _busy = false;
  String _error = '';

  String _oldShare(int id) {
    for (final share in objects(_old?['participants'])) {
      if (asId(share['userId']) != id) continue;
      if (_method == 'parts') return '${share['parts'] ?? 1}';
      if (_method == 'amount') {
        return editMoney(asId(share['amountMinor']), _currency);
      }
    }
    return '';
  }

  @override
  void dispose() {
    _name.dispose();
    _amount.dispose();
    for (final controller in _shares.values) {
      controller.dispose();
    }
    super.dispose();
  }

  void _setMethod(String method) => setState(() {
    _method = method;
    for (final controller in _shares.values) {
      controller.text = method == 'parts' ? '1' : '';
    }
  });

  /// The request, or null after showing what is wrong.
  Json? _body() {
    String? problem;
    final total = parseMoney(_amount.text, _currency);
    final participants = <Json>[];
    if (_name.text.trim().isEmpty) {
      problem = tr(context, 'money.nameMissing');
    } else if (total == null || total <= 0) {
      problem = tr(context, 'money.amountInvalid');
    } else if (_sharing.isEmpty) {
      problem = tr(context, 'money.noParticipants');
    } else {
      var sum = 0;
      for (final id in _people.where(_sharing.contains)) {
        final text = _shares[id]!.text;
        final value = switch (_method) {
          'amount' when text.trim().isEmpty => 0,
          'amount' => parseMoney(text, _currency),
          'parts' => int.tryParse(text.trim()),
          _ => null,
        };
        if (_method != 'equal' &&
            (value == null || value < (_method == 'parts' ? 1 : 0))) {
          problem = tr(context, 'money.amountInvalid');
          break;
        }
        sum += value ?? 0;
        participants.add({
          'userId': id,
          if (_method == 'amount') 'amountMinor': value,
          if (_method == 'parts') 'parts': value,
        });
      }
      if (problem == null && _method == 'amount' && sum != total) {
        problem = fill(tr(context, 'money.splitMismatch'), {
          'amount': _money(total),
        });
      }
    }
    setState(() => _error = problem ?? '');
    if (problem != null) return null;
    return {
      'id': _id,
      'name': _name.text.trim(),
      'amountMinor': total,
      'currency': _currency,
      'paidBy': _payer,
      'day': _day,
      'splitMethod': _method,
      'participants': participants,
      if (_old != null) 'version': _old['version'],
    };
  }

  String _money(int minor) =>
      formatMoney(minor, _currency, locale: UiTranslations.localeOf(context));

  Future<void> _run(Future<void> Function() write) async {
    setState(() {
      _busy = true;
      _error = '';
    });
    try {
      await write();
      if (mounted) Navigator.pop(context, true);
    } on ApiError catch (error) {
      if (!mounted) return;
      if (error.status == 409) {
        travelSnack(context, tr(context, 'travelHub.conflict'));
        Navigator.pop(context, true);
        return;
      }
      setState(() {
        _busy = false;
        _error = tr(context, 'travelHub.saveFailed');
      });
    }
  }

  void _save() {
    final body = _body();
    if (body == null) return;
    _run(() => widget.records.saveExpense(body, isNew: _old == null));
  }

  Future<void> _delete() async {
    final yes = await travelConfirm(
      context,
      title: tr(context, 'money.delete'),
      text: fill(tr(context, 'money.deleteConfirm'), {'name': _old!['name']}),
      action: tr(context, 'money.delete'),
    );
    if (yes && mounted) await _run(() => widget.records.deleteExpense(_old));
  }

  Future<void> _pickDay() async {
    final next = await showDatePicker(
      context: context,
      initialDate: DateTime.tryParse(_day) ?? DateTime.now(),
      firstDate: DateTime(1900),
      lastDate: DateTime(2100, 12, 31),
    );
    if (next == null || !mounted) return;
    setState(() => _day = next.toIso8601String().substring(0, 10));
  }

  @override
  Widget build(BuildContext context) {
    const gap = SizedBox(height: SocoTokens.space3);
    final date = DateTime.tryParse(_day);
    return Scaffold(
      key: const ValueKey('trip-expense-editor'),
      backgroundColor: context.sovo.bg,
      resizeToAvoidBottomInset: false,
      appBar: SkyAppBar(
        title: tr(
          context,
          _old == null ? 'travelHub.addExpense' : 'money.editTitle',
        ),
        actions: [
          if (_old != null)
            IconButton(
              key: const ValueKey('trip-expense-delete'),
              tooltip: tr(context, 'money.delete'),
              onPressed: _busy ? null : _delete,
              icon: const AppIcon(LucideIcons.trash2),
            ),
        ],
      ),
      bottomNavigationBar: SovoBottomBar(
        child: FilledButton(
          key: const ValueKey('trip-expense-save'),
          onPressed: _busy ? null : _save,
          child: Text(tr(context, _busy ? 'common.loading' : 'common.save')),
        ),
      ),
      body: ListView(
        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
        padding: const EdgeInsets.all(SocoTokens.space4),
        children: [
          TextField(
            key: const ValueKey('trip-expense-name'),
            controller: _name,
            maxLength: 120,
            decoration: InputDecoration(
              labelText: tr(context, 'travelHub.expenseTitle'),
              counterText: '',
            ),
          ),
          gap,
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                flex: 3,
                child: TextField(
                  key: const ValueKey('trip-expense-amount'),
                  controller: _amount,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  decoration: InputDecoration(
                    labelText: tr(context, 'travelHub.amount'),
                  ),
                ),
              ),
              const SizedBox(width: SocoTokens.space2),
              Expanded(
                flex: 2,
                child: DropdownButtonFormField<String>(
                  initialValue: _currency,
                  isExpanded: true,
                  decoration: InputDecoration(
                    labelText: tr(context, 'money.currency'),
                  ),
                  items: [
                    for (final code in {...tripCurrencies, _currency})
                      DropdownMenuItem(value: code, child: Text(code)),
                  ],
                  onChanged: (code) => setState(() => _currency = code!),
                ),
              ),
            ],
          ),
          gap,
          DropdownButtonFormField<int>(
            initialValue: _payer,
            isExpanded: true,
            decoration: InputDecoration(labelText: tr(context, 'money.payer')),
            items: [
              for (final id in _people)
                DropdownMenuItem(value: id, child: Text(widget.nameOf(id))),
            ],
            onChanged: (id) => setState(() => _payer = id!),
          ),
          gap,
          TravelPickField(
            label: tr(context, 'money.day'),
            value: date == null
                ? ''
                : MaterialLocalizations.of(context).formatShortDate(date),
            onTap: _pickDay,
          ),
          gap,
          SovoSegmented<String>(
            items: {
              'equal': tr(context, 'money.methodEqual'),
              'amount': tr(context, 'money.methodAmount'),
              'parts': tr(context, 'money.methodParts'),
            },
            value: _method,
            onChanged: _setMethod,
            itemKey: (method) => ValueKey('trip-expense-by-$method'),
          ),
          SovoSectionTitle(tr(context, 'money.participants')),
          SovoCard(
            child: Column(
              children: [
                for (final id in _people)
                  SovoRow(
                    key: ValueKey('trip-expense-person-$id'),
                    leading: SovoCheckMark(selected: _sharing.contains(id)),
                    title: widget.nameOf(id),
                    onTap: () => setState(() {
                      if (!_sharing.remove(id)) _sharing.add(id);
                    }),
                    trailing: _method == 'equal' || !_sharing.contains(id)
                        ? const SizedBox.shrink()
                        : SizedBox(
                            width: 120,
                            child: TextField(
                              key: ValueKey('trip-expense-share-$id'),
                              controller: _shares[id],
                              textAlign: TextAlign.end,
                              keyboardType:
                                  const TextInputType.numberWithOptions(
                                    decimal: true,
                                  ),
                              decoration: InputDecoration(
                                labelText: tr(
                                  context,
                                  _method == 'amount'
                                      ? 'travelHub.amount'
                                      : 'money.parts',
                                ),
                              ),
                            ),
                          ),
                  ),
              ],
            ),
          ),
          if (_error.isNotEmpty) TravelErrorText(_error),
        ],
      ),
    );
  }
}

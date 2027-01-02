import 'package:material_ui/material_ui.dart';

import '../api/api_client.dart';
import '../utils/format.dart';
import '../utils/language.dart';
import '../widgets/arrow_picker.dart';
import '../widgets/backdrop_scaffold.dart';
import '../widgets/call_button.dart';
import '../widgets/delete_button.dart';
import '../widgets/loader.dart';
import '../widgets/save_bar.dart';
import '../widgets/screen_actions.dart';
import 'entry_form_screen.dart';
import 'money_screen.dart';
import 'party_screen.dart';

/// Whether [reminder] is for a day that has passed.
bool isOverdue(Json reminder) => (reminder['date'] as String).compareTo(apiDate(today)) < 0;

/// The day of [reminder], and whether it is today or has passed.
String dueLabel(Json reminder) {
  final day = dayLabel(fromApiDate(reminder['date'] as String));
  if (isOverdue(reminder)) return tr('$day, मिति नाघ्यो', '$day, overdue');
  return reminder['date'] == apiDate(today) ? tr('आज, $day', 'Today, $day') : day;
}

/// Whom to ask for money or whom to pay: the planned dates, then everyone with a balance.
class DuesScreen extends StatefulWidget {
  const DuesScreen({super.key, required this.api, required this.receive});
  final Api api;

  /// Starts with the money to receive, or else with the money to pay.
  final bool receive;

  @override
  State<DuesScreen> createState() => _DuesScreenState();
}

class _DuesScreenState extends State<DuesScreen> with ScreenActions {
  late Future<List<dynamic>> _data;
  late var _receive = widget.receive;

  String get _entryKind => _receive ? 'received' : 'paid';

  @override
  void load() {
    _data = Future.wait([widget.api.get('/reminders'), widget.api.get('/parties')]);
  }

  Future<void> _changeDate(Json reminder) async {
    var day = addDays(today, 1);
    final picked = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      builder: (context) => SafeArea(
        child: StatefulBuilder(
          builder: (context, setSheet) => Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: 16,
              children: [
                FutureDayPicker(day: day, onChanged: (value) => setSheet(() => day = value)),
                FilledButton(
                  onPressed: () => Navigator.pop(context, true),
                  child: Text(tr('यही मिति राख्ने', 'Use this date')),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    if (picked != true || !mounted) return;
    await run(
      '${_title(reminder)}\n${tr('नयाँ मिति: ${dayLabel(day)}', 'New date: ${dayLabel(day)}')}',
      tr('हो, ठीक छ', 'Yes, correct'),
      () => widget.api.patch('/reminders/${reminder['id']}', {'date': apiDate(day)}),
    );
  }

  String _title(Json reminder) => '${reminder['partyName']}\n${rupees(reminder['amount'] as num)}';

  @override
  Widget build(BuildContext context) => BackdropScaffold(
    appBar: AppBar(title: Text(tr('पाउनु र दिनु पर्ने', 'To receive and to pay'))),
    body: Loader(
      future: _data,
      onRetry: () => setState(load),
      builder: (data) => _content(data[0] as List, data[1] as List),
    ),
    bottomNavigationBar: SaveBar(
      label: tr('मिति राख्ने', 'Plan a date'),
      busy: busy,
      onPressed: () => open(EntryFormScreen(api: widget.api, kind: _entryKind, later: true)),
    ),
  );

  Widget _content(List<dynamic> reminders, List<dynamic> parties) {
    final text = Theme.of(context).textTheme;
    final totals = partyTotals(parties);
    final planned = reminders.where((r) => r['kind'] == (_receive ? 'receive' : 'pay')).toList();
    final people =
        parties
            .where((p) => _receive ? (p['balance'] as num) > 0 : (p['balance'] as num) < 0)
            .toList()
          ..sort((a, b) => (b['balance'] as num).abs().compareTo((a['balance'] as num).abs()));
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        SegmentedButton(
          segments: [
            ButtonSegment(value: true, label: Text(tr('पाउनु छ', 'To receive'))),
            ButtonSegment(value: false, label: Text(tr('दिनु छ', 'To pay'))),
          ],
          selected: {_receive},
          onSelectionChanged: (value) => setState(() => _receive = value.first),
        ),
        const SizedBox(height: 16),
        Text(rupees(_receive ? totals.receive : totals.pay), style: text.headlineMedium),
        if (planned.isNotEmpty) ...[
          const SizedBox(height: 20),
          Text(tr('मिति राखेको', 'Planned dates'), style: text.titleLarge),
          for (final r in planned) _reminder(r as Json),
        ],
        const SizedBox(height: 20),
        Text(
          _receive ? tr('कसबाट पाउने?', 'From whom?') : tr('कसलाई दिने?', 'To whom?'),
          style: text.titleLarge,
        ),
        if (people.isEmpty) Text(tr('कोही छैन।', 'Nobody.')),
        for (final p in people)
          Card(
            child: ListTile(
              title: Text(p['name'] as String, style: text.titleLarge),
              subtitle: Text(rupees((p['balance'] as num).abs()), style: text.titleMedium),
              trailing: CallButton(p['phone'] as String? ?? ''),
              onTap: () => open(
                PartyScreen(api: widget.api, partyId: p['id'] as int, name: p['name'] as String),
              ),
            ),
          ),
      ],
    );
  }

  Widget _reminder(Json reminder) {
    final text = Theme.of(context).textTheme;
    final note = reminder['note'] as String;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: 8,
          children: [
            Row(
              spacing: 12,
              children: [
                Expanded(child: Text(_title(reminder), style: text.titleLarge)),
                CallButton(reminder['phone'] as String),
              ],
            ),
            Text(
              dueLabel(reminder),
              style: text.titleMedium?.copyWith(
                color: isOverdue(reminder) ? Theme.of(context).colorScheme.error : null,
              ),
            ),
            if (note.isNotEmpty) Text(note, style: text.bodyLarge),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                FilledButton.tonal(
                  onPressed: busy
                      ? null
                      : () => open(
                          EntryFormScreen(
                            api: widget.api,
                            kind: _entryKind,
                            party: {'id': reminder['partyId'], 'name': reminder['partyName']},
                            amount: reminder['amount'] as num,
                            reminderId: reminder['id'] as String,
                          ),
                        ),
                  child: Text(entryKinds[_entryKind]!),
                ),
                TextButton(
                  onPressed: busy ? null : () => _changeDate(reminder),
                  child: Text(tr('मिति फेर्ने', 'Change date')),
                ),
                DeleteButton(
                  tooltip: tr('यो मिति हटाउने', 'Remove this planned date'),
                  onPressed: busy
                      ? null
                      : () => run(
                          '${_title(reminder)}\n${tr('यो मिति हटाउने?', 'Remove this planned date?')}',
                          tr('हो, हटाउने', 'Yes, remove'),
                          () => widget.api.post('/reminders/${reminder['id']}/close'),
                          danger: true,
                        ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

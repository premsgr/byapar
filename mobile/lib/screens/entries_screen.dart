import 'package:material_ui/material_ui.dart';

import '../api/api_client.dart';
import '../utils/csv.dart';
import '../utils/format.dart';
import '../widgets/amount_line.dart';
import '../widgets/backdrop_scaffold.dart';
import '../widgets/dialogs.dart';
import '../widgets/loader.dart';
import '../widgets/period_picker.dart';
import '../widgets/save_bar.dart';
import '../widgets/screen_actions.dart';
import 'party_screen.dart';
import '../utils/language.dart';

/// The rows of the accountant's file. Cancelled entries have no amounts, so a column can be summed.
List<List<Object?>> entryRows(List<dynamic> entries, {required bool isSale}) => [
  [
    'मिति (वि.सं.)',
    'मिति (ई.सं.)',
    isSale ? 'ग्राहक' : 'साहु',
    isSale ? 'ग्राहकको PAN' : 'साहुको PAN',
    'बिल नं.',
    'सामान',
    'प्रोजेक्ट',
    'रकम',
    isSale ? 'त्यति बेलै पाएको' : 'त्यति बेलै तिरेको',
    'बिलको फोटो',
    'अवस्था',
  ],
  for (final p in entries)
    [
      csvDate(nepaliDate(fromApiDate(p['date'] as String))),
      p['date'],
      p['partyName'],
      p['pan'],
      if (p['billNumber'] case final String number) CsvText(number) else null,
      p['note'],
      p['projectName'],
      if (p['voided'] == true) ...[null, null] else ...[p['amount'], p['settled']],
      if (p['hasPhoto'] == true) 'छ' else null,
      if (p['voided'] == true) 'रद्द' else null,
    ],
];

/// The sales or purchases of a month or a fiscal year with their total, the newest first.
/// A tap opens the customer or supplier, to see the bill photo or cancel it.
class EntriesScreen extends StatefulWidget {
  const EntriesScreen({super.key, required this.api, required this.isSale});
  final Api api;
  final bool isSale;

  @override
  State<EntriesScreen> createState() => _EntriesScreenState();
}

class _EntriesScreenState extends State<EntriesScreen> with ScreenActions {
  Period _period = Month.of(today);
  late Future<dynamic> _entries;

  @override
  void load() {
    _entries = widget.api.get('/entries', {
      'kind': widget.isSale ? 'sale' : 'purchase',
      ..._period.range,
    });
  }

  /// Sends the entries on the screen as a spreadsheet.
  Future<void> _export() async {
    setState(() => busy = true);
    try {
      final data = await _entries as Json;
      await shareCsv(
        '${widget.isSale ? 'sales' : 'purchases'}-${_period.fileName}',
        entryRows(data['entries'] as List, isSale: widget.isSale),
      );
    } catch (error) {
      if (mounted) {
        showMessage(
          context,
          error is ApiException ? error : tr('फाइल पठाउन सकिएन।', 'Could not send the file.'),
        );
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => BackdropScaffold(
    appBar: AppBar(
      title: Text(
        widget.isSale ? tr('सबै बेचेको', 'All sales') : tr('सबै किनेको', 'All purchases'),
      ),
    ),
    body: Column(
      children: [
        PeriodPicker(
          period: _period,
          onChanged: (period) => setState(() {
            _period = period;
            load();
          }),
        ),
        Expanded(
          child: Loader(
            future: _entries,
            onRetry: () => setState(load),
            builder: (data) => _list(data as Json),
          ),
        ),
      ],
    ),
    bottomNavigationBar: SaveBar(
      label: tr('लेखापाललाई पठाउने', 'Send to accountant'),
      busy: busy,
      onPressed: _export,
    ),
  );

  Widget _list(Json data) {
    final entries = data['entries'] as List;
    if (entries.isEmpty) {
      return Center(
        child: Text(
          tr(
            'यो अवधिमा केही ${widget.isSale ? 'बेचेको' : 'किनेको'} छैन।',
            'No ${widget.isSale ? 'sales' : 'purchases'} in this period.',
          ),
        ),
      );
    }
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        AmountLine(
          tr(
            'जम्मा ${number(data['count'] as num)} पटक ${widget.isSale ? 'बेचेको' : 'किनेको'}',
            'Total of ${number(data['count'] as num)} ${widget.isSale ? 'sales' : 'purchases'}',
          ),
          data['total'] as num,
          bold: true,
        ),
        if (entries.any((p) => p['voided'] == true))
          Text(tr('रद्द भएका जोडिएका छैनन्।', 'Cancelled ones are not counted.')),
        const Divider(),
        for (final p in entries) _tile(p as Json),
      ],
    );
  }

  Widget _tile(Json entry) {
    final text = Theme.of(context).textTheme;
    final voided = entry['voided'] == true;
    return ListTile(
      contentPadding: const EdgeInsets.symmetric(vertical: 6),
      title: Text(
        '${entry['partyName']}\n${rupees(entry['amount'] as num)}',
        style: text.titleLarge?.copyWith(decoration: voided ? TextDecoration.lineThrough : null),
      ),
      subtitle: Text(
        [
          if (entry['billNumber'] != null)
            tr('बिल नं. ${entry['billNumber']}', 'Bill no. ${entry['billNumber']}')
          else if (!widget.isSale && !voided)
            tr('बिल नं. लेखिएको छैन', 'No bill number'),
          if (entry['note'] != '') entry['note'],
          if (entry['projectName'] != null)
            tr('प्रोजेक्ट: ${entry['projectName']}', 'Project: ${entry['projectName']}'),
          dayLabel(fromApiDate(entry['date'] as String)),
          if (voided) tr('रद्द भयो', 'Cancelled'),
        ].join('\n'),
        style: text.titleMedium,
      ),
      trailing: const Icon(Icons.chevron_right),
      onTap: () => open(
        PartyScreen(
          api: widget.api,
          partyId: entry['partyId'] as int,
          name: entry['partyName'] as String,
        ),
      ),
    );
  }
}

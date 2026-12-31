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
import 'bill_form_screen.dart';
import 'bill_screen.dart';
import 'project_screen.dart';
import '../utils/language.dart';

/// The rows of the accountant's file. Cancelled bills have no amounts, so a column can be summed.
List<List<Object?>> billRows(List<dynamic> bills) => [
  [
    'बिल नं.',
    'मिति (वि.सं.)',
    'मिति (ई.सं.)',
    'ग्राहक',
    'ग्राहकको PAN',
    'जम्मा',
    'छुट',
    'भ्याट',
    'कुल रकम',
    'अवस्था',
  ],
  for (final b in bills)
    [
      b['number'],
      csvDate(b['bsDate'] as String),
      b['date'],
      b['customerName'],
      b['customerPan'],
      for (final key in ['subtotal', 'discount', 'vat', 'total'])
        if (b['voided'] == true) null else b[key],
      if (b['voided'] == true) 'रद्द' else null,
    ],
];

/// The bills of a month or a fiscal year with their totals, the newest first. A tap opens it (or its
/// project), to send, print or cancel.
class BillsScreen extends StatefulWidget {
  const BillsScreen({super.key, required this.api});
  final Api api;

  @override
  State<BillsScreen> createState() => _BillsScreenState();
}

class _BillsScreenState extends State<BillsScreen> with ScreenActions {
  Period _period = Month.of(today);
  late Future<dynamic> _bills;

  @override
  void load() {
    _bills = widget.api.get('/bills', _period.range);
  }

  void _show(Period period) => setState(() {
    _period = period;
    load();
  });

  /// Makes a bill from lines he adds, then shows it, ready to print.
  Future<void> _add() async {
    final id = await Navigator.push(
      context,
      MaterialPageRoute<String>(builder: (_) => BillFormScreen(api: widget.api)),
    );
    if (id != null && mounted) {
      await open(BillScreen(api: widget.api, billId: id));
    }
  }

  /// Sends the bills on the screen as a spreadsheet.
  Future<void> _export() async {
    setState(() => busy = true);
    try {
      final data = await _bills as Json;
      await shareCsv('bills-${_period.fileName}', billRows(data['bills'] as List));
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
      title: Text(tr('बिल', 'Bills')),
      actions: [
        TextButton(
          onPressed: busy ? null : _export,
          child: Text(tr('लेखापाललाई पठाउने', 'Send to accountant')),
        ),
      ],
    ),
    body: Column(
      children: [
        PeriodPicker(period: _period, onChanged: _show),
        Expanded(
          child: Loader(
            future: _bills,
            onRetry: () => setState(load),
            builder: (data) => _list(data as Json),
          ),
        ),
      ],
    ),
    bottomNavigationBar: SaveBar(label: tr('नयाँ बिल', 'New bill'), busy: false, onPressed: _add),
  );

  Widget _list(Json data) {
    final bills = data['bills'] as List;
    if (bills.isEmpty) {
      return Center(
        child: Padding(
          padding: EdgeInsets.all(24),
          child: Text(
            tr(
              'यो अवधिमा कुनै बिल छैन।\nतलको “नयाँ बिल” थिच्नुहोस्।\nसुरु भइसकेको प्रोजेक्टको बिल भने प्रोजेक्ट खोलेर बनाउनुहोस्।',
              'There are no bills in this period.\nTap “New bill” below.\nFor a project that has already started, open it and make its bill there.',
            ),
            textAlign: TextAlign.center,
          ),
        ),
      );
    }
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        AmountLine(
          tr(
            'जम्मा ${number(data['count'] as num)} बिल',
            'Total of ${number(data['count'] as num)} bills',
          ),
          data['total'] as num,
          bold: true,
        ),
        if (data['vat'] != 0) AmountLine(tr('त्यसमा भ्याट', 'VAT included'), data['vat'] as num),
        if (bills.any((b) => b['voided'] == true))
          Text(tr('रद्द भएका बिल जोडिएका छैनन्।', 'Cancelled bills are not counted.')),
        const Divider(),
        for (final b in bills) _tile(b as Json),
      ],
    );
  }

  Widget _tile(Json bill) {
    final text = Theme.of(context).textTheme;
    final voided = bill['voided'] == true;
    return ListTile(
      contentPadding: const EdgeInsets.symmetric(vertical: 6),
      title: Text(
        '${bill['customerName']}\n${rupees(bill['total'] as num)}',
        style: text.titleLarge?.copyWith(decoration: voided ? TextDecoration.lineThrough : null),
      ),
      subtitle: Text(
        [
          tr(
            'बिल नं. ${localDigits(bill['number'] as String)}',
            'Bill no. ${localDigits(bill['number'] as String)}',
          ),
          tr(
            'मिति ${localDigits(bill['bsDate'] as String)}',
            'Date ${localDigits(bill['bsDate'] as String)}',
          ),
          if (voided) tr('रद्द भयो', 'Cancelled'),
        ].join('\n'),
        style: text.titleMedium,
      ),
      trailing: const Icon(Icons.chevron_right),
      onTap: () => open(
        bill['projectId'] == null
            ? BillScreen(api: widget.api, billId: bill['id'] as String)
            : ProjectScreen(
                api: widget.api,
                projectId: bill['projectId'] as String,
                name: bill['projectName'] as String,
              ),
      ),
    );
  }
}

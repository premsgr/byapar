import 'package:material_ui/material_ui.dart';

import '../api/api_client.dart';
import '../utils/format.dart';
import '../widgets/amount_line.dart';
import '../widgets/backdrop_scaffold.dart';
import '../widgets/bill_tile.dart';
import '../widgets/loader.dart';
import '../widgets/screen_actions.dart';
import '../utils/language.dart';

/// A bill that has no project: what is on it, to send, print or cancel.
class BillScreen extends StatefulWidget {
  const BillScreen({super.key, required this.api, required this.billId});
  final Api api;
  final String billId;

  @override
  State<BillScreen> createState() => _BillScreenState();
}

class _BillScreenState extends State<BillScreen> with ScreenActions {
  late Future<dynamic> _bill;

  @override
  void load() {
    _bill = widget.api.get('/bills/${widget.billId}');
  }

  @override
  Widget build(BuildContext context) => BackdropScaffold(
    appBar: AppBar(title: Text(tr('बिल', 'Bill'))),
    body: Loader(
      future: _bill,
      onRetry: () => setState(load),
      builder: (data) => _content(data as Json),
    ),
  );

  Widget _content(Json bill) {
    final discount = bill['discount'] as num;
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Text(bill['customerName'] as String, style: Theme.of(context).textTheme.headlineSmall),
        BillTile(api: widget.api, bill: bill, busy: busy, run: run),
        const SizedBox(height: 16),
        for (final item in bill['items'] as List)
          AmountLine(
            [
              item['name'],
              if (item['code'] != null) item['code'],
              if ((item['size'] ?? '') != '') tr('साइज ${item['size']}', 'Size ${item['size']}'),
              tr(
                '${number(item['quantity'] as num)} वटा',
                '${number(item['quantity'] as num)} pcs',
              ),
            ].join(', '),
            item['amount'] as num,
          ),
        const Divider(),
        AmountLine(tr('जम्मा', 'Subtotal'), bill['subtotal'] as num),
        if (discount > 0) AmountLine(tr('छुट', 'Discount'), -discount),
        if (bill['vat'] != 0)
          AmountLine(
            tr(
              'भ्याट ${number(bill['vatRate'] as num)}%',
              'VAT ${number(bill['vatRate'] as num)}%',
            ),
            bill['vat'] as num,
          ),
        AmountLine(tr('कुल रकम', 'Total'), bill['total'] as num, bold: true),
      ],
    );
  }
}

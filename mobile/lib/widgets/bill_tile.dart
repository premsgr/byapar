import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';
import 'package:printing/printing.dart';

import '../api/api_client.dart';
import '../theme/app_theme.dart';
import '../utils/format.dart';
import 'dialogs.dart';
import '../utils/language.dart';

/// A bill's number, total and date, with buttons to send, print or cancel it.
class BillTile extends StatefulWidget {
  const BillTile({
    super.key,
    required this.api,
    required this.bill,
    required this.busy,
    required this.run,
  });
  final Api api;
  final Json bill;

  /// The screen's own, from ScreenActions, so that it reloads after a cancel.
  final bool busy;
  final Future<void> Function(
    String question,
    String yes,
    Future<dynamic> Function() action, {
    bool danger,
  })
  run;

  @override
  State<BillTile> createState() => _BillTileState();
}

class _BillTileState extends State<BillTile> {
  bool _loading = false;

  /// Fetches the bill's PDF and hands it to Android, to print or to send.
  Future<void> _usePdf(Future<dynamic> Function(Uint8List pdf) use) async {
    setState(() => _loading = true);
    try {
      await use(await widget.api.getBytes('/bills/${widget.bill['id']}/pdf'));
    } catch (error) {
      if (mounted) {
        showMessage(
          context,
          error is ApiException ? error : tr('बिल खोल्न सकिएन।', 'Could not open the bill.'),
        );
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final bill = widget.bill;
    final busy = widget.busy || _loading;
    final voided = bill['voided'] == true;
    // The number is a fiscal year and a count, such as 2083/84-7.
    final name = tr(
      'बिल नं. ${localDigits(bill['number'] as String)}',
      'Bill no. ${localDigits(bill['number'] as String)}',
    );
    // Only a bill without a project comes with its items, and only that one took pieces from stock.
    final stock = bill['items'] == null
        ? ''
        : tr(
            '\nस्टकबाट घटेको सामान पनि स्टकमा फर्किन्छ।',
            '\nThe pieces taken from stock are put back too.',
          );
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '$name, ${rupees(bill['total'] as num)}',
            style: text.titleMedium?.copyWith(
              decoration: voided ? TextDecoration.lineThrough : null,
            ),
          ),
          if (bill['vat'] != 0)
            Text(
              tr(
                'भ्याट ${rupees(bill['vat'] as num)} सहित',
                'Includes VAT ${rupees(bill['vat'] as num)}',
              ),
            ),
          Text(dayLabel(fromApiDate(bill['date'] as String))),
          if (voided) Text(tr('रद्द भयो', 'Cancelled')),
          Wrap(
            spacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              if (!voided)
                FilledButton.tonalIcon(
                  onPressed: busy
                      ? null
                      : () => _usePdf(
                          (pdf) => Printing.sharePdf(
                            bytes: pdf,
                            filename: 'bill-${(bill['number'] as String).replaceAll('/', '-')}.pdf',
                          ),
                        ),
                  icon: const Icon(Icons.send),
                  label: Text(tr('पठाउने', 'Send')),
                ),
              TextButton.icon(
                onPressed: busy
                    ? null
                    : () => _usePdf(
                        (pdf) => Printing.layoutPdf(name: name, onLayout: (_) async => pdf),
                      ),
                icon: const Icon(Icons.print),
                label: Text(tr('हेर्ने / छाप्ने', 'View / print')),
              ),
              if (!voided)
                TextButton(
                  style: dangerText,
                  onPressed: busy
                      ? null
                      : () => widget.run(
                          tr(
                            '$name रद्द गर्ने?\nबिलसँगै ग्राहकको हिसाबमा चढेको रकम पनि हट्छ।$stock',
                            "Cancel $name?\nThe amount it added to the customer's balance is removed too.$stock",
                          ),
                          tr('हो, रद्द', 'Yes, cancel it'),
                          () => widget.api.post('/bills/${bill['id']}/void'),
                          danger: true,
                        ),
                  child: Text(tr('रद्द गर्ने', 'Cancel it')),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

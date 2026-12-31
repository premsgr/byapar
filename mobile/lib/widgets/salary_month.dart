import 'package:material_ui/material_ui.dart';

import '../api/api_client.dart';
import '../utils/format.dart';
import '../utils/language.dart';

Map<String, String> get paymentKinds => {
  'advance': tr('पेस्की', 'Advance'),
  'expense': tr('पेस्की', 'Advance'), // Older apps still record it. It is the same thing.
  'salary': tr('तलब दिएको', 'Salary paid'),
};

/// How one month's salary was worked out, with its payments and attendance.
/// Without the actions it is worded for the employee and only to read.
class SalaryMonth extends StatelessWidget {
  const SalaryMonth({
    super.key,
    required this.data,
    this.title,
    this.busy = false,
    this.onPay,
    this.onCancel,
  });

  final Json data;
  final String? title;
  final bool busy;
  final void Function(double due)? onPay;
  final void Function(Json payment)? onCancel;

  @override
  Widget build(BuildContext context) {
    final isMine = onCancel == null;
    final text = Theme.of(context).textTheme;
    final salary = data['salary'] as Json;
    final due = (salary['due'] as num).toDouble();
    final carried = salary['carried'] as num;
    final overtime = salary['overtime'] as num;

    Widget line(String label, String value) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        spacing: 12,
        children: [
          Expanded(child: Text(label, style: text.titleMedium)),
          Text(value, style: text.titleMedium),
        ],
      ),
    );
    Widget heading(String label) => Padding(
      padding: const EdgeInsets.only(top: 28, bottom: 4),
      child: Text(label, style: text.titleLarge),
    );

    return ListView(
      padding: const EdgeInsets.all(20),
      children: [
        if (title != null) Text(title!, style: text.titleMedium),
        Text(
          isMine && due >= 0
              ? tr('पाउन बाँकी ${rupees(due)}', 'To receive ${rupees(due)}')
              : balanceLabel(due),
          style: text.headlineMedium,
        ),
        const SizedBox(height: 16),
        if (carried != 0)
          line(
            carried < 0
                ? tr('अघिल्लो बढी लगेको', 'Overpaid earlier')
                : isMine
                ? tr('अघिल्लो पाउन बाँकी', 'Still to receive from before')
                : tr('अघिल्लो दिन बाँकी', 'Still to pay from before'),
            '${carried > 0 ? '+' : '−'} ${rupees(carried.abs())}',
          ),
        line(
          tr(
            'काम (${number(salary['hours'] as num)} घण्टा)',
            'Work (${number(salary['hours'] as num)} hours)',
          ),
          '+ ${rupees(salary['earned'] as num)}',
        ),
        if (overtime > 0)
          Text(
            tr(
              'यसमा थप काम ${number(overtime)} घण्टा',
              'Includes ${number(overtime)} hours of overtime',
            ),
          ),
        for (final MapEntry(:key, :value) in {
          tr('पेस्की', 'Advance'): (salary['advance'] as num) + (salary['expense'] as num),
          isMine ? tr('तलब पाएको', 'Salary received') : tr('तलब दिएको', 'Salary paid'):
              salary['paid'] as num,
        }.entries)
          if (value > 0) line(key, '− ${rupees(value)}'),
        const SizedBox(height: 16),
        if (due > 0 && onPay != null)
          FilledButton(
            onPressed: busy ? null : () => onPay!(due),
            child: Text(tr('तलब दिने', 'Pay salary')),
          ),
        if ((data['payments'] as List).isNotEmpty)
          heading(isMine ? tr('पाएको पैसा', 'Money received') : tr('दिएको पैसा', 'Money given')),
        for (final p in data['payments'] as List)
          ListTile(
            contentPadding: EdgeInsets.zero,
            title: Text(
              tr(
                '${isMine && p['kind'] == 'salary' ? 'तलब पाएको' : paymentKinds[p['kind']]} ${rupees(p['amount'] as num)}',
                '${isMine && p['kind'] == 'salary' ? 'Salary received' : paymentKinds[p['kind']]} ${rupees(p['amount'] as num)}',
              ),
              style: p['voided'] == true
                  ? const TextStyle(decoration: TextDecoration.lineThrough)
                  : null,
            ),
            subtitle: Text(
              [
                dayLabel(fromApiDate(p['paidOn'] as String)),
                if ((p['note'] as String).isNotEmpty) p['note'] as String,
              ].join('\n'),
            ),
            trailing: p['voided'] == true
                ? Text(tr('रद्द भयो', 'Cancelled'))
                : isMine
                ? null
                : TextButton(
                    onPressed: busy ? null : () => onCancel!(p as Json),
                    child: Text(tr('रद्द', 'Cancel it')),
                  ),
          ),
        if ((data['days'] as List).isNotEmpty) heading(tr('हाजिरी', 'Attendance')),
        for (final d in data['days'] as List)
          line(
            dayLabel(fromApiDate(d['date'] as String)),
            d['hours'] == 0
                ? tr('आएन', 'Absent')
                : tr('${number(d['hours'] as num)} घण्टा', '${number(d['hours'] as num)} hours'),
          ),
      ],
    );
  }
}

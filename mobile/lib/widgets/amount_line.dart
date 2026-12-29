import 'package:material_ui/material_ui.dart';

import '../utils/format.dart';

/// A label on the left and its amount on the right.
class AmountLine extends StatelessWidget {
  const AmountLine(this.label, this.amount, {super.key, this.bold = false});

  final String label;
  final num amount;
  final bool bold;

  @override
  Widget build(BuildContext context) {
    final style = Theme.of(context).textTheme.titleMedium
        ?.copyWith(fontWeight: bold ? FontWeight.w700 : null);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        spacing: 12,
        children: [
          Expanded(child: Text(label, style: style)),
          Text(rupees(amount), style: style),
        ],
      ),
    );
  }
}

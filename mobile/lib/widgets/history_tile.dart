import 'package:material_ui/material_ui.dart';

import '../api/api_client.dart';
import '../theme/app_theme.dart';
import '../utils/format.dart';
import '../utils/language.dart';

/// Something recorded earlier, with its note and date. A cancelled one stays, struck through.
class HistoryTile extends StatelessWidget {
  const HistoryTile({super.key, required this.label, required this.row, required this.onCancel});

  final String label;
  final Json row;
  final VoidCallback? onCancel;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final voided = row['voided'] == true;
    return Card(
      child: ListTile(
        title: Text(
          label,
          style: text.titleMedium?.copyWith(decoration: voided ? TextDecoration.lineThrough : null),
        ),
        subtitle: Text(
          [
            if (row['projectName'] != null)
              tr('प्रोजेक्ट: ${row['projectName']}', 'Project: ${row['projectName']}'),
            if (row['note'] != '') row['note'],
            dayLabel(fromApiDate(row['date'] as String)),
            if (voided) tr('रद्द भयो', 'Cancelled'),
          ].join('\n'),
          style: text.bodyLarge,
        ),
        trailing: voided
            ? null
            : TextButton(
                style: dangerText,
                onPressed: onCancel,
                child: Text(tr('रद्द गर्ने', 'Cancel it')),
              ),
      ),
    );
  }
}

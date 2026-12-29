import 'package:material_ui/material_ui.dart';

import '../utils/format.dart';
import 'arrow_picker.dart';
import '../utils/language.dart';

/// Chooses a month or a whole fiscal year, up to the current one.
class PeriodPicker extends StatelessWidget {
  const PeriodPicker({super.key, required this.period, required this.onChanged});

  final Period period;
  final ValueChanged<Period> onChanged;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 12,
      children: [
        SegmentedButton(
          showSelectedIcon: false,
          segments: [
            ButtonSegment(value: false, label: Text(tr('महिना', 'Month'))),
            ButtonSegment(value: true, label: Text(tr('आर्थिक वर्ष', 'Fiscal year'))),
          ],
          selected: {period is FiscalYear},
          onSelectionChanged: (value) =>
              onChanged(value.first ? FiscalYear.of(today) : Month.of(today)),
        ),
        ArrowPicker(
          label: period.label,
          onBack: () => onChanged(period.previous),
          onForward: period.isCurrent ? null : () => onChanged(period.next),
        ),
      ],
    ),
  );
}

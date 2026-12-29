import 'package:material_ui/material_ui.dart';
import 'package:nepali_utils/nepali_utils.dart' show NepaliDateTime;

import '../utils/format.dart';
import '../utils/language.dart';

/// A label between a back and a forward arrow. A null callback disables that arrow.
class ArrowPicker extends StatelessWidget {
  const ArrowPicker({
    super.key,
    required this.label,
    required this.onBack,
    required this.onForward,
  });

  ArrowPicker.day({
    super.key,
    required NepaliDateTime day,
    required ValueChanged<NepaliDateTime> onChanged,
  }) : label = day == today ? tr('आज, ${dayLabel(day)}', 'Today, ${dayLabel(day)}') : dayLabel(day),
       onBack = (() => onChanged(addDays(day, -1))),
       onForward = day.isBefore(today) ? (() => onChanged(addDays(day, 1))) : null;

  final String label;
  final VoidCallback? onBack;
  final VoidCallback? onForward;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      IconButton.filledTonal(
        onPressed: onBack,
        tooltip: tr('अघिल्लो', 'Previous'),
        iconSize: 32,
        icon: const Icon(Icons.chevron_left),
      ),
      Expanded(
        child: Text(
          label,
          textAlign: TextAlign.center,
          style: Theme.of(context).textTheme.titleLarge,
        ),
      ),
      IconButton.filledTonal(
        onPressed: onForward,
        tooltip: tr('पछिल्लो', 'Next'),
        iconSize: 32,
        icon: const Icon(Icons.chevron_right),
      ),
    ],
  );
}

/// Chooses a day after today, with buttons for the usual waits so that a far one needs few taps.
class FutureDayPicker extends StatelessWidget {
  const FutureDayPicker({super.key, required this.day, required this.onChanged});
  final NepaliDateTime day;
  final ValueChanged<NepaliDateTime> onChanged;

  @override
  Widget build(BuildContext context) => Column(
    spacing: 12,
    children: [
      ArrowPicker(
        label: dayLabel(day),
        onBack: day.isAfter(addDays(today, 1)) ? () => onChanged(addDays(day, -1)) : null,
        onForward: () => onChanged(addDays(day, 1)),
      ),
      Wrap(
        spacing: 8,
        runSpacing: 8,
        alignment: WrapAlignment.center,
        children: [
          for (final days in const [7, 15, 30])
            OutlinedButton(
              onPressed: () => onChanged(addDays(today, days)),
              child: Text(tr('${number(days)} दिनपछि', 'In ${number(days)} days')),
            ),
        ],
      ),
    ],
  );
}

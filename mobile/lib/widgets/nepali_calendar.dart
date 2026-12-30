import 'package:material_ui/material_ui.dart';
import 'package:nepali_utils/nepali_utils.dart' show NepaliDateTime;

import '../utils/format.dart';
import 'arrow_picker.dart';

/// Shows a Nepali month to choose a day from, up to today. Null when closed without a choice.
Future<NepaliDateTime?> pickDay(BuildContext context, NepaliDateTime day) {
  var month = Month.of(day);
  return showModalBottomSheet<NepaliDateTime>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    builder: (context) => StatefulBuilder(
      builder: (context, setState) => SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(8, 0, 8, 12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ArrowPicker(
                label: month.label,
                onBack: () => setState(() => month = month.previous),
                onForward: month.isCurrent ? null : () => setState(() => month = month.next),
              ),
              const SizedBox(height: 12),
              _days(context, month, day),
            ],
          ),
        ),
      ),
    ),
  );
}

Widget _days(BuildContext context, Month month, NepaliDateTime chosen) {
  final sunday = addDays(month.firstDay, 1 - month.firstDay.weekday);
  return Column(
    children: [
      Row(
        children: [
          for (var i = 0; i < 7; i++)
            Expanded(
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(shortWeekday(addDays(sunday, i))),
              ),
            ),
        ],
      ),
      // Always six weeks, so that the arrows stay in place from month to month.
      for (var week = 0; week < 6; week++)
        Row(
          children: [
            for (var i = 0; i < 7; i++)
              Expanded(child: _day(context, addDays(sunday, week * 7 + i), month, chosen)),
          ],
        ),
    ],
  );
}

Widget _day(BuildContext context, NepaliDateTime day, Month month, NepaliDateTime chosen) {
  if (day.month != month.month) return const SizedBox(height: 52);
  final colours = Theme.of(context).colorScheme;
  final isChosen = day == chosen;
  return Semantics(
    selected: isChosen,
    child: TextButton(
      style: TextButton.styleFrom(
        padding: EdgeInsets.zero,
        minimumSize: const Size(0, 52),
        backgroundColor: isChosen ? colours.primary : null,
        foregroundColor: isChosen ? colours.onPrimary : colours.onSurface,
        side: day == today ? BorderSide(color: colours.primary, width: 2) : null,
      ),
      onPressed: day.isAfter(today) ? null : () => Navigator.pop(context, day),
      child: FittedBox(
        fit: BoxFit.scaleDown,
        child: Text(number(day.day), semanticsLabel: dayLabel(day)),
      ),
    ),
  );
}

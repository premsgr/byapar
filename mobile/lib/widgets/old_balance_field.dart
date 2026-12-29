import 'package:material_ui/material_ui.dart';

import '../utils/format.dart';
import '../utils/language.dart';

/// The balance copied from the notebook: an amount, and who owes it.
class OldBalanceField extends StatelessWidget {
  const OldBalanceField({
    super.key,
    required this.controller,
    required this.theyOweLabel,
    required this.weOweLabel,
    required this.weOwe,
    required this.onChanged,
  });

  final TextEditingController controller;
  final String theyOweLabel;
  final String weOweLabel;
  final bool weOwe;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    spacing: 12,
    children: [
      TextField(
        controller: controller,
        keyboardType: const TextInputType.numberWithOptions(decimal: true),
        decoration: InputDecoration(
          labelText: tr('कापीको पुरानो हिसाब', 'Old balance from the notebook'),
          prefixText: rupeeSign,
          helperText: tr(
            'एप सुरु गर्नु अघिको बाँकी। नभए खाली छोड्नुहोस्।',
            'What was owed before the app was used. Leave empty if none.',
          ),
          helperMaxLines: 2,
        ),
      ),
      SegmentedButton(
        segments: [
          ButtonSegment(value: false, label: Text(theyOweLabel)),
          ButtonSegment(value: true, label: Text(weOweLabel)),
        ],
        selected: {weOwe},
        onSelectionChanged: (value) => onChanged(value.first),
      ),
    ],
  );
}

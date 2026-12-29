import 'package:material_ui/material_ui.dart';

import '../utils/language.dart';

/// Changes between Nepali and English, for the dark header.
class LanguageSwitch extends StatelessWidget {
  const LanguageSwitch({super.key});

  @override
  Widget build(BuildContext context) {
    final colours = Theme.of(context).colorScheme;
    Widget part(String label, bool chosen) => Container(
      constraints: const BoxConstraints(minWidth: 38, minHeight: 34),
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: chosen ? colours.onPrimary : null,
        borderRadius: BorderRadius.circular(7),
      ),
      child: Text(
        label,
        textScaler: TextScaler.noScaling,
        style: TextStyle(
          fontSize: 15,
          fontWeight: FontWeight.w700,
          color: chosen ? colours.primary : colours.onPrimary,
        ),
      ),
    );
    return Tooltip(
      message: tr('Change to English', 'नेपालीमा हेर्ने'),
      child: InkWell(
        borderRadius: BorderRadius.circular(10),
        onTap: () => setEnglish(!isEnglish.value),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 7),
          child: DecoratedBox(
            decoration: BoxDecoration(
              border: Border.all(color: colours.onPrimary.withValues(alpha: 0.6)),
              borderRadius: BorderRadius.circular(8),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [part('ने', !isEnglish.value), part('EN', isEnglish.value)],
            ),
          ),
        ),
      ),
    );
  }
}

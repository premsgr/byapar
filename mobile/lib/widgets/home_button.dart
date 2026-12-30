import 'package:material_ui/material_ui.dart';

/// Shows [children] two in a row, each pair equally high.
class HomeGrid extends StatelessWidget {
  const HomeGrid({super.key, required this.children});
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Column(
    spacing: 12,
    children: [
      for (var i = 0; i < children.length; i += 2)
        IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 12,
            children: [
              Expanded(child: children[i]),
              Expanded(child: i + 1 < children.length ? children[i + 1] : const SizedBox()),
            ],
          ),
        ),
    ],
  );
}

/// A card on a home screen that opens another screen.
class HomeButton extends StatelessWidget {
  const HomeButton(this.icon, this.label, this.onTap, {super.key, this.count = 0, this.alert});
  final IconData icon;
  final String label;
  final VoidCallback onTap;

  /// How many things wait there. Nothing is shown for 0.
  final int count;

  /// Something he still has to do there.
  final String? alert;

  @override
  Widget build(BuildContext context) {
    final colours = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    return Card(
      margin: EdgeInsets.zero,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 14, 14, 0),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(9),
                    decoration: BoxDecoration(
                      color: colours.primaryContainer,
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Icon(icon, size: 24, color: colours.primary),
                  ),
                  const Spacer(),
                  if (count > 0)
                    Badge.count(count: count, largeSize: 24, textStyle: text.labelLarge),
                  if (alert != null)
                    Icon(Icons.notifications_active, color: colours.error, size: 26),
                ],
              ),
              const SizedBox(height: 12),
              Text(label, style: text.titleLarge),
              if (alert != null)
                Text(
                  alert!,
                  style: text.bodyMedium?.copyWith(
                    color: colours.error,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              // The bottom margin. It gives way when a font that loads late makes the text taller.
              const Flexible(child: SizedBox(height: 14)),
            ],
          ),
        ),
      ),
    );
  }
}

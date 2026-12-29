import 'package:material_ui/material_ui.dart';

/// The one main button at the bottom of a screen.
class SaveBar extends StatelessWidget {
  const SaveBar({super.key, required this.label, required this.busy, required this.onPressed});

  final String label;
  final bool busy;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) => SafeArea(
    minimum: const EdgeInsets.all(16),
    child: FilledButton(
      onPressed: busy ? null : onPressed,
      child: busy
          ? const SizedBox.square(dimension: 24, child: CircularProgressIndicator(strokeWidth: 3))
          : Text(label),
    ),
  );
}

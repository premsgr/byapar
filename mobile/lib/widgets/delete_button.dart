import 'package:material_ui/material_ui.dart';

import '../theme/app_theme.dart';

/// A red bin. [tooltip] says what it removes, also to a screen reader.
class DeleteButton extends StatelessWidget {
  const DeleteButton({super.key, required this.tooltip, required this.onPressed});
  final String tooltip;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) => IconButton(
    style: dangerIcon,
    tooltip: tooltip,
    onPressed: onPressed,
    icon: const Icon(Icons.delete_outline),
  );
}

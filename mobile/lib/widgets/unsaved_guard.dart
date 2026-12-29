import 'package:material_ui/material_ui.dart';

import 'dialogs.dart';
import '../utils/language.dart';

/// True when nothing is unsaved, or he agrees to lose it.
Future<bool> mayLeave(BuildContext context, {required bool changed}) async =>
    !changed ||
    await confirm(
      context,
      tr('सेभ नगरी जाने हो?', 'Leave without saving?'),
      yes: tr('हो, जाने', 'Yes, leave'),
    );

/// Asks before the back button throws away typed work. While [busy], going back does nothing.
class UnsavedGuard extends StatelessWidget {
  const UnsavedGuard({super.key, required this.isChanged, required this.busy, required this.child});

  final bool Function() isChanged;
  final bool busy;
  final Widget child;

  @override
  Widget build(BuildContext context) => PopScope<Object?>(
    canPop: false,
    onPopInvokedWithResult: (didPop, _) async {
      if (didPop || busy) return;
      if (await mayLeave(context, changed: isChanged()) && context.mounted) {
        Navigator.pop(context);
      }
    },
    child: child,
  );
}

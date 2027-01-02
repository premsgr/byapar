import 'package:material_ui/material_ui.dart';

import 'dialogs.dart';
import '../utils/language.dart';

/// For screens that show loaded data and open other screens or act on it.
mixin ScreenActions<T extends StatefulWidget> on State<T> {
  bool busy = false;

  /// Starts loading the data again. Give it a block body: see mobile/CLAUDE.md.
  void load();

  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> open(Widget screen) async {
    await Navigator.push(context, MaterialPageRoute<Object?>(builder: (_) => screen));
    if (mounted) setState(load);
  }

  /// Asks first, then runs [action], reports how it went and reloads.
  Future<void> run(
    String question,
    String yes,
    Future<dynamic> Function() action, {
    bool danger = false,
  }) async {
    if (!await confirm(context, question, yes: yes, danger: danger) || !mounted) return;
    setState(() => busy = true);
    try {
      await action();
      if (mounted) showMessage(context, tr('सेभ भयो', 'Saved'));
    } catch (error) {
      if (mounted) showMessage(context, error);
    } finally {
      if (mounted) {
        setState(() {
          busy = false;
          load();
        });
      }
    }
  }
}

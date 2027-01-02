import 'package:material_ui/material_ui.dart';

import '../api/api_client.dart';
import '../theme/app_theme.dart';
import '../utils/format.dart';
import '../utils/language.dart';

void showMessage(BuildContext context, Object message) => ScaffoldMessenger.of(context)
  ..hideCurrentSnackBar()
  ..showSnackBar(SnackBar(content: Text('$message')));

/// With [danger] the yes button is red: for cancelling, removing or declining.
Future<bool> confirm(
  BuildContext context,
  String question, {
  required String yes,
  bool danger = false,
}) async =>
    await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        content: Text(question, style: Theme.of(context).textTheme.titleLarge),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: Text(tr('होइन', 'No'))),
          FilledButton(
            style: danger ? dangerFilled : null,
            onPressed: () => Navigator.pop(context, true),
            child: Text(yes),
          ),
        ],
      ),
    ) ??
    false;

Future<void> signOut(BuildContext context, Api api) async {
  final question = tr('बाहिर निस्कने?', 'Sign out?');
  if (!await confirm(context, question, yes: tr('हो, निस्कने', 'Yes, sign out'))) return;
  await api.endSession();
}

/// Asks for a short text. Null when closed without an answer.
Future<String?> askText(BuildContext context, String title, {String initial = ''}) {
  final field = TextEditingController(text: initial);
  return showDialog<String>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text(title),
      content: TextField(
        controller: field,
        autofocus: true,
        maxLength: 50,
        decoration: const InputDecoration(counterText: ''),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: Text(tr('बन्द', 'Close'))),
        FilledButton(
          onPressed: () => Navigator.pop(context, field.text.trim()),
          child: Text(tr('ठीक छ', 'OK')),
        ),
      ],
    ),
  );
}

/// Asks for one number. Null when closed without an answer.
Future<double?> askNumber(
  BuildContext context,
  String title, {
  double? initial,
  required double max,
}) {
  final field = TextEditingController(text: initial == null ? '' : number(initial));
  return showDialog<double>(
    context: context,
    builder: (context) {
      String? error;
      return StatefulBuilder(
        builder: (context, setState) => AlertDialog(
          title: Text(title),
          content: TextField(
            controller: field,
            autofocus: true,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: InputDecoration(errorText: error),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(context), child: Text(tr('बन्द', 'Close'))),
            FilledButton(
              onPressed: () {
                final value = parseNumber(field.text);
                if (value == null || value < 0 || value > max) {
                  setState(
                    () => error = tr(
                      '० देखि ${number(max)} सम्म लेख्नुहोस्',
                      'Enter 0 to ${number(max)}',
                    ),
                  );
                } else {
                  Navigator.pop(context, value);
                }
              },
              child: Text(tr('ठीक छ', 'OK')),
            ),
          ],
        ),
      );
    },
  );
}

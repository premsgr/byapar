import 'package:material_ui/material_ui.dart';

import '../api/api_client.dart';
import '../utils/format.dart';
import '../widgets/backdrop_scaffold.dart';
import '../widgets/dialogs.dart';
import '../widgets/save_bar.dart';
import '../widgets/unsaved_guard.dart';
import '../utils/language.dart';

/// An employee asks the owner for an advance.
class AskAdvanceScreen extends StatefulWidget {
  const AskAdvanceScreen({super.key, required this.api});
  final Api api;

  @override
  State<AskAdvanceScreen> createState() => _AskAdvanceScreenState();
}

class _AskAdvanceScreenState extends State<AskAdvanceScreen> {
  final _id = newId();
  final _amount = TextEditingController();
  final _note = TextEditingController();
  bool _busy = false;

  @override
  void dispose() {
    _amount.dispose();
    _note.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final amount = parseNumber(_amount.text);
    if (amount == null || amount <= 0) {
      return showMessage(context, tr('रकम लेख्नुहोस्', 'Enter the amount'));
    }
    if (!await confirm(
      context,
      tr(
        'मालिकसँग ${rupees(amount)} पेस्की माग्ने?',
        'Ask the owner for an advance of ${rupees(amount)}?',
      ),
      yes: tr('हो, माग्ने', 'Yes, ask'),
    )) {
      return;
    }
    if (!mounted) return;
    setState(() => _busy = true);
    try {
      await widget.api.post('/me/advances', {
        'id': _id,
        'amount': amount,
        'note': _note.text.trim(),
      });
      if (!mounted) return;
      showMessage(context, tr('माग पठाइयो', 'Request sent'));
      Navigator.pop(context);
    } catch (error) {
      if (!mounted) return;
      setState(() => _busy = false);
      showMessage(context, error);
    }
  }

  @override
  Widget build(BuildContext context) => UnsavedGuard(
    isChanged: () => _amount.text.isNotEmpty || _note.text.isNotEmpty,
    busy: _busy,
    child: BackdropScaffold(
      appBar: AppBar(title: Text(tr('पेस्की माग्ने', 'Ask for an advance'))),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          TextField(
            controller: _amount,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            style: Theme.of(context).textTheme.headlineMedium,
            decoration: InputDecoration(labelText: tr('रकम', 'Amount'), prefixText: rupeeSign),
          ),
          const SizedBox(height: 20),
          TextField(
            controller: _note,
            maxLength: 200,
            decoration: InputDecoration(
              labelText: tr('केका लागि? (नलेखे पनि हुन्छ)', 'What is it for? (optional)'),
            ),
          ),
          Text(
            tr(
              'मालिकले पैसा दिएपछि मात्र तलबबाट काटिन्छ।',
              'It is taken from your salary only after the owner gives the money.',
            ),
          ),
        ],
      ),
      bottomNavigationBar: SaveBar(
        label: tr('माग पठाउने', 'Send request'),
        busy: _busy,
        onPressed: _save,
      ),
    ),
  );
}

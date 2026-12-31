import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../api/api_client.dart';
import '../utils/format.dart';
import '../widgets/backdrop_scaffold.dart';
import '../widgets/dialogs.dart';
import '../widgets/save_bar.dart';
import '../widgets/unsaved_guard.dart';
import '../utils/language.dart';

/// Changes the PIN of whoever is signed in.
class ChangePinScreen extends StatefulWidget {
  const ChangePinScreen({super.key, required this.api});
  final Api api;

  @override
  State<ChangePinScreen> createState() => _ChangePinScreenState();
}

class _ChangePinScreenState extends State<ChangePinScreen> {
  final _old = TextEditingController();
  final _new = TextEditingController();
  final _again = TextEditingController();
  bool _busy = false;

  @override
  void dispose() {
    for (final field in [_old, _new, _again]) {
      field.dispose();
    }
    super.dispose();
  }

  Future<void> _save() async {
    final [oldPin, pin, again] = [
      for (final field in [_old, _new, _again]) englishDigits(field.text.trim()),
    ];
    if (oldPin.isEmpty) {
      return showMessage(context, tr('अहिलेको पिन लेख्नुहोस्', 'Enter your current PIN'));
    }
    if (!RegExp(r'^[0-9]{6}$').hasMatch(pin)) {
      return showMessage(context, tr('पिन ६ अंकको हुन्छ', 'A PIN has 6 digits'));
    }
    if (pin != again) {
      return showMessage(
        context,
        tr('नयाँ पिन दुई ठाउँमा एउटै भएन', 'The two new PINs do not match'),
      );
    }
    setState(() => _busy = true);
    try {
      await widget.api.put('/me/pin', {'oldPin': oldPin, 'pin': pin});
      if (!mounted) return;
      showMessage(context, tr('पिन फेरियो', 'PIN changed'));
      Navigator.pop(context);
    } catch (error) {
      if (!mounted) return;
      setState(() => _busy = false);
      showMessage(context, error);
    }
  }

  @override
  Widget build(BuildContext context) => UnsavedGuard(
    isChanged: () => [_old, _new, _again].any((field) => field.text.isNotEmpty),
    busy: _busy,
    child: BackdropScaffold(
      appBar: AppBar(title: Text(tr('पिन फेर्ने', 'Change PIN'))),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          _field(_old, tr('अहिलेको पिन', 'Current PIN')),
          _field(_new, tr('नयाँ पिन (६ अंक)', 'New PIN (6 digits)')),
          _field(_again, tr('नयाँ पिन फेरि लेख्नुहोस्', 'New PIN again')),
          Text(
            widget.api.isEmployee
                ? tr(
                    'अहिलेको पिन बिर्सनुभयो भने मालिकलाई नयाँ राख्न भन्नुहोस्।',
                    'If you forgot your current PIN, ask the owner to set a new one.',
                  )
                : tr(
                    'अहिलेको पिन बिर्सनुभयो भने एप राखिदिने मान्छेलाई भन्नुहोस्।',
                    'If you forgot your current PIN, ask the person who set up the app.',
                  ),
          ),
        ],
      ),
      bottomNavigationBar: SaveBar(
        label: tr('सेभ गर्नुहोस्', 'Save'),
        busy: _busy,
        onPressed: _save,
      ),
    ),
  );

  Widget _field(TextEditingController controller, String label) => Padding(
    padding: const EdgeInsets.only(bottom: 20),
    child: TextField(
      controller: controller,
      obscureText: true,
      keyboardType: TextInputType.number,
      inputFormatters: [LengthLimitingTextInputFormatter(6)],
      decoration: InputDecoration(labelText: label),
    ),
  );
}

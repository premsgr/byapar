import 'package:material_ui/material_ui.dart';

import '../api/api_client.dart';
import '../utils/format.dart';
import '../widgets/backdrop_scaffold.dart';
import '../widgets/dialogs.dart';
import '../widgets/old_balance_field.dart';
import '../widgets/save_bar.dart';
import '../widgets/unsaved_guard.dart';
import '../utils/language.dart';

/// Adds or changes a customer or supplier. Closes with the saved party.
class PartyFormScreen extends StatefulWidget {
  const PartyFormScreen({super.key, required this.api, this.party, this.name = ''});
  final Api api;
  final Json? party;

  /// A name already typed in the search box.
  final String name;

  @override
  State<PartyFormScreen> createState() => _PartyFormScreenState();
}

class _PartyFormScreenState extends State<PartyFormScreen> {
  late final _old = widget.party;
  late final num _oldBalance = _old?['openingBalance'] as num? ?? 0;
  late final _name = TextEditingController(text: _old?['name'] as String? ?? widget.name);
  late final _phone = TextEditingController(text: _old?['phone'] as String?);
  late final _pan = TextEditingController(text: _old?['pan'] as String?);
  late final _balance = TextEditingController(
    text: _oldBalance == 0 ? '' : number(_oldBalance.abs()),
  );
  late bool _weOwe = _oldBalance < 0;
  bool _busy = false;

  String get _typed => [_name.text, _phone.text, _pan.text, _balance.text, _weOwe].join('\n');
  late final String _before;

  @override
  void initState() {
    super.initState();
    _before = _typed;
  }

  @override
  void dispose() {
    for (final field in [_name, _phone, _pan, _balance]) {
      field.dispose();
    }
    super.dispose();
  }

  Future<void> _save() async {
    final balance = _balance.text.trim().isEmpty ? 0.0 : parseNumber(_balance.text);
    if (_name.text.trim().isEmpty) {
      return showMessage(context, tr('नाम लेख्नुहोस्', 'Enter the name'));
    }
    final pan = englishDigits(_pan.text.trim());
    if (pan.isNotEmpty && !isPan(pan)) {
      return showMessage(context, tr('PAN नम्बर ९ अंकको हुन्छ', 'A PAN has 9 digits'));
    }
    if (balance == null || balance < 0) {
      return showMessage(context, tr('पुरानो हिसाब मिलेन', 'The old balance is not valid'));
    }

    setState(() => _busy = true);
    final body = {
      'name': _name.text.trim(),
      'phone': _phone.text.trim(),
      'pan': pan,
      'openingBalance': _weOwe ? 0 - balance : balance,
    };
    try {
      final party = _old == null
          ? await widget.api.post('/parties', body)
          : await widget.api.patch('/parties/${_old['id']}', body);
      if (mounted) Navigator.pop(context, party as Json);
    } catch (error) {
      if (!mounted) return;
      setState(() => _busy = false);
      showMessage(context, error);
    }
  }

  @override
  Widget build(BuildContext context) => UnsavedGuard(
    isChanged: () => _typed != _before,
    busy: _busy,
    child: BackdropScaffold(
      appBar: AppBar(
        title: Text(
          _old == null
              ? tr('नयाँ ग्राहक / साहु', 'New customer / supplier')
              : tr('ग्राहक / साहु', 'Customer / supplier'),
        ),
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          TextField(
            controller: _name,
            maxLength: 100,
            decoration: InputDecoration(labelText: tr('नाम', 'Name'), counterText: ''),
          ),
          const SizedBox(height: 20),
          TextField(
            controller: _phone,
            maxLength: 20,
            keyboardType: TextInputType.phone,
            decoration: InputDecoration(
              labelText: tr('फोन (नलेखे पनि हुन्छ)', 'Phone (optional)'),
              counterText: '',
            ),
          ),
          const SizedBox(height: 20),
          TextField(
            controller: _pan,
            maxLength: 9,
            keyboardType: TextInputType.number,
            decoration: InputDecoration(
              labelText: tr('PAN नम्बर (नलेखे पनि हुन्छ)', 'PAN (optional)'),
              counterText: '',
            ),
          ),
          const SizedBox(height: 20),
          OldBalanceField(
            controller: _balance,
            theyOweLabel: tr('पाउनु छ', 'They owe us'),
            weOweLabel: tr('दिनु छ', 'We owe them'),
            weOwe: _weOwe,
            onChanged: (value) => setState(() => _weOwe = value),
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
}

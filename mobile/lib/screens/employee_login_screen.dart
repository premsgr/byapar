import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../api/api_client.dart';
import '../theme/app_theme.dart';
import '../utils/format.dart';
import '../widgets/backdrop_scaffold.dart';
import '../widgets/dialogs.dart';
import '../widgets/save_bar.dart';
import '../widgets/unsaved_guard.dart';
import '../utils/language.dart';

/// What the login screen changed. The phone is null when the login was taken away.
typedef EmployeeLogin = ({String? phone});

/// Lets an employee use the app, changes their PIN, or takes the login away.
class EmployeeLoginScreen extends StatefulWidget {
  const EmployeeLoginScreen({
    super.key,
    required this.api,
    required this.employeeId,
    required this.name,
    required this.loginPhone,
    required this.phone,
  });
  final Api api;
  final int employeeId;
  final String name;

  /// Null when there is no login yet.
  final String? loginPhone;

  /// Their usual phone, to start with.
  final String phone;

  @override
  State<EmployeeLoginScreen> createState() => _EmployeeLoginScreenState();
}

class _EmployeeLoginScreenState extends State<EmployeeLoginScreen> {
  late final _startPhone = widget.loginPhone ?? widget.phone;
  late final _phone = TextEditingController(text: _startPhone);
  final _pin = TextEditingController();
  bool _busy = false;

  @override
  void dispose() {
    _phone.dispose();
    _pin.dispose();
    super.dispose();
  }

  Future<void> _run(Future<dynamic> Function() action, String message, EmployeeLogin result) async {
    setState(() => _busy = true);
    try {
      await action();
      if (!mounted) return;
      showMessage(context, message);
      Navigator.pop(context, result);
    } catch (error) {
      if (!mounted) return;
      setState(() => _busy = false);
      showMessage(context, error);
    }
  }

  Future<void> _save() async {
    final phone = englishDigits(_phone.text.trim());
    final pin = englishDigits(_pin.text.trim());
    if (!RegExp(r'^[0-9]{10}$').hasMatch(phone)) {
      return showMessage(context, tr('फोन नम्बर १० अंकको हुन्छ', 'A phone number has 10 digits'));
    }
    if (!RegExp(r'^[0-9]{6}$').hasMatch(pin)) {
      return showMessage(context, tr('पिन ६ अंकको हुन्छ', 'A PIN has 6 digits'));
    }
    await _run(
      () => widget.api.put('/employees/${widget.employeeId}/login', {'phone': phone, 'pin': pin}),
      tr(
        'सेभ भयो। फोन नम्बर र पिन ${widget.name}लाई भन्नुहोस्।',
        'Saved. Tell ${widget.name} the phone number and PIN.',
      ),
      (phone: phone),
    );
  }

  Future<void> _remove() async {
    final question = tr(
      '${widget.name}ले अब एप चलाउन पाउँदैन। लगइन हटाउने?',
      '${widget.name} will no longer be able to use the app. Remove the login?',
    );
    if (!await confirm(context, question, yes: tr('हो, हटाउने', 'Yes, remove'), danger: true) ||
        !mounted) {
      return;
    }
    await _run(
      () => widget.api.post('/employees/${widget.employeeId}/login/remove'),
      tr('लगइन हट्यो', 'Login removed'),
      (phone: null),
    );
  }

  @override
  Widget build(BuildContext context) => UnsavedGuard(
    isChanged: () => _phone.text != _startPhone || _pin.text.isNotEmpty,
    busy: _busy,
    child: BackdropScaffold(
      appBar: AppBar(title: Text(widget.name)),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Text(
            tr(
              'यो लगइनले आफ्नै तलब र हाजिरी, कामदारको नाम, फोन र फोटो, अनि प्रोजेक्टमा के बनाउने भन्ने मात्र देखिन्छ। '
                  'अरूको तलब, दाम र हिसाब देखिँदैन।',
              "This login shows only their own salary and attendance, employees' names, phones and photos, and what to make for projects. Other people's pay, prices and balances are not shown.",
            ),
            style: Theme.of(context).textTheme.titleMedium,
          ),
          const SizedBox(height: 20),
          TextField(
            controller: _phone,
            maxLength: 20,
            keyboardType: TextInputType.phone,
            decoration: InputDecoration(
              labelText: tr('फोन नम्बर', 'Phone number'),
              counterText: '',
            ),
          ),
          const SizedBox(height: 20),
          TextField(
            controller: _pin,
            keyboardType: TextInputType.number,
            inputFormatters: [LengthLimitingTextInputFormatter(6)],
            decoration: InputDecoration(
              labelText: widget.loginPhone == null
                  ? tr('पिन (६ अंक)', 'PIN (6 digits)')
                  : tr('नयाँ पिन (६ अंक)', 'New PIN (6 digits)'),
              helperText: tr(
                'पहिलेको पिन देखाउन मिल्दैन। बिर्सिए नयाँ राख्नुहोस्।',
                'The old PIN cannot be shown. If it is forgotten, set a new one.',
              ),
              helperMaxLines: 2,
            ),
          ),
          if (widget.loginPhone != null) ...[
            const SizedBox(height: 20),
            TextButton.icon(
              style: dangerText,
              onPressed: _busy ? null : _remove,
              icon: const Icon(Icons.delete_outline),
              label: Text(tr('लगइन हटाउने', 'Remove login')),
            ),
          ],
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

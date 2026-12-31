import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

import '../api/api_client.dart';
import '../widgets/backdrop_scaffold.dart';
import '../widgets/dialogs.dart';
import '../widgets/language_switch.dart';
import '../utils/language.dart';

class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key, required this.api, required this.onDone});
  final Api api;
  final VoidCallback onDone;

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final _phone = TextEditingController();
  final _pin = TextEditingController();
  bool _busy = false;

  @override
  void dispose() {
    _phone.dispose();
    _pin.dispose();
    super.dispose();
  }

  Future<void> _login() async {
    setState(() => _busy = true);
    try {
      await widget.api.login(_englishDigits(_phone.text), _englishDigits(_pin.text));
      widget.onDone();
    } catch (error) {
      if (!mounted) return;
      setState(() => _busy = false);
      showMessage(context, error);
    }
  }

  @override
  Widget build(BuildContext context) => BackdropScaffold(
    isSignIn: true,
    body: SafeArea(
      child: ListView(
        padding: const EdgeInsets.fromLTRB(24, 8, 24, 24),
        children: [
          const Align(alignment: Alignment.centerRight, child: LanguageSwitch(onDark: false)),
          const SizedBox(height: 32),
          Text(
            tr('ब्यापार', 'Byapar'),
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.displaySmall,
          ),
          const SizedBox(height: 32),
          TextField(
            controller: _phone,
            keyboardType: TextInputType.phone,
            decoration: InputDecoration(labelText: tr('फोन नम्बर', 'Phone number')),
          ),
          const SizedBox(height: 16),
          TextField(
            controller: _pin,
            obscureText: true,
            keyboardType: TextInputType.number,
            inputFormatters: [LengthLimitingTextInputFormatter(6)],
            decoration: InputDecoration(labelText: tr('पिन (६ अंक)', 'PIN (6 digits)')),
          ),
          const SizedBox(height: 24),
          FilledButton(
            onPressed: _busy ? null : _login,
            child: Text(tr('भित्र जानुहोस्', 'Sign in')),
          ),
        ],
      ),
    ),
  );
}

String _englishDigits(String text) =>
    text.trim().replaceAllMapped(RegExp('[०-९]'), (match) => '${match[0]!.codeUnitAt(0) - 0x0966}');

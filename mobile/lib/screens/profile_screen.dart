import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../api/api_client.dart';
import '../utils/format.dart';
import '../utils/language.dart';
import '../widgets/backdrop_scaffold.dart';
import '../widgets/dialogs.dart';
import '../widgets/employee_avatar.dart';
import '../widgets/photo_field.dart';
import '../widgets/save_bar.dart';
import '../widgets/unsaved_guard.dart';

/// The owner's own photo, name and the phone he signs in with.
class ProfileScreen extends StatefulWidget {
  const ProfileScreen({super.key, required this.api, required this.profile});
  final Api api;
  final Json profile;

  @override
  State<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends State<ProfileScreen> {
  late final _name = TextEditingController(text: widget.profile['name'] as String);
  late final _phone = TextEditingController(text: widget.profile['phone'] as String);
  final _pin = TextEditingController();
  Uint8List? _photo;
  bool _busy = false;

  bool get _newPhone => englishDigits(_phone.text.trim()) != widget.profile['phone'];

  @override
  void dispose() {
    for (final field in [_name, _phone, _pin]) {
      field.dispose();
    }
    super.dispose();
  }

  Future<void> _save() async {
    final phone = englishDigits(_phone.text.trim());
    final pin = englishDigits(_pin.text.trim());
    if (!RegExp(r'^[0-9]{10}$').hasMatch(phone)) {
      return showMessage(context, tr('फोन नम्बर १० अंकको हुन्छ', 'A phone number has 10 digits'));
    }
    if (_newPhone && pin.isEmpty) {
      return showMessage(context, tr('अहिलेको पिन लेख्नुहोस्', 'Enter your current PIN'));
    }
    setState(() => _busy = true);
    try {
      await widget.api.put('/me/profile', {
        'name': _name.text.trim(),
        'phone': phone,
        if (_newPhone) 'pin': pin,
      });
    } catch (error) {
      if (!mounted) return;
      setState(() => _busy = false);
      return showMessage(context, error);
    }
    // The rest is saved by now, so a failed photo must not look like a failed profile.
    var message = tr('सेभ भयो', 'Saved');
    try {
      if (_photo != null) {
        await widget.api.putPhoto('/me/profile/photo', _photo!);
      }
    } catch (_) {
      message = tr(
        'विवरण सेभ भयो, तर फोटो गएन। फेरि खोलेर फोटो थप्नुहोस्।',
        'Your details are saved, but the photo was not sent. Open this again and add it.',
      );
    }
    if (!mounted) return;
    showMessage(context, message);
    Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) => UnsavedGuard(
    isChanged: () => _name.text != widget.profile['name'] || _newPhone || _photo != null,
    busy: _busy,
    child: BackdropScaffold(
      appBar: AppBar(title: Text(tr('मेरो विवरण', 'My profile'))),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          PhotoField(
            photo: _photo,
            saved: EmployeeAvatar.owner(api: widget.api, employee: widget.profile, size: 80),
            hasSaved: widget.profile['photo'] != null,
            busy: _busy,
            onPicked: (photo) => setState(() => _photo = photo),
          ),
          const SizedBox(height: 20),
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
            onChanged: (_) => setState(() {}),
            decoration: InputDecoration(
              labelText: tr('फोन नम्बर', 'Phone number'),
              helperText: tr(
                'यही नम्बरले भित्र जाने हो। फेर्न अहिलेको पिन चाहिन्छ।',
                'You sign in with this number. Changing it needs your current PIN.',
              ),
              counterText: '',
            ),
          ),
          if (_newPhone) ...[
            const SizedBox(height: 20),
            TextField(
              controller: _pin,
              obscureText: true,
              keyboardType: TextInputType.number,
              inputFormatters: [LengthLimitingTextInputFormatter(6)],
              decoration: InputDecoration(labelText: tr('अहिलेको पिन', 'Current PIN')),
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

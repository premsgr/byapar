import 'package:material_ui/material_ui.dart';

import '../api/api_client.dart';
import '../utils/format.dart';
import '../widgets/backdrop_scaffold.dart';
import '../widgets/business_logo.dart';
import '../widgets/cached_photo.dart';
import '../widgets/dialogs.dart';
import '../widgets/photo_picker.dart';
import '../widgets/save_bar.dart';
import '../widgets/unsaved_guard.dart';
import '../utils/language.dart';

/// The workshop's own details, printed at the top of every bill.
class BusinessScreen extends StatefulWidget {
  const BusinessScreen({super.key, required this.api, required this.business});
  final Api api;
  final Json business;

  @override
  State<BusinessScreen> createState() => _BusinessScreenState();
}

class _BusinessScreenState extends State<BusinessScreen> {
  late final _name = TextEditingController(text: widget.business['name'] as String);
  late final _address = TextEditingController(text: widget.business['address'] as String);
  late final _phone = TextEditingController(text: widget.business['phone'] as String);
  late final _pan = TextEditingController(text: widget.business['pan'] as String);
  late bool _vatRegistered = widget.business['vatRegistered'] == true;
  late final String _before;
  late Json _logo = widget.business;
  bool _busy = false;

  String get _typed =>
      [_name.text, _address.text, _phone.text, _pan.text, _vatRegistered].join('\n');

  @override
  void initState() {
    super.initState();
    _before = _typed;
  }

  @override
  void dispose() {
    for (final field in [_name, _address, _phone, _pan]) {
      field.dispose();
    }
    super.dispose();
  }

  /// Saved at once, so that it does not wait for a PAN.
  Future<void> _setLogo() async {
    final photo = await pickPhoto(context, size: smallPhotoSize);
    if (photo == null || !mounted) return;
    setState(() => _busy = true);
    try {
      await widget.api.putPhoto('/business/photo', photo);
      final business = await widget.api.get('/business') as Json;
      if (!mounted) return;
      setState(() => _logo = business);
      showMessage(context, tr('लोगो सेभ भयो', 'Logo saved'));
    } catch (error) {
      if (mounted) showMessage(context, error);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _save() async {
    if (_name.text.trim().isEmpty) {
      return showMessage(context, tr('पसलको नाम लेख्नुहोस्', 'Enter the company name'));
    }
    if (_address.text.trim().isEmpty) {
      return showMessage(context, tr('ठेगाना लेख्नुहोस्', 'Enter the address'));
    }
    final pan = englishDigits(_pan.text.trim());
    if (!isPan(pan)) {
      return showMessage(context, tr('PAN नम्बर ९ अंकको हुन्छ', 'A PAN has 9 digits'));
    }
    if (_vatRegistered && widget.business['vatRegistered'] != true) {
      final question = tr(
        'पसल भ्याट (VAT) मा दर्ता छ?\nदर्ता नभई बिलमा भ्याट उठाउन मिल्दैन। लेखापाललाई सोध्नुहोस्।',
        'Is the company registered for VAT?\nCharging VAT without being registered is not allowed. Ask your accountant.',
      );
      if (!await confirm(context, question, yes: tr('हो, दर्ता छ', 'Yes, registered')) ||
          !mounted) {
        return;
      }
    }
    setState(() => _busy = true);
    try {
      await widget.api.put('/business', {
        'name': _name.text.trim(),
        'address': _address.text.trim(),
        'phone': _phone.text.trim(),
        'pan': pan,
        'vatRegistered': _vatRegistered,
      });
      if (!mounted) return;
      showMessage(context, tr('सेभ भयो', 'Saved'));
      Navigator.pop(context);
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
      appBar: AppBar(title: Text(tr('पसलको विवरण', 'Company profile'))),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Row(
            spacing: 16,
            children: [
              BusinessLogo(api: widget.api, business: _logo, size: 88),
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: _busy ? null : _setLogo,
                  icon: const Icon(Icons.photo_camera),
                  label: Text(
                    _logo['photo'] == null
                        ? tr('लोगो थप्ने', 'Add logo')
                        : tr('लोगो फेर्ने', 'Change logo'),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 20),
          Text(
            tr(
              'यो विवरण हरेक बिलको माथि छापिन्छ।',
              'These details are printed at the top of every bill.',
            ),
          ),
          const SizedBox(height: 20),
          TextField(
            controller: _name,
            maxLength: 200,
            decoration: InputDecoration(
              labelText: tr('पसलको नाम', 'Company name'),
              counterText: '',
            ),
          ),
          const SizedBox(height: 20),
          TextField(
            controller: _address,
            maxLength: 200,
            decoration: InputDecoration(labelText: tr('ठेगाना', 'Address'), counterText: ''),
          ),
          const SizedBox(height: 20),
          TextField(
            controller: _phone,
            maxLength: 50,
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
            decoration: InputDecoration(labelText: tr('PAN नम्बर', 'PAN'), counterText: ''),
          ),
          const SizedBox(height: 20),
          SegmentedButton(
            segments: [
              ButtonSegment(value: false, label: Text(tr('PAN मात्र', 'PAN only'))),
              ButtonSegment(value: true, label: Text(tr('VAT मा दर्ता', 'VAT registered'))),
            ],
            selected: {_vatRegistered},
            onSelectionChanged: (value) => setState(() => _vatRegistered = value.first),
          ),
          const SizedBox(height: 8),
          Text(
            _vatRegistered
                ? tr(
                    'बिलमा ${number(widget.business['vatRate'] as num)}% भ्याट थपिन्छ।',
                    '${number(widget.business['vatRate'] as num)}% VAT is added to bills.',
                  )
                : tr('बिलमा भ्याट थपिँदैन।', 'No VAT is added to bills.'),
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

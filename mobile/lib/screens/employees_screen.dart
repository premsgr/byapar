import 'dart:typed_data';

import 'package:flutter/services.dart' show LengthLimitingTextInputFormatter;
import 'package:material_ui/material_ui.dart';

import '../api/api_client.dart';
import '../utils/format.dart';
import '../widgets/backdrop_scaffold.dart';
import '../widgets/call_button.dart';
import '../widgets/dialogs.dart';
import '../widgets/employee_avatar.dart';
import '../widgets/loader.dart';
import '../widgets/old_balance_field.dart';
import '../widgets/photo_field.dart';
import '../widgets/save_bar.dart';
import '../widgets/unsaved_guard.dart';
import 'employee_login_screen.dart';
import '../utils/language.dart';

class EmployeesScreen extends StatefulWidget {
  const EmployeesScreen({super.key, required this.api});
  final Api api;

  @override
  State<EmployeesScreen> createState() => _EmployeesScreenState();
}

class _EmployeesScreenState extends State<EmployeesScreen> {
  late Future<dynamic> _employees;

  @override
  void initState() {
    super.initState();
    _load();
  }

  void _load() {
    _employees = widget.api.get('/employees');
  }

  Future<void> _open(Json? employee) async {
    await Navigator.push(
      context,
      MaterialPageRoute<bool>(
        builder: (_) => EmployeeForm(api: widget.api, employee: employee),
      ),
    );
    // Also when not saved: the login has its own screen.
    if (mounted) setState(_load);
  }

  @override
  Widget build(BuildContext context) => BackdropScaffold(
    appBar: AppBar(title: Text(tr('कामदार', 'Employees'))),
    body: Loader(
      future: _employees,
      onRetry: () => setState(_load),
      builder: (data) => ListView(
        padding: const EdgeInsets.all(16),
        children: [
          for (final e in data as List)
            Card(
              child: ListTile(
                leading: EmployeeAvatar(api: widget.api, employee: e as Json),
                title: Text(e['name'] as String, style: Theme.of(context).textTheme.titleLarge),
                subtitle: Text(
                  e['active'] == true
                      ? tr(
                          'दिनको ${rupees(e['dailyRate'] as num)}',
                          '${rupees(e['dailyRate'] as num)} a day',
                        )
                      : tr('काम छोडेको', 'No longer working'),
                ),
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  spacing: 12,
                  children: [CallButton(e['phone'] as String? ?? ''), const Icon(Icons.edit)],
                ),
                onTap: () => _open(e),
              ),
            ),
        ],
      ),
    ),
    bottomNavigationBar: SaveBar(
      label: tr('नयाँ कामदार', 'New employee'),
      busy: false,
      onPressed: () => _open(null),
    ),
  );
}

class EmployeeForm extends StatefulWidget {
  const EmployeeForm({super.key, required this.api, this.employee});
  final Api api;
  final Json? employee;

  @override
  State<EmployeeForm> createState() => _EmployeeFormState();
}

class _EmployeeFormState extends State<EmployeeForm> {
  late final _old = widget.employee;
  late final num _oldBalance = _old?['openingBalance'] as num? ?? 0;
  late final _name = TextEditingController(text: _old?['name'] as String?);
  late final _phone = TextEditingController(text: _old?['phone'] as String?);
  late final _rate = TextEditingController(
    text: _old == null ? '' : number(_old['dailyRate'] as num),
  );
  late final _balance = TextEditingController(
    text: _oldBalance == 0 ? '' : number(_oldBalance.abs()),
  );
  late bool _weOwe = _oldBalance > 0;
  late bool _active = _old?['active'] as bool? ?? true;
  late String? _loginPhone = _old?['loginPhone'] as String?;

  /// Sent with a new employee, so that a retry does not add them twice.
  final _requestId = newId();

  /// For a new employee. A login is changed later on its own screen.
  final _pin = TextEditingController();
  Uint8List? _photo;
  bool _wholeMonth = false;
  bool _busy = false;

  String get _typed => [
    for (final field in [_name, _phone, _rate, _balance]) field.text,
    _weOwe,
    _active,
    _wholeMonth,
    _pin.text,
  ].join('\n');
  late final String _before;

  @override
  void initState() {
    super.initState();
    _before = _typed;
  }

  @override
  void dispose() {
    for (final field in [_name, _phone, _rate, _balance, _pin]) {
      field.dispose();
    }
    super.dispose();
  }

  Future<void> _openLogin() async {
    final changed = await Navigator.push(
      context,
      MaterialPageRoute<EmployeeLogin>(
        builder: (_) => EmployeeLoginScreen(
          api: widget.api,
          employeeId: _old!['id'] as int,
          name: _old['name'] as String,
          loginPhone: _loginPhone,
          phone: _phone.text,
        ),
      ),
    );
    if (changed != null && mounted) setState(() => _loginPhone = changed.phone);
  }

  Future<void> _save() async {
    final rate = parseNumber(_rate.text);
    final balance = _balance.text.trim().isEmpty ? 0.0 : parseNumber(_balance.text);
    if (_name.text.trim().isEmpty) {
      return showMessage(context, tr('नाम लेख्नुहोस्', 'Enter the name'));
    }
    if (rate == null || rate <= 0) {
      return showMessage(context, tr('दिनको ज्याला लेख्नुहोस्', 'Enter the daily pay'));
    }
    if (balance == null || balance < 0) {
      return showMessage(context, tr('पुरानो हिसाब मिलेन', 'The old balance is not valid'));
    }

    final pin = englishDigits(_pin.text.trim());
    var phone = _phone.text.trim();
    if (pin.isNotEmpty) {
      phone = englishDigits(phone);
      if (!RegExp(r'^[0-9]{10}$').hasMatch(phone)) {
        return showMessage(
          context,
          tr(
            'एप चलाउन फोन नम्बर १० अंकको चाहिन्छ',
            'To use the app they need a 10-digit phone number',
          ),
        );
      }
      if (!RegExp(r'^[0-9]{6}$').hasMatch(pin)) {
        return showMessage(context, tr('पिन ६ अंकको हुन्छ', 'A PIN has 6 digits'));
      }
    }

    setState(() => _busy = true);
    final body = {
      'name': _name.text.trim(),
      'phone': phone,
      'dailyRate': rate,
      'openingBalance': _weOwe ? balance : 0 - balance,
    };
    Json employee;
    try {
      if (_old == null) {
        employee = await widget.api.post('/employees', {
          ...body,
          'requestId': _requestId,
          if (pin.isNotEmpty) 'pin': pin,
        }) as Json;
      } else {
        employee = await widget.api.patch('/employees/${_old['id']}', {
          ...body,
          'active': _active,
          if (_wholeMonth) 'rateFrom': apiDate(Month.of(today).firstDay),
        }) as Json;
      }
    } catch (error) {
      if (!mounted) return;
      setState(() => _busy = false);
      return showMessage(context, error);
    }
    // The employee is saved by now, so a failed photo must not look like a failed employee.
    if (_photo != null) {
      try {
        await widget.api.putPhoto('/employees/${employee['id']}/photo', _photo!);
      } catch (_) {
        if (mounted) {
          showMessage(
            context,
            tr(
              'कामदार सेभ भयो, तर फोटो गएन। कामदार खोलेर फेरि फोटो थप्नुहोस्।',
              'The employee is saved, but the photo was not sent. Open them and add it again.',
            ),
          );
        }
      }
    }
    if (mounted) Navigator.pop(context, true);
  }

  @override
  Widget build(BuildContext context) {
    const decimal = TextInputType.numberWithOptions(decimal: true);
    return UnsavedGuard(
      isChanged: () => _typed != _before || _photo != null,
      busy: _busy,
      child: BackdropScaffold(
        appBar: AppBar(
          title: Text(_old == null ? tr('नयाँ कामदार', 'New employee') : tr('कामदार', 'Employees')),
        ),
        body: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            PhotoField(
              photo: _photo,
              saved: _old == null
                  ? const CircleAvatar(radius: 40, child: Icon(Icons.person, size: 40))
                  : EmployeeAvatar(api: widget.api, employee: _old, size: 80),
              hasSaved: _old?['photo'] != null,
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
              decoration: InputDecoration(
                labelText: tr('फोन (नलेखे पनि हुन्छ)', 'Phone (optional)'),
                counterText: '',
              ),
            ),
            const SizedBox(height: 20),
            TextField(
              controller: _rate,
              keyboardType: decimal,
              decoration: InputDecoration(
                labelText: tr('दिनको ज्याला (८ घण्टा)', 'Daily pay (8 hours)'),
                prefixText: rupeeSign,
              ),
            ),
            if (_old != null)
              CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(
                  tr(
                    'यो महिनाको १ गतेदेखि नै यही ज्याला लगाउने',
                    'Use this pay from the 1st of this month',
                  ),
                ),
                value: _wholeMonth,
                onChanged: (value) => setState(() => _wholeMonth = value!),
              ),
            const SizedBox(height: 20),
            OldBalanceField(
              controller: _balance,
              theyOweLabel: tr('उसले लगेको', 'They owe us'),
              weOweLabel: tr('दिन बाँकी', 'We owe them'),
              weOwe: _weOwe,
              onChanged: (value) => setState(() => _weOwe = value),
            ),
            if (_old == null) ...[
              const SizedBox(height: 20),
              TextField(
                controller: _pin,
                keyboardType: TextInputType.number,
                inputFormatters: [LengthLimitingTextInputFormatter(6)],
                decoration: InputDecoration(
                  labelText: tr(
                    'एप चलाउने पिन, ६ अंक (नराखे पनि हुन्छ)',
                    'App PIN, 6 digits (optional)',
                  ),
                  helperText: tr(
                    'पिन राखे कामदारले आफ्नो फोन नम्बर र यही पिनले एप चलाउन पाउँछन्। पछि आफैं फेर्न मिल्छ।',
                    'With a PIN they can sign in with their phone number. They can change it later.',
                  ),
                ),
              ),
            ],
            if (_old != null)
              SwitchListTile(
                contentPadding: const EdgeInsets.only(top: 12),
                title: Text(tr('काम गर्दैछ', 'Works here')),
                value: _active,
                onChanged: (value) => setState(() => _active = value),
              ),
            if (_old != null && _active) ...[
              const SizedBox(height: 12),
              OutlinedButton.icon(
                onPressed: _busy ? null : _openLogin,
                icon: const Icon(Icons.phone_android),
                label: Text(
                  _loginPhone == null
                      ? tr('एप चलाउन दिने', 'Give access to the app')
                      : tr('एपको लगइन: $_loginPhone', 'App login: $_loginPhone'),
                ),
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
}

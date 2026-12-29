import 'package:material_ui/material_ui.dart';

import '../api/api_client.dart';
import '../utils/format.dart';
import '../widgets/arrow_picker.dart';
import '../widgets/dialogs.dart';
import '../widgets/employee_avatar.dart';
import '../widgets/loader.dart';
import '../widgets/save_bar.dart';
import '../widgets/unsaved_guard.dart';
import '../utils/language.dart';

class GiveMoneyScreen extends StatefulWidget {
  const GiveMoneyScreen({super.key, required this.api});
  final Api api;

  @override
  State<GiveMoneyScreen> createState() => _GiveMoneyScreenState();
}

class _GiveMoneyScreenState extends State<GiveMoneyScreen> {
  late Future<List<dynamic>> _employees;
  final _amount = TextEditingController();
  final _note = TextEditingController();
  var _id = newId();
  var _day = today;
  var _kind = 'advance';
  Json? _employee;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _amount.dispose();
    _note.dispose();
    super.dispose();
  }

  void _load() {
    _employees = widget.api
        .get('/employees')
        .then((data) => (data as List).where((e) => e['active'] == true).toList());
  }

  Future<void> _save() async {
    final employee = _employee;
    final amount = parseNumber(_amount.text);
    if (employee == null) {
      return showMessage(context, tr('कामदार छान्नुहोस्', 'Choose an employee'));
    }
    if (amount == null || amount <= 0) {
      return showMessage(context, tr('रकम लेख्नुहोस्', 'Enter the amount'));
    }
    final kind = _kind == 'advance' ? tr('पेस्की', 'Advance') : tr('खर्च', 'Expense');
    if (!await confirm(
      context,
      '${employee['name']}\n$kind ${rupees(amount)}',
      yes: tr('हो, दिएँ', 'Yes, given'),
    )) {
      return;
    }
    if (!mounted) return;

    setState(() => _busy = true);
    try {
      await widget.api.post('/payments', {
        'id': _id,
        'employeeId': employee['id'],
        'kind': _kind,
        'amount': amount,
        'paidOn': apiDate(_day),
        'note': _note.text.trim(),
      });
      if (!mounted) return;
      showMessage(context, tr('सेभ भयो', 'Saved'));
      Navigator.pop(context);
    } catch (error) {
      if (!mounted) return;
      if (error is ApiException && error.code == 'already_saved') _id = newId();
      setState(() => _busy = false);
      showMessage(context, error);
    }
  }

  @override
  Widget build(BuildContext context) => UnsavedGuard(
    isChanged: () => _employee != null || _amount.text.isNotEmpty || _note.text.isNotEmpty,
    busy: _busy,
    child: Scaffold(
      appBar: AppBar(title: Text(tr('पेस्की / खर्च', 'Advance / expense'))),
      body: Loader(
        future: _employees,
        onRetry: () => setState(_load),
        builder: (employees) => ListView(
          padding: const EdgeInsets.all(16),
          children: [
            DropdownButtonFormField<Json>(
              initialValue: _employee,
              isExpanded: true,
              decoration: InputDecoration(labelText: tr('कसलाई?', 'To whom?')),
              items: [
                for (final e in employees)
                  DropdownMenuItem(
                    value: e as Json,
                    child: Row(
                      spacing: 12,
                      children: [
                        EmployeeAvatar(api: widget.api, employee: e, size: 36),
                        Expanded(child: Text(e['name'] as String, overflow: TextOverflow.ellipsis)),
                      ],
                    ),
                  ),
              ],
              onChanged: (value) => setState(() => _employee = value),
            ),
            const SizedBox(height: 20),
            SegmentedButton(
              segments: [
                ButtonSegment(value: 'advance', label: Text(tr('पेस्की', 'Advance'))),
                ButtonSegment(value: 'expense', label: Text(tr('खर्च', 'Expense'))),
              ],
              selected: {_kind},
              onSelectionChanged: (value) => setState(() => _kind = value.first),
            ),
            const SizedBox(height: 20),
            TextField(
              controller: _amount,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              style: Theme.of(context).textTheme.headlineMedium,
              decoration: InputDecoration(labelText: tr('रकम', 'Amount'), prefixText: rupeeSign),
            ),
            const SizedBox(height: 20),
            ArrowPicker.day(day: _day, onChanged: (day) => setState(() => _day = day)),
            const SizedBox(height: 20),
            TextField(
              controller: _note,
              maxLength: 200,
              decoration: InputDecoration(
                labelText: tr('टिपोट (नलेखे पनि हुन्छ)', 'Note (optional)'),
              ),
            ),
            Text(tr('यो रकम तलबबाट काटिन्छ।', 'This amount is taken from the salary.')),
          ],
        ),
      ),
      bottomNavigationBar: SaveBar(
        label: tr('सेभ गर्नुहोस्', 'Save'),
        busy: _busy,
        onPressed: _save,
      ),
    ),
  );
}

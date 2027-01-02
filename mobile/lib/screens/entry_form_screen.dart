import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';

import '../api/api_client.dart';
import '../utils/format.dart';
import '../widgets/arrow_picker.dart';
import '../widgets/backdrop_scaffold.dart';
import '../widgets/delete_button.dart';
import '../widgets/dialogs.dart';
import '../widgets/photo_picker.dart';
import '../widgets/save_bar.dart';
import '../widgets/unsaved_guard.dart';
import 'party_form_screen.dart';
import 'party_picker_screen.dart';
import 'project_picker_screen.dart';
import '../utils/language.dart';

Map<String, String> get entryKinds => {
  'sale': tr('बेचेको', 'Sale'),
  'purchase': tr('किनेको', 'Purchase'),
  'received': tr('पैसा पाएको', 'Money received'),
  'paid': tr('पैसा दिएको', 'Money paid'),
  'discount': tr('छुट', 'Discount'),
};

/// The purchase that already has this bill number, or null. [id] is the entry being saved:
/// after a lost answer it may be stored already, and is not its own duplicate.
Json? sameBill(List<dynamic> entries, String billNumber, {required String id}) {
  String plain(String text) =>
      englishDigits(text).toLowerCase().replaceAll(' ', '').replaceFirst(RegExp('^0+'), '');
  for (final e in entries) {
    if (e['kind'] == 'purchase' &&
        e['voided'] != true &&
        e['id'] != id &&
        e['billNumber'] != '' &&
        plain(e['billNumber'] as String) == plain(billNumber)) {
      return e as Json;
    }
  }
  return null;
}

/// Warns that [same] already has the bill number. Only a warning, because suppliers may start
/// their numbers again each year. True when it is a different bill.
Future<bool> confirmSameBill(BuildContext context, String supplier, Json same) => confirm(
  context,
  [
    tr('यो बिल पहिल्यै लेखिएको छ!', 'This bill is already recorded!'),
    supplier,
    tr('बिल नं. ${same['billNumber']}', 'Bill no. ${same['billNumber']}'),
    rupees(same['amount'] as num),
    dayLabel(fromApiDate(same['date'] as String)),
    tr('अर्कै बिल हो भने मात्र लेख्नुहोस्।', 'Record it only if it is a different bill.'),
  ].join('\n'),
  yes: tr('अर्कै बिल हो', 'It is a different bill'),
);

/// Records one sale, purchase, payment or discount with a customer or supplier.
class EntryFormScreen extends StatefulWidget {
  const EntryFormScreen({
    super.key,
    required this.api,
    required this.kind,
    this.party,
    this.project,
    this.amount,
    this.later = false,
    this.reminderId,
  });
  final Api api;
  final String kind;
  final Json? party;

  /// The project a purchase is for, or the one being sold or paid for.
  final Json? project;

  /// Filled in to start with.
  final num? amount;

  /// Starts with planning a payment for a later day instead of recording one.
  final bool later;

  /// The planned date this money was for, which saving it closes.
  final String? reminderId;

  @override
  State<EntryFormScreen> createState() => _EntryFormScreenState();
}

class _EntryFormScreenState extends State<EntryFormScreen> {
  late final _startAmount = widget.amount == null ? '' : number(widget.amount!);
  late final _amount = TextEditingController(text: _startAmount);
  final _settled = TextEditingController();
  final _note = TextEditingController();
  final _billNumber = TextEditingController();
  late Json? _party = widget.party;
  late Json? _project = widget.project;
  var _id = newId();
  var _day = today;
  late var _later = widget.later;
  var _dueDay = addDays(today, 1);
  Uint8List? _photo;
  bool _busy = false;

  /// Sales and purchases can be partly paid on the spot. The other kinds are payments themselves.
  late final _isBill = widget.kind == 'sale' || widget.kind == 'purchase';
  late final _settledLabel = widget.kind == 'sale'
      ? tr('अहिले पाएको', 'Received now')
      : tr('अहिले दिएको', 'Paid now');

  /// What he plans, for money that has not moved yet.
  String get _plan => widget.kind == 'received'
      ? tr('पछि पाउने', 'Will receive later')
      : tr('पछि दिने', 'Will pay later');

  @override
  void dispose() {
    for (final field in [_amount, _settled, _note, _billNumber]) {
      field.dispose();
    }
    super.dispose();
  }

  bool _isChanged() =>
      _party != widget.party ||
      _project != widget.project ||
      _amount.text != _startAmount ||
      _photo != null ||
      [_settled, _note, _billNumber].any((field) => field.text.isNotEmpty);

  Future<void> _pickParty() async {
    final party = await Navigator.push(
      context,
      MaterialPageRoute<Json>(builder: (_) => PartyPickerScreen(api: widget.api)),
    );
    if (party == null || !mounted) return;
    setState(() {
      // Money received can only be for a project of the same customer.
      if (widget.kind != 'purchase' && party['id'] != _party?['id']) _project = null;
      _party = party;
    });
  }

  /// The supplier's PAN is on the bill he is holding, so this is the moment to add it.
  Future<void> _addPan() async {
    final party = await Navigator.push(
      context,
      MaterialPageRoute<Json>(
        builder: (_) => PartyFormScreen(api: widget.api, party: _party),
      ),
    );
    if (party != null && mounted) setState(() => _party = party);
  }

  Future<void> _pickProject() async {
    final project = await Navigator.push(
      context,
      MaterialPageRoute<Json>(
        builder: (_) => ProjectPickerScreen(
          api: widget.api,
          partyId: widget.kind == 'purchase' ? null : _party!['id'] as int,
        ),
      ),
    );
    if (project != null && mounted) {
      setState(() => _project = project['id'] == null ? null : project);
    }
  }

  /// Warns when this supplier's bill is already recorded. False when he decides not to save.
  Future<bool> _isNewBill(Json party) async {
    final billNumber = _billNumber.text.trim();
    if (billNumber.isEmpty) return true;
    final Json? same;
    setState(() => _busy = true);
    try {
      final saved = await widget.api.get('/parties/${party['id']}') as Json;
      same = sameBill(saved['entries'] as List, billNumber, id: _id);
    } catch (error) {
      if (mounted) showMessage(context, error);
      return false;
    } finally {
      if (mounted) setState(() => _busy = false);
    }
    if (same == null) return true;
    if (!mounted) return false;
    return confirmSameBill(context, party['name'] as String, same);
  }

  Future<void> _save() async {
    final party = _party;
    final amount = parseNumber(_amount.text);
    final settled = _settled.text.trim().isEmpty ? 0.0 : parseNumber(_settled.text);
    if (party == null) {
      return showMessage(context, tr('ग्राहक वा साहु छान्नुहोस्', 'Choose a customer or supplier'));
    }
    if (amount == null || amount <= 0) {
      return showMessage(context, tr('रकम लेख्नुहोस्', 'Enter the amount'));
    }
    if (settled == null || settled < 0 || settled > amount) {
      return showMessage(context, ApiException('settled_too_much'));
    }
    if (!await _isNewBill(party) || !mounted) return;
    final question = [
      party['name'],
      if (_later) ...[
        '$_plan ${rupees(amount)}',
        dayLabel(_dueDay),
        tr(
          'यो सम्झाउन मात्र हो, हिसाब फेरिँदैन।',
          'This is only a plan. The balance does not change.',
        ),
      ],
      if (!_later && _project != null)
        tr('प्रोजेक्ट: ${_project!['name']}', 'Project: ${_project!['name']}'),
      if (!_later) '${entryKinds[widget.kind]} ${rupees(amount)}',
      if (_isBill) '$_settledLabel ${rupees(settled)}',
      if (_isBill) tr('बाँकी ${rupees(amount - settled)}', 'Remaining ${rupees(amount - settled)}'),
    ].join('\n');
    if (!await confirm(context, question, yes: tr('हो, ठीक छ', 'Yes, correct')) || !mounted) {
      return;
    }

    setState(() => _busy = true);
    try {
      await (_later
          ? widget.api.post('/reminders', {
              'id': _id,
              'partyId': party['id'],
              'kind': widget.kind == 'received' ? 'receive' : 'pay',
              'amount': amount,
              'date': apiDate(_dueDay),
              'note': _note.text.trim(),
            })
          : widget.api.post('/entries', {
              'id': _id,
              'partyId': party['id'],
              'kind': widget.kind,
              'amount': amount,
              'settled': settled,
              'date': apiDate(_day),
              'projectId': ?_project?['id'],
              'reminderId': ?widget.reminderId,
              if (widget.kind == 'purchase') 'billNumber': englishDigits(_billNumber.text.trim()),
              'note': _note.text.trim(),
            }));
    } catch (error) {
      if (!mounted) return;
      if (error is ApiException && error.code == 'already_saved') _id = newId();
      setState(() => _busy = false);
      return showMessage(context, error);
    }
    // The money is saved by now, so a failed photo must not look like a failed entry.
    var message = tr('सेभ भयो', 'Saved');
    try {
      if (_photo != null && !_later) {
        await widget.api.putPhoto('/entries/$_id/photo', _photo!);
      }
    } catch (_) {
      message = tr(
        'हिसाब सेभ भयो, तर फोटो गएन। ${party['name']} को हिसाबमा गएर फोटो थप्नुहोस्।',
        "Saved, but the photo was not sent. Open ${party['name']}'s balance and add the photo there.",
      );
    }
    if (!mounted) return;
    showMessage(context, message);
    Navigator.pop(context);
  }

  /// Off until there is a customer, when it is the customer's projects that are offered.
  Widget _projectButton() => OutlinedButton.icon(
    onPressed: _busy || (widget.kind != 'purchase' && _party == null) ? null : _pickProject,
    icon: const Icon(Icons.chair_alt),
    label: Text(
      _project == null
          ? tr('कुन प्रोजेक्टको लागि? (नछाने पनि हुन्छ)', 'For which project? (optional)')
          : tr('प्रोजेक्ट: ${_project!['name']}', 'Project: ${_project!['name']}'),
    ),
  );

  @override
  Widget build(BuildContext context) {
    const decimal = TextInputType.numberWithOptions(decimal: true);
    final text = Theme.of(context).textTheme;
    return UnsavedGuard(
      isChanged: _isChanged,
      busy: _busy,
      child: BackdropScaffold(
        appBar: AppBar(title: Text(entryKinds[widget.kind]!)),
        body: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            if ((widget.kind == 'received' || widget.kind == 'paid') &&
                widget.reminderId == null) ...[
              SegmentedButton(
                segments: [
                  ButtonSegment(value: false, label: Text(entryKinds[widget.kind]!)),
                  ButtonSegment(value: true, label: Text(_plan)),
                ],
                selected: {_later},
                onSelectionChanged: _busy
                    ? null
                    : (Set<bool> value) => setState(() => _later = value.first),
              ),
              const SizedBox(height: 20),
            ],
            OutlinedButton.icon(
              // A project is sold to its own customer, who also pays for it.
              onPressed:
                  _busy ||
                      widget.reminderId != null ||
                      (widget.kind != 'purchase' && widget.project != null)
                  ? null
                  : _pickParty,
              icon: const Icon(Icons.person_search),
              label: Text(
                _party?['name'] as String? ??
                    tr('ग्राहक वा साहु छान्नुहोस्', 'Choose a customer or supplier'),
              ),
            ),
            if (widget.kind == 'purchase') ...[
              if (_party?['pan'] == '')
                TextButton(
                  onPressed: _busy ? null : _addPan,
                  child: Text(tr('साहुको PAN नम्बर राख्ने', "Add the supplier's PAN")),
                )
              else if (_party?['pan'] != null)
                Text('PAN ${_party!['pan']}', textAlign: TextAlign.center),
              const SizedBox(height: 12),
              _projectButton(),
            ] else if (_later) ...[
              // A plan is not linked to a project.
            ] else if (widget.kind == 'received' && widget.project == null) ...[
              const SizedBox(height: 12),
              _projectButton(),
            ] else if (_project != null) ...[
              const SizedBox(height: 12),
              Text(
                tr('प्रोजेक्ट: ${_project!['name']}', 'Project: ${_project!['name']}'),
                style: text.titleLarge,
              ),
            ],
            const SizedBox(height: 20),
            TextField(
              controller: _amount,
              keyboardType: decimal,
              style: text.headlineMedium,
              decoration: InputDecoration(
                labelText: _isBill ? tr('जम्मा रकम', 'Total amount') : tr('रकम', 'Amount'),
                prefixText: rupeeSign,
              ),
            ),
            if (_isBill) ...[
              const SizedBox(height: 20),
              TextField(
                controller: _settled,
                keyboardType: decimal,
                style: text.headlineMedium,
                decoration: InputDecoration(
                  labelText: _settledLabel,
                  prefixText: rupeeSign,
                  helperText: tr(
                    'सबै उधारो भए खाली छोड्नुहोस्।',
                    'Leave empty if all of it is on credit.',
                  ),
                ),
              ),
            ],
            const SizedBox(height: 20),
            if (widget.kind == 'purchase') ...[
              TextField(
                controller: _billNumber,
                maxLength: 50,
                decoration: InputDecoration(
                  labelText: tr(
                    'साहुको बिल नं. (नलेखे पनि हुन्छ)',
                    "Supplier's bill no. (optional)",
                  ),
                  counterText: '',
                ),
              ),
              const SizedBox(height: 20),
            ],
            if (_later)
              FutureDayPicker(day: _dueDay, onChanged: (day) => setState(() => _dueDay = day))
            else
              ArrowPicker.day(day: _day, onChanged: (day) => setState(() => _day = day)),
            const SizedBox(height: 20),
            TextField(
              controller: _note,
              maxLength: 200,
              decoration: InputDecoration(
                labelText: _isBill
                    ? tr('के सामान? (नलेखे पनि हुन्छ)', 'What was it? (optional)')
                    : tr('टिपोट (नलेखे पनि हुन्छ)', 'Note (optional)'),
                counterText: '',
              ),
            ),
            const SizedBox(height: 20),
            if (widget.kind == 'discount' || _later)
              const SizedBox.shrink()
            else if (_photo == null)
              OutlinedButton.icon(
                onPressed: _busy
                    ? null
                    : () async {
                        final photo = await pickPhoto(context);
                        if (photo != null && mounted) {
                          setState(() => _photo = photo);
                        }
                      },
                icon: const Icon(Icons.photo_camera),
                label: Text(tr('बिलको फोटो थप्ने', 'Add a photo of the bill')),
              )
            else ...[
              Image.memory(
                _photo!,
                height: 200,
                semanticLabel: tr('बिलको फोटो', 'Photo of the bill'),
              ),
              DeleteButton(
                tooltip: tr('फोटो हटाउने', 'Remove photo'),
                onPressed: _busy ? null : () => setState(() => _photo = null),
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

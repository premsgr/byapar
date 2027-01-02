import 'package:material_ui/material_ui.dart';

import '../api/api_client.dart';
import '../theme/app_theme.dart';
import '../utils/format.dart';
import '../widgets/backdrop_scaffold.dart';
import '../widgets/call_button.dart';
import '../widgets/dialogs.dart';
import '../widgets/loader.dart';
import '../widgets/photo_picker.dart';
import '../widgets/save_bar.dart';
import 'entry_form_screen.dart';
import 'party_form_screen.dart';
import 'photo_screen.dart';
import '../utils/language.dart';

String partyBalance(num balance) => switch (balance) {
  > 0 => tr('पाउनु छ ${rupees(balance)}', 'To receive ${rupees(balance)}'),
  < 0 => tr('दिनु छ ${rupees(-balance)}', 'To pay ${rupees(-balance)}'),
  _ => tr('हिसाब मिल्यो', 'Settled'),
};

/// One customer's or supplier's balance and everything recorded with them.
class PartyScreen extends StatefulWidget {
  const PartyScreen({super.key, required this.api, required this.partyId, required this.name});
  final Api api;
  final int partyId;
  final String name;

  @override
  State<PartyScreen> createState() => _PartyScreenState();
}

class _PartyScreenState extends State<PartyScreen> {
  late Future<dynamic> _party;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  void _load() {
    _party = widget.api.get('/parties/${widget.partyId}');
  }

  Future<void> _open(Widget screen) async {
    await Navigator.push(context, MaterialPageRoute<Object?>(builder: (_) => screen));
    if (mounted) setState(_load);
  }

  Future<void> _run(Future<dynamic> Function() action) async {
    setState(() => _busy = true);
    try {
      await action();
      if (mounted) showMessage(context, tr('सेभ भयो', 'Saved'));
    } catch (error) {
      if (mounted) showMessage(context, error);
    } finally {
      if (mounted) {
        setState(() {
          _busy = false;
          _load();
        });
      }
    }
  }

  Future<void> _cancel(Json entry) async {
    final question = tr(
      '${widget.name}\n${entryKinds[entry['kind']]} ${rupees(entry['amount'] as num)} रद्द गर्ने?',
      '${widget.name}\nCancel ${entryKinds[entry['kind']]} ${rupees(entry['amount'] as num)}?',
    );
    if (!await confirm(context, question, yes: tr('हो, रद्द', 'Yes, cancel it'), danger: true) ||
        !mounted) {
      return;
    }
    await _run(() => widget.api.post('/entries/${entry['id']}/void'));
  }

  Future<void> _setBillNumber(Json entry, List<dynamic> entries) async {
    final old = entry['billNumber'] as String;
    final typed = await askText(context, tr('साहुको बिल नं.', "Supplier's bill no."), initial: old);
    if (typed == null || !mounted) return;
    final billNumber = englishDigits(typed);
    if (billNumber == old) return;
    final same = billNumber.isEmpty
        ? null
        : sameBill(entries, billNumber, id: entry['id'] as String);
    if (same != null && !await confirmSameBill(context, widget.name, same)) {
      return;
    }
    if (!mounted) return;
    await _run(() => widget.api.patch('/entries/${entry['id']}', {'billNumber': billNumber}));
  }

  Future<void> _addPhoto(Json entry) async {
    final photo = await pickPhoto(context);
    if (photo == null || !mounted) return;
    await _run(() => widget.api.putPhoto('/entries/${entry['id']}/photo', photo));
  }

  @override
  Widget build(BuildContext context) => Loader(
    future: _party,
    onRetry: () => setState(_load),
    builder: (data) => _content(data as Json),
    frame: (body) => BackdropScaffold(
      appBar: AppBar(title: Text(widget.name)),
      body: body,
    ),
  );

  Widget _content(Json party) {
    final text = Theme.of(context).textTheme;
    final balance = party['balance'] as num;
    final entries = party['entries'] as List;
    final kind = balance < 0 ? 'paid' : 'received';
    return BackdropScaffold(
      appBar: AppBar(
        title: Text(party['name'] as String),
        actions: [
          TextButton(
            onPressed: () => _open(PartyFormScreen(api: widget.api, party: party)),
            child: Text(tr('सच्याउने', 'Edit')),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          Text(partyBalance(balance), style: text.headlineMedium),
          if ((party['phone'] as String).isNotEmpty)
            Row(
              children: [
                Expanded(child: Text(tr('फोन ${party['phone']}', 'Phone ${party['phone']}'))),
                CallButton(party['phone'] as String),
              ],
            ),
          if (party['pan'] != '') Text('PAN ${party['pan']}'),
          if (party['openingBalance'] != 0)
            Text(
              tr(
                'कापीको पुरानो हिसाब: ${partyBalance(party['openingBalance'] as num)}',
                'Old balance from the notebook: ${partyBalance(party['openingBalance'] as num)}',
              ),
            ),
          const SizedBox(height: 12),
          if (entries.isEmpty) Text(tr('अहिलेसम्म केही लेखिएको छैन।', 'Nothing recorded yet.')),
          for (final e in entries) _entry(e as Json, entries),
        ],
      ),
      bottomNavigationBar: balance == 0
          ? null
          : SaveBar(
              label: entryKinds[kind]!,
              busy: _busy,
              onPressed: () => _open(EntryFormScreen(api: widget.api, kind: kind, party: party)),
            ),
    );
  }

  Widget _entry(Json entry, List<dynamic> entries) {
    final text = Theme.of(context).textTheme;
    final settled = entry['settled'] as num;
    final voided = entry['voided'] == true;
    final note = entry['note'] as String;
    return Padding(
      padding: const EdgeInsets.only(top: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '${entryKinds[entry['kind']]} ${rupees(entry['amount'] as num)}',
            style: voided
                ? text.titleLarge?.copyWith(decoration: TextDecoration.lineThrough)
                : text.titleLarge,
          ),
          if (settled > 0)
            Text(
              tr(
                '${entry['kind'] == 'sale' ? 'त्यति बेलै पाएको' : 'त्यति बेलै दिएको'} ${rupees(settled)}',
                '${entry['kind'] == 'sale' ? 'Received on the spot' : 'Paid on the spot'} ${rupees(settled)}',
              ),
            ),
          Text(dayLabel(fromApiDate(entry['date'] as String))),
          if (entry['projectName'] != null)
            Text(tr('प्रोजेक्ट: ${entry['projectName']}', 'Project: ${entry['projectName']}')),
          if (entry['billNumber'] != '')
            Text(
              tr(
                'साहुको बिल नं. ${entry['billNumber']}',
                "Supplier's bill no. ${entry['billNumber']}",
              ),
            ),
          if (note.isNotEmpty) Text(note),
          if (voided) Text(tr('रद्द भयो', 'Cancelled')),
          Wrap(
            spacing: 8,
            children: [
              if (entry['hasPhoto'] == true)
                TextButton.icon(
                  onPressed: () => _open(
                    PhotoScreen(
                      api: widget.api,
                      path: '/entries/${entry['id']}/photo',
                      title: tr('बिलको फोटो', 'Photo of the bill'),
                    ),
                  ),
                  icon: const Icon(Icons.image),
                  label: Text(tr('फोटो हेर्ने', 'View photo')),
                )
              else if (!voided)
                TextButton.icon(
                  onPressed: _busy ? null : () => _addPhoto(entry),
                  icon: const Icon(Icons.photo_camera),
                  label: Text(tr('फोटो थप्ने', 'Add photo')),
                ),
              if (entry['kind'] == 'purchase' && !voided)
                TextButton.icon(
                  onPressed: _busy ? null : () => _setBillNumber(entry, entries),
                  icon: const Icon(Icons.receipt_long),
                  label: Text(
                    entry['billNumber'] == ''
                        ? tr('बिल नं. थप्ने', 'Add bill no.')
                        : tr('बिल नं. सच्याउने', 'Edit bill no.'),
                  ),
                ),
              if (!voided)
                TextButton(
                  style: dangerText,
                  onPressed: _busy ? null : () => _cancel(entry),
                  child: Text(tr('रद्द गर्ने', 'Cancel it')),
                ),
            ],
          ),
          const Divider(),
        ],
      ),
    );
  }
}

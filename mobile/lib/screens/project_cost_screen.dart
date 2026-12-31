import 'package:material_ui/material_ui.dart';

import '../api/api_client.dart';
import '../utils/format.dart';
import '../widgets/arrow_picker.dart';
import '../widgets/backdrop_scaffold.dart';
import '../widgets/dialogs.dart';
import '../widgets/save_bar.dart';
import '../widgets/unsaved_guard.dart';
import '../utils/language.dart';

Map<String, String> get costKinds => {
  'other': tr('भाडा / अरू', 'Transport / other'),
  'material': tr('सामान', 'Material'),
  'labour': tr('ज्याला', 'Labour'),
};

/// Records a project cost that is neither attendance nor a purchase from a supplier.
class ProjectCostScreen extends StatefulWidget {
  const ProjectCostScreen({super.key, required this.api, required this.project});
  final Api api;
  final Json project;

  @override
  State<ProjectCostScreen> createState() => _ProjectCostScreenState();
}

class _ProjectCostScreenState extends State<ProjectCostScreen> {
  final _amount = TextEditingController();
  final _note = TextEditingController();
  var _id = newId();
  var _kind = 'other';
  var _day = today;
  bool _busy = false;

  @override
  void dispose() {
    _amount.dispose();
    _note.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final amount = parseNumber(_amount.text);
    if (amount == null || amount <= 0) {
      return showMessage(context, tr('रकम लेख्नुहोस्', 'Enter the amount'));
    }
    final question = tr(
      '${widget.project['name']}\n${costKinds[_kind]} खर्च ${rupees(amount)}',
      '${widget.project['name']}\n${costKinds[_kind]} cost ${rupees(amount)}',
    );
    if (!await confirm(context, question, yes: tr('हो, ठीक छ', 'Yes, correct')) || !mounted) {
      return;
    }

    setState(() => _busy = true);
    try {
      await widget.api.post('/projects/${widget.project['id']}/costs', {
        'id': _id,
        'kind': _kind,
        'amount': amount,
        'date': apiDate(_day),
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
    isChanged: () => _amount.text.isNotEmpty || _note.text.isNotEmpty,
    busy: _busy,
    child: BackdropScaffold(
      appBar: AppBar(title: Text(tr('अरू खर्च', 'Other cost'))),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Text('${widget.project['name']}', style: Theme.of(context).textTheme.titleLarge),
          const SizedBox(height: 20),
          SegmentedButton(
            showSelectedIcon: false,
            segments: [
              for (final MapEntry(:key, :value) in costKinds.entries)
                ButtonSegment(
                  value: key,
                  label: Text(value, textAlign: TextAlign.center),
                ),
            ],
            selected: {_kind},
            onSelectionChanged: (value) => setState(() => _kind = value.first),
          ),
          const SizedBox(height: 12),
          Text(switch (_kind) {
            'labour' => tr(
              'हाजिरीमा लेखेको कामदारको ज्याला आफैँ जोडिन्छ। यहाँ बाहिरको मान्छेको मात्र लेख्नुहोस्।',
              "Employees' labour from the attendance is added by itself. Record only outside workers here.",
            ),
            'material' => tr(
              'साहुबाट किनेको सामान “सामान किनेको” मा लेख्नुहोस्। गन्ती राखेको सामान “स्टक” बाट प्रयोग भयो लेख्नुहोस्। यहाँ बाँकी सानातिना मात्र।',
              'Record material from a supplier under “Purchase”, and counted material as used under “Stock”. Only small remaining things go here.',
            ),
            _ => tr('गाडी भाडा, साइटको खर्च जस्ता।', 'Such as transport or site costs.'),
          }),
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
              labelText: tr('के को खर्च? (नलेखे पनि हुन्छ)', 'What was it for? (optional)'),
              counterText: '',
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
}

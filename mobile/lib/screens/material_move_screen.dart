import 'package:material_ui/material_ui.dart';

import '../api/api_client.dart';
import '../utils/format.dart';
import '../widgets/arrow_picker.dart';
import '../widgets/backdrop_scaffold.dart';
import '../widgets/dialogs.dart';
import '../widgets/save_bar.dart';
import '../widgets/unsaved_guard.dart';
import 'project_picker_screen.dart';
import '../utils/language.dart';

/// Records material that came in, or that was used.
class MaterialMoveScreen extends StatefulWidget {
  const MaterialMoveScreen({
    super.key,
    required this.api,
    required this.material,
    required this.isUse,
  });
  final Api api;
  final Json material;
  final bool isUse;

  @override
  State<MaterialMoveScreen> createState() => _MaterialMoveScreenState();
}

class _MaterialMoveScreenState extends State<MaterialMoveScreen> {
  final _quantity = TextEditingController();
  final _note = TextEditingController();

  /// Using some starts with the price it last came in at.
  late final _startPrice = widget.isUse && widget.material['price'] != null
      ? number(widget.material['price'] as num)
      : '';
  late final _price = TextEditingController(text: _startPrice);
  late final _unit = widget.material['unit'] as String;
  Json? _project;
  var _id = newId();
  var _day = today;
  bool _busy = false;

  /// The price of used material only matters as a cost of a project.
  bool get _asksPrice => !widget.isUse || _project != null;

  @override
  void dispose() {
    for (final field in [_quantity, _price, _note]) {
      field.dispose();
    }
    super.dispose();
  }

  Future<void> _pickProject() async {
    final project = await Navigator.push(
      context,
      MaterialPageRoute<Json>(builder: (_) => ProjectPickerScreen(api: widget.api)),
    );
    if (project != null && mounted) {
      setState(() => _project = project['id'] == null ? null : project);
    }
  }

  Future<void> _save() async {
    final quantity = parseNumber(_quantity.text);
    final price = !_asksPrice || _price.text.trim().isEmpty ? 0.0 : parseNumber(_price.text);
    if (quantity == null || quantity <= 0) {
      return showMessage(context, tr('कति $_unit लेख्नुहोस्', 'Enter the quantity in $_unit'));
    }
    if (widget.isUse && quantity > (widget.material['quantity'] as num)) {
      return showMessage(context, ApiException('not_enough'));
    }
    if (price == null || price < 0) {
      return showMessage(context, tr('दाम मिलेन', 'The price is not valid'));
    }
    // Without a price the project would look cheaper than it is.
    if (_project != null && price == 0) {
      return showMessage(context, tr('एक $_unitको दाम लेख्नुहोस्', 'Enter the price per $_unit'));
    }

    setState(() => _busy = true);
    try {
      await widget.api.post('/materials/${widget.material['id']}/moves', {
        'id': _id,
        'kind': widget.isUse ? 'used' : 'in',
        'quantity': quantity,
        'price': price,
        'projectId': ?_project?['id'],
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
  Widget build(BuildContext context) {
    const decimal = TextInputType.numberWithOptions(decimal: true);
    final text = Theme.of(context).textTheme;
    final cost = (parseNumber(_quantity.text) ?? 0) * (parseNumber(_price.text) ?? 0);
    return UnsavedGuard(
      isChanged: () =>
          _quantity.text.isNotEmpty ||
          _note.text.isNotEmpty ||
          _price.text != _startPrice ||
          _project != null,
      busy: _busy,
      child: BackdropScaffold(
        appBar: AppBar(
          title: Text(
            widget.isUse ? tr('प्रयोग भयो', 'Material used') : tr('सामान आयो', 'Material received'),
          ),
        ),
        body: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            Text('${widget.material['name']}', style: text.headlineSmall),
            Text(
              tr(
                'अहिले ${number(widget.material['quantity'] as num)} $_unit छ',
                '${number(widget.material['quantity'] as num)} $_unit in stock now',
              ),
            ),
            const SizedBox(height: 20),
            TextField(
              controller: _quantity,
              keyboardType: decimal,
              onChanged: (_) => setState(() {}),
              style: text.headlineMedium,
              decoration: InputDecoration(labelText: tr('कति $_unit?', 'How many $_unit?')),
            ),
            if (widget.isUse) ...[
              const SizedBox(height: 20),
              OutlinedButton.icon(
                onPressed: _busy ? null : _pickProject,
                icon: const Icon(Icons.chair_alt),
                label: Text(
                  _project == null
                      ? tr('कुन प्रोजेक्टमा? (नछाने पनि हुन्छ)', 'For which project? (optional)')
                      : tr('प्रोजेक्ट: ${_project!['name']}', 'Project: ${_project!['name']}'),
                ),
              ),
            ],
            if (_asksPrice) ...[
              const SizedBox(height: 20),
              TextField(
                controller: _price,
                keyboardType: decimal,
                onChanged: (_) => setState(() {}),
                decoration: InputDecoration(
                  labelText: tr(
                    'एक $_unitको दाम${widget.isUse ? '' : ' (नलेखे पनि हुन्छ)'}',
                    'Price per $_unit${widget.isUse ? '' : ' (optional)'}',
                  ),
                  prefixText: rupeeSign,
                  helperMaxLines: 3,
                  helperText: widget.isUse
                      ? tr(
                          'प्रोजेक्टमा ${rupees(cost)} खर्च जोडिन्छ। यही प्रोजेक्टको नाममा किनेको सामान भए प्रोजेक्ट नछान्नुहोस्, नत्र खर्च दोहोरिन्छ।',
                          "${rupees(cost)} is added to the project's cost. If this was bought in the project's name, don't choose the project, or it counts twice.",
                        )
                      : tr(
                          'साहुको पैसाको हिसाब किनबेचमा छुट्टै लेख्नुहोस्।',
                          "Record the supplier's money separately, under purchases and sales.",
                        ),
                ),
              ),
            ],
            const SizedBox(height: 20),
            ArrowPicker.day(day: _day, onChanged: (day) => setState(() => _day = day)),
            const SizedBox(height: 20),
            TextField(
              controller: _note,
              maxLength: 200,
              decoration: InputDecoration(
                labelText: tr('टिपोट (नलेखे पनि हुन्छ)', 'Note (optional)'),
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
}

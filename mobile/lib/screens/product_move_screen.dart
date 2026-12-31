import 'package:material_ui/material_ui.dart';

import '../api/api_client.dart';
import '../utils/format.dart';
import '../widgets/arrow_picker.dart';
import '../widgets/backdrop_scaffold.dart';
import '../widgets/dialogs.dart';
import '../widgets/save_bar.dart';
import '../widgets/unsaved_guard.dart';
import '../utils/language.dart';

/// Every stage in the order the work is done.
Map<String, String> get stages => {
  'parts': tr('पार्ट्स तयार', 'Parts ready'),
  'joined': tr('जोडेको, रङ बाँकी', 'Joined, not painted'),
  'painted': tr('रङ लगाएको, तयार', 'Painted, ready'),
  'delivered': tr('ग्राहकलाई पठाएको', 'Delivered to customer'),
};

/// The stages that are still in the workshop.
const stockStages = ['parts', 'joined', 'painted'];

/// Adds newly made pieces, or moves some from one stage to a later one.
class ProductMoveScreen extends StatefulWidget {
  const ProductMoveScreen({super.key, required this.api, required this.product, this.from});
  final Api api;
  final Json product;

  /// The stage they leave. Null for newly made pieces.
  final String? from;

  @override
  State<ProductMoveScreen> createState() => _ProductMoveScreenState();
}

class _ProductMoveScreenState extends State<ProductMoveScreen> {
  final _quantity = TextEditingController();
  final _note = TextEditingController();
  late final List<String> _choices = widget.from == null
      ? stockStages
      : stages.keys.skip(stockStages.indexOf(widget.from!) + 1).toList();
  late String _to = _choices.first;
  late final _has = widget.from == null ? null : widget.product[widget.from] as int;
  var _id = newId();
  var _day = today;
  bool _busy = false;

  @override
  void dispose() {
    _quantity.dispose();
    _note.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final quantity = parseNumber(_quantity.text);
    if (quantity == null || quantity < 1 || quantity != quantity.roundToDouble()) {
      return showMessage(context, tr('कति वटा लेख्नुहोस्', 'Enter the quantity'));
    }
    if (_has != null && quantity > _has) {
      return showMessage(context, ApiException('not_enough'));
    }

    setState(() => _busy = true);
    try {
      await widget.api.post('/products/${widget.product['id']}/moves', {
        'id': _id,
        'from': widget.from,
        'to': _to,
        'quantity': quantity.toInt(),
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
    final text = Theme.of(context).textTheme;
    return UnsavedGuard(
      isChanged: () => _quantity.text.isNotEmpty || _note.text.isNotEmpty,
      busy: _busy,
      child: BackdropScaffold(
        appBar: AppBar(title: Text(widget.product['name'] as String)),
        body: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            if (widget.from != null) ...[
              Text(
                tr(
                  '${stages[widget.from]}: ${number(_has!)} वटा',
                  '${stages[widget.from]}: ${number(_has)} pcs',
                ),
                style: text.titleLarge,
              ),
              const SizedBox(height: 20),
            ],
            TextField(
              controller: _quantity,
              keyboardType: TextInputType.number,
              style: text.headlineMedium,
              decoration: InputDecoration(
                labelText: tr('कति वटा?', 'How many?'),
                helperText: widget.from == null
                    ? tr('पार्ट्स भए पूरा सेट गन्नुहोस्।', 'Count parts as whole sets.')
                    : null,
              ),
            ),
            const SizedBox(height: 20),
            Text(
              widget.from == null
                  ? tr('कुन अवस्थामा छ?', 'What stage is it at?')
                  : tr('अब कहाँ सार्ने?', 'Move it where?'),
              style: text.titleLarge,
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final stage in _choices)
                  ChoiceChip(
                    label: Text(stages[stage]!),
                    labelStyle: const TextStyle(fontSize: 17),
                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 14),
                    selected: _to == stage,
                    onSelected: (_) => setState(() => _to = stage),
                  ),
              ],
            ),
            if (_to == 'delivered')
              Padding(
                padding: EdgeInsets.only(top: 12),
                child: Text(
                  tr(
                    'यसले गन्ती मात्र घटाउँछ। पैसाको हिसाब किनबेच वा प्रोजेक्टमा लेख्नुहोस्।',
                    'This only lowers the count. Record the money under purchases and sales, or in the project.',
                  ),
                ),
              ),
            const SizedBox(height: 20),
            ArrowPicker.day(day: _day, onChanged: (day) => setState(() => _day = day)),
            const SizedBox(height: 20),
            TextField(
              controller: _note,
              maxLength: 200,
              decoration: InputDecoration(
                labelText: _to == 'delivered'
                    ? tr('कसलाई? (नलेखे पनि हुन्छ)', 'To whom? (optional)')
                    : tr('टिपोट (नलेखे पनि हुन्छ)', 'Note (optional)'),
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

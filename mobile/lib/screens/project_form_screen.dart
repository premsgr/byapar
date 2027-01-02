import 'package:material_ui/material_ui.dart';

import '../api/api_client.dart';
import '../utils/format.dart';
import '../widgets/backdrop_scaffold.dart';
import '../widgets/delete_button.dart';
import '../widgets/dialogs.dart';
import '../widgets/product_photo.dart';
import '../widgets/save_bar.dart';
import '../widgets/unsaved_guard.dart';
import 'party_picker_screen.dart';
import 'product_picker_screen.dart';
import '../utils/language.dart';

/// The text fields of one item, such as 12 chairs at 4,500 each.
class _ItemFields {
  _ItemFields([Json? item])
    : name = TextEditingController(text: item?['name'] as String?),
      quantity = TextEditingController(text: _text(item?['quantity'])),
      price = TextEditingController(text: _text(item?['price'])),
      size = TextEditingController(text: item?['size'] as String?),
      note = TextEditingController(text: item?['note'] as String?),
      product = item?['productId'] == null
          ? null
          : {
              'id': item!['productId'],
              'name': item['name'],
              'code': item['code'],
              'photo': item['photo'],
            };

  final TextEditingController name, quantity, price, size, note;
  List<TextEditingController> get _fields => [name, quantity, price, size, note];

  /// The product it is, for the code and photo on the bill. Null when its name was typed on the bill that started the project.
  Json? product;

  static String _text(dynamic value) => value == null || value == 0 ? '' : number(value as num);

  bool get isEmpty => typed.trim().isEmpty;
  String get typed => [for (final field in _fields) field.text, product?['id'] ?? ''].join('\n');

  /// An empty price means it is not agreed yet.
  double? get priceValue => price.text.trim().isEmpty ? 0 : parseNumber(price.text);
  double get total => (parseNumber(quantity.text) ?? 0) * (priceValue ?? 0);

  void dispose() {
    for (final field in _fields) {
      field.dispose();
    }
  }
}

/// Adds a project or changes its customer and items.
class ProjectFormScreen extends StatefulWidget {
  const ProjectFormScreen({super.key, required this.api, this.project});
  final Api api;
  final Json? project;

  @override
  State<ProjectFormScreen> createState() => _ProjectFormScreenState();
}

class _ProjectFormScreenState extends State<ProjectFormScreen> {
  late final _old = widget.project;
  late final _id = _old?['id'] as String? ?? newId();
  late final _name = TextEditingController(text: _old?['name'] as String?);
  late final _note = TextEditingController(text: _old?['note'] as String?);
  late final _items = [
    for (final item in _old?['items'] as List? ?? [null]) _ItemFields(item as Json?),
  ];
  late int? _partyId = _old?['partyId'] as int?;
  late String? _partyName = _old?['partyName'] as String?;
  bool _busy = false;

  String get _typed =>
      [_name.text, _note.text, _partyId, for (final item in _items) item.typed].join('\n');
  late final String _before;

  @override
  void initState() {
    super.initState();
    _before = _typed;
  }

  @override
  void dispose() {
    _name.dispose();
    _note.dispose();
    for (final item in _items) {
      item.dispose();
    }
    super.dispose();
  }

  Future<void> _pickParty() async {
    final party = await Navigator.push(
      context,
      MaterialPageRoute<Json>(builder: (_) => PartyPickerScreen(api: widget.api)),
    );
    if (party == null || !mounted) return;
    setState(() {
      _partyId = party['id'] as int;
      _partyName = party['name'] as String;
    });
  }

  /// Fills in the product's name, and its price unless he has already typed one.
  Future<void> _pickProduct(_ItemFields item) async {
    final product = await Navigator.push(
      context,
      MaterialPageRoute<Json>(builder: (_) => ProductPickerScreen(api: widget.api)),
    );
    if (product == null || !mounted) return;
    setState(() {
      item.product = product;
      item.name.text = product['name'] as String;
      if (item.price.text.trim().isEmpty) {
        item.price.text = _ItemFields._text(product['price']);
      }
    });
  }

  Future<void> _remove(_ItemFields item) async {
    if (!item.isEmpty) {
      final name = item.name.text.trim();
      if (!await confirm(
            context,
            tr(
              '${name.isEmpty ? 'यो सामान' : name} हटाउने?',
              'Remove ${name.isEmpty ? 'this item' : name}?',
            ),
            yes: tr('हो, हटाउने', 'Yes, remove'),
            danger: true,
          ) ||
          !mounted) {
        return;
      }
    }
    setState(() => _items.remove(item));
    // The text fields still use the controllers until the next frame.
    WidgetsBinding.instance.addPostFrameCallback((_) => item.dispose());
  }

  Future<void> _save() async {
    final items = _items.where((item) => !item.isEmpty).toList();
    if (_name.text.trim().isEmpty) {
      return showMessage(context, tr('प्रोजेक्टको नाम लेख्नुहोस्', 'Enter the project name'));
    }
    if (_partyId == null) {
      return showMessage(context, tr('ग्राहक छान्नुहोस्', 'Choose a customer'));
    }
    if (items.isEmpty) {
      return showMessage(context, tr('कम्तीमा एउटा सामान लेख्नुहोस्', 'Enter at least one item'));
    }
    for (final item in items) {
      final name = item.name.text.trim();
      final quantity = parseNumber(item.quantity.text);
      final price = item.priceValue;
      if (name.isEmpty) {
        return showMessage(context, tr('सामान छान्नुहोस्', 'Choose the item'));
      }
      if (quantity == null || quantity <= 0) {
        return showMessage(context, tr('$name: कति वटा लेख्नुहोस्', '$name: enter the quantity'));
      }
      if (price == null || price < 0) {
        return showMessage(context, tr('$name: दाम मिलेन', '$name: the price is not valid'));
      }
    }

    setState(() => _busy = true);
    try {
      await widget.api.put('/projects/$_id', {
        'name': _name.text.trim(),
        'partyId': _partyId,
        'note': _note.text.trim(),
        'items': [
          for (final item in items)
            {
              'name': item.name.text.trim(),
              'quantity': parseNumber(item.quantity.text),
              'price': item.priceValue,
              'size': item.size.text.trim(),
              'note': item.note.text.trim(),
              'productId': item.product?['id'],
            },
        ],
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
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final total = _items.fold(0.0, (sum, item) => sum + item.total);
    return UnsavedGuard(
      isChanged: () => _typed != _before,
      busy: _busy,
      child: BackdropScaffold(
        appBar: AppBar(
          title: Text(
            _old == null
                ? tr('नयाँ प्रोजेक्ट', 'New project')
                : tr('प्रोजेक्ट सच्याउने', 'Edit project'),
          ),
        ),
        // Not a ListView: every item must stay in place while he scrolls between fields.
        body: SingleChildScrollView(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 20,
            children: [
              TextField(
                controller: _name,
                maxLength: 100,
                decoration: InputDecoration(
                  labelText: tr('प्रोजेक्टको नाम', 'Project name'),
                  helperText: tr('जस्तै: होटलको फर्निचर', 'For example: hotel furniture'),
                  counterText: '',
                ),
              ),
              OutlinedButton.icon(
                onPressed: _busy ? null : _pickParty,
                icon: const Icon(Icons.person_search),
                label: Text(_partyName ?? tr('ग्राहक छान्नुहोस्', 'Choose a customer')),
              ),
              TextField(
                controller: _note,
                maxLength: 200,
                decoration: InputDecoration(
                  labelText: tr('ठेगाना वा टिपोट (नलेखे पनि हुन्छ)', 'Address or note (optional)'),
                  counterText: '',
                ),
              ),
              Text(tr('के के बनाउने?', 'What to make?'), style: text.titleLarge),
              for (final item in _items) _itemCard(item),
              OutlinedButton.icon(
                onPressed: _busy ? null : () => setState(() => _items.add(_ItemFields())),
                icon: const Icon(Icons.add),
                label: Text(tr('अर्को सामान थप्ने', 'Add another item')),
              ),
              Text(
                tr('जम्मा दाम ${rupees(total)}', 'Total price ${rupees(total)}'),
                style: text.headlineSmall,
              ),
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

  /// Looks like a dropdown, and opens the list of products to search or add to.
  Widget _productField(_ItemFields item) {
    final name = item.name.text;
    final code = item.product?['code'];
    return Semantics(
      button: true,
      child: InkWell(
        onTap: _busy ? null : () => _pickProduct(item),
        child: InputDecorator(
          isEmpty: name.isEmpty,
          decoration: InputDecoration(
            labelText: tr('सामान छान्नुहोस्', 'Choose the item'),
            helperText: code == null ? null : tr('कोड $code', 'Code $code'),
            suffixIcon: const Icon(Icons.arrow_drop_down),
          ),
          child: name.isEmpty ? null : Text(name),
        ),
      ),
    );
  }

  Widget _itemCard(_ItemFields item) {
    const decimal = TextInputType.numberWithOptions(decimal: true);
    return Card.outlined(
      key: ObjectKey(item),
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 16,
          children: [
            Row(
              spacing: 12,
              children: [
                if (item.product case final product?)
                  ProductPhoto(api: widget.api, product: product),
                Expanded(child: _productField(item)),
              ],
            ),
            TextField(
              controller: item.size,
              maxLength: 50,
              decoration: InputDecoration(
                labelText: tr('साइज (नलेखे पनि हुन्छ)', 'Size (optional)'),
                helperText: tr('जस्तै: ६ x ४ फिट', 'For example: 6 x 4 ft'),
                counterText: '',
              ),
            ),
            Row(
              spacing: 12,
              children: [
                Expanded(
                  flex: 2,
                  child: TextField(
                    controller: item.quantity,
                    keyboardType: decimal,
                    onChanged: (_) => setState(() {}),
                    decoration: InputDecoration(labelText: tr('कति वटा', 'Quantity')),
                  ),
                ),
                Expanded(
                  flex: 3,
                  child: TextField(
                    controller: item.price,
                    keyboardType: decimal,
                    onChanged: (_) => setState(() {}),
                    decoration: InputDecoration(
                      labelText: tr('एउटाको दाम', 'Price of one'),
                      prefixText: rupeeSign,
                    ),
                  ),
                ),
              ],
            ),
            TextField(
              controller: item.note,
              maxLength: 500,
              minLines: 1,
              maxLines: 5,
              decoration: InputDecoration(
                labelText: tr('विशेष कुरा (नलेखे पनि हुन्छ)', 'Special requirements (optional)'),
                helperText: tr(
                  'जस्तै: कुना गोलो, सिसाको माथि। कामदारले पनि देख्छन्।',
                  'For example: round corners, glass top. Employees see this too.',
                ),
                counterText: '',
              ),
            ),
            Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text(rupees(item.total), style: Theme.of(context).textTheme.titleLarge),
                if (_items.length > 1)
                  DeleteButton(
                    tooltip: tr('यो सामान हटाउने', 'Remove this item'),
                    onPressed: _busy ? null : () => _remove(item),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

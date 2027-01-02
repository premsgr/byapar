import 'package:material_ui/material_ui.dart';

import '../api/api_client.dart';
import '../utils/format.dart';
import '../widgets/amount_line.dart';
import '../widgets/backdrop_scaffold.dart';
import '../widgets/delete_button.dart';
import '../widgets/dialogs.dart';
import '../widgets/loader.dart';
import '../widgets/product_photo.dart';
import '../widgets/save_bar.dart';
import '../widgets/screen_actions.dart';
import '../widgets/unsaved_guard.dart';
import 'business_screen.dart';
import 'party_picker_screen.dart';
import 'product_picker_screen.dart';
import '../utils/language.dart';

/// A line he adds himself: a product, or with none, something he types, such as a repair.
class _Line {
  _Line([this.product])
    : quantity = TextEditingController(text: number(1)),
      price = TextEditingController(
        text: product == null || product['price'] == 0 ? null : number(product['price'] as num),
      );

  final Json? product;
  final name = TextEditingController();
  final TextEditingController quantity, price;

  String get label => product?['name'] as String? ?? name.text.trim();

  /// Null when it is not a whole number.
  int? get count {
    final typed = parseNumber(quantity.text);
    return typed == null || typed < 1 || typed != typed.roundToDouble() ? null : typed.toInt();
  }

  double? get priceValue => parseNumber(price.text);
  double get amount => ((count ?? 0) * (priceValue ?? 0) * 100).round() / 100;

  void dispose() {
    for (final field in [name, quantity, price]) {
      field.dispose();
    }
  }
}

/// Makes the bill of a project from its items, or from lines he adds, which can start a new project.
/// Closes with the new bill's id.
class BillFormScreen extends StatefulWidget {
  const BillFormScreen({super.key, required this.api, this.project});
  final Api api;
  final Json? project;

  @override
  State<BillFormScreen> createState() => _BillFormScreenState();
}

class _BillFormScreenState extends State<BillFormScreen> with ScreenActions {
  late Future<dynamic> _business;
  final _discount = TextEditingController();
  final _settled = TextEditingController();
  final _lines = <_Line>[];
  late final _project = widget.project;

  /// Null until he has chosen one. A project has its own.
  late int? _partyId = _project?['partyId'] as int?;
  late String? _partyName = _project?['partyName'] as String?;
  late var _customer = _project?['customer'] as Json? ?? const {'address': '', 'pan': ''};
  late final _address = TextEditingController(text: _customer['address'] as String);
  late final _pan = TextEditingController(text: _customer['pan'] as String);
  var _id = newId();

  /// The items still have to be made, so the bill starts a project instead of taking them from stock.
  bool _toMake = false;
  final _projectName = TextEditingController();
  var _projectId = newId();

  @override
  void load() {
    _business = widget.api.get('/business');
  }

  @override
  void dispose() {
    for (final field in [_discount, _settled, _address, _pan, _projectName]) {
      field.dispose();
    }
    for (final line in _lines) {
      line.dispose();
    }
    super.dispose();
  }

  /// Null when it is not a number.
  static double? _optional(TextEditingController field) =>
      field.text.trim().isEmpty ? 0 : parseNumber(field.text);
  double? get _discountValue => _optional(_discount);

  num get _subtotal =>
      _project?['price'] as num? ?? _lines.fold<num>(0, (sum, line) => sum + line.amount);

  ({num vat, num total}) _totals(Json business) {
    final taxable = _subtotal - (_discountValue ?? 0);
    final vat = business['vatRegistered'] == true
        ? (taxable * (business['vatRate'] as num)).round() / 100
        : 0;
    return (vat: vat, total: taxable + vat);
  }

  Future<void> _pickParty() async {
    final picked = await Navigator.push(
      context,
      MaterialPageRoute<Json>(builder: (_) => PartyPickerScreen(api: widget.api)),
    );
    if (picked == null || !mounted) return;
    setState(() => busy = true);
    try {
      // With the address and PAN of the customer's last bill.
      final party = await widget.api.get('/parties/${picked['id']}') as Json;
      if (!mounted) return;
      _partyId = party['id'] as int;
      _partyName = party['name'] as String;
      _customer = party['customer'] as Json;
      _address.text = _customer['address'] as String;
      _pan.text = _customer['pan'] as String;
    } catch (error) {
      if (mounted) showMessage(context, error);
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> _addProduct() async {
    final product = await Navigator.push(
      context,
      MaterialPageRoute<Json>(builder: (_) => ProductPickerScreen(api: widget.api)),
    );
    if (product != null && mounted) setState(() => _lines.add(_Line(product)));
  }

  Future<void> _remove(_Line line) async {
    if (line.label.isNotEmpty || line.price.text.isNotEmpty) {
      final name = line.label.isEmpty ? tr('यो सामान', 'this item') : line.label;
      if (!await confirm(
            context,
            tr('$name हटाउने?', 'Remove $name?'),
            yes: tr('हो, हटाउने', 'Yes, remove'),
            danger: true,
          ) ||
          !mounted) {
        return;
      }
    }
    setState(() => _lines.remove(line));
    // The text fields still use the controllers until the next frame.
    WidgetsBinding.instance.addPostFrameCallback((_) => line.dispose());
  }

  /// What is wrong with the customer or the lines, or null.
  String? get _lineError {
    if (_partyId == null) return tr('ग्राहक छान्नुहोस्', 'Choose a customer');
    if (_toMake && _projectName.text.trim().isEmpty) {
      return tr('प्रोजेक्टको नाम लेख्नुहोस्', 'Enter the project name');
    }
    if (_lines.isEmpty) {
      return tr('कम्तीमा एउटा सामान थप्नुहोस्', 'Add at least one item');
    }
    for (final line in _lines) {
      if (line.label.isEmpty) {
        return tr('सामान वा कामको नाम लेख्नुहोस्', 'Enter the name of the item or work');
      }
      if (line.count == null) {
        return tr('${line.label}: कति वटा लेख्नुहोस्', '${line.label}: enter the quantity');
      }
      if ((line.priceValue ?? 0) < 0.01) {
        return tr('${line.label}: दाम लेख्नुहोस्', '${line.label}: enter the price');
      }
    }
    return null;
  }

  /// The products billed for more than the finished pieces in stock. Two lines can have the same one.
  List<String> get _short {
    final wanted = <Object?, int>{};
    final products = <Object?, Json>{};
    for (final line in _lines) {
      final product = line.product;
      if (product == null) continue;
      products[product['id']] = product;
      wanted[product['id']] = (wanted[product['id']] ?? 0) + (line.count ?? 0);
    }
    return [
      for (final p in products.values)
        if (wanted[p['id']]! > (p['painted'] as int))
          tr(
            '${p['name']} (${p['code']}): स्टकमा तयार ${number(p['painted'] as int)} वटा मात्र छ',
            '${p['name']} (${p['code']}): only ${number(p['painted'] as int)} ready in stock',
          ),
    ];
  }

  Future<void> _save(Json business) async {
    final isDirect = _project == null;
    final lineError = isDirect ? _lineError : null;
    if (lineError != null) return showMessage(context, lineError);
    final settled = _optional(_settled);
    final discount = _discountValue;
    final pan = englishDigits(_pan.text.trim());
    if (discount == null || discount < 0) {
      return showMessage(context, tr('छुट मिलेन', 'The discount is not valid'));
    }
    if (discount >= _subtotal) {
      return showMessage(context, ApiException('discount_too_much'));
    }
    if (pan.isNotEmpty && !isPan(pan)) {
      return showMessage(context, tr('PAN नम्बर ९ अंकको हुन्छ', 'A PAN has 9 digits'));
    }
    final total = _totals(business).total;
    if (settled == null || settled < 0) {
      return showMessage(context, tr('तिरेको रकम मिलेन', 'The amount paid is not valid'));
    }
    if (settled > total) {
      return showMessage(context, ApiException('settled_too_much'));
    }
    final short = isDirect && !_toMake ? _short : const <String>[];
    final question = [
      _partyName,
      tr('कुल रकम ${rupees(total)}', 'Total ${rupees(total)}'),
      if (settled > 0)
        _toMake
            ? tr('पेस्की पाएको ${rupees(settled)}', 'Advance received ${rupees(settled)}')
            : tr('अहिले तिरेको ${rupees(settled)}', 'Paid now ${rupees(settled)}'),
      if (_toMake)
        tr(
          'नयाँ प्रोजेक्ट “${_projectName.text.trim()}” सुरु हुन्छ।',
          'Starts a new project, “${_projectName.text.trim()}”.',
        ),
      if (short.isNotEmpty) ...[
        '',
        ...short,
        tr('भएजति मात्र स्टकबाट घट्छ।', 'Only what is there will be taken from stock.'),
        '',
      ],
      settled > 0
          ? tr(
              'बाँकी ${rupees(((total - settled) * 100).round() / 100)} ग्राहकको हिसाबमा चढ्छ। बिल बनाउने?',
              "The remaining ${rupees(((total - settled) * 100).round() / 100)} is added to the customer's balance. Make the bill?",
            )
          : tr(
              'ग्राहकको हिसाबमा पनि यही रकम चढ्छ। बिल बनाउने?',
              "The same amount is added to the customer's balance. Make the bill?",
            ),
    ].join('\n');
    if (!await confirm(context, question, yes: tr('हो, बनाउने', 'Yes, make it')) || !mounted) {
      return;
    }

    setState(() => busy = true);
    try {
      await widget.api.post(isDirect ? '/bills' : '/projects/${_project['id']}/bills', {
        'id': _id,
        'date': apiDate(today),
        'bsDate': nepaliDate(today),
        'discount': discount,
        'customerAddress': _address.text.trim(),
        'customerPan': pan,
        if (isDirect) ...{
          'partyId': _partyId,
          'settled': settled,
          if (_toMake) 'project': {'id': _projectId, 'name': _projectName.text.trim()},
          'items': [
            for (final line in _lines)
              {
                if (line.product == null) 'name': line.label else 'productId': line.product!['id'],
                'quantity': line.count,
                'price': line.priceValue,
              },
          ],
        },
      });
      if (!mounted) return;
      showMessage(context, tr('बिल बन्यो', 'Bill made'));
      Navigator.pop(context, _id);
    } catch (error) {
      if (!mounted) return;
      if (error is ApiException && error.code == 'already_saved') {
        _id = newId();
        _projectId = newId();
      }
      setState(() => busy = false);
      showMessage(context, error);
    }
  }

  @override
  Widget build(BuildContext context) => UnsavedGuard(
    isChanged: () =>
        _lines.isNotEmpty ||
        _projectName.text.isNotEmpty ||
        _partyId != _project?['partyId'] ||
        _discount.text.isNotEmpty ||
        _settled.text.isNotEmpty ||
        _address.text != _customer['address'] ||
        _pan.text != _customer['pan'],
    busy: busy,
    child: Loader(
      future: _business,
      onRetry: () => setState(load),
      builder: (data) => _content(data as Json),
      frame: (body) => BackdropScaffold(
        appBar: AppBar(title: Text(tr('बिल बनाउने', 'Make bill'))),
        body: body,
      ),
    ),
  );

  Widget _content(Json business) {
    final text = Theme.of(context).textTheme;
    final ready = business['pan'] != '';
    final totals = _totals(business);
    void openBusiness() => open(BusinessScreen(api: widget.api, business: business));
    if (!ready) {
      return BackdropScaffold(
        appBar: AppBar(title: Text(tr('बिल बनाउने', 'Make bill'))),
        body: Center(
          child: Padding(
            padding: EdgeInsets.all(24),
            child: Text(
              tr(
                'पहिलो बिल बनाउनु अघि पसलको नाम, ठेगाना र PAN नम्बर राख्नुहोस्।',
                'Before the first bill, enter the company name, address and PAN.',
              ),
              textAlign: TextAlign.center,
            ),
          ),
        ),
        bottomNavigationBar: SaveBar(
          label: tr('पसलको विवरण राख्ने', 'Enter company details'),
          busy: false,
          onPressed: openBusiness,
        ),
      );
    }
    return BackdropScaffold(
      appBar: AppBar(title: Text(tr('बिल बनाउने', 'Make bill'))),
      // Not a ListView: every line must stay in place while he scrolls between fields.
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (_project == null)
              OutlinedButton.icon(
                onPressed: busy ? null : _pickParty,
                icon: const Icon(Icons.person_search),
                label: Text(_partyName ?? tr('ग्राहक छान्नुहोस्', 'Choose a customer')),
              )
            else
              Text(_partyName!, style: text.headlineSmall),
            Text(tr('मिति: ${dayLabel(today)}', 'Date: ${dayLabel(today)}')),
            const SizedBox(height: 16),
            if (_project == null) ...[
              ..._purpose(),
              ..._lineEditor(),
            ] else
              for (final item in _project['items'] as List)
                AmountLine(
                  [
                    item['name'],
                    if (item['code'] != null) item['code'],
                    if ((item['size'] ?? '') != '')
                      tr('साइज ${item['size']}', 'Size ${item['size']}'),
                    tr(
                      '${number(item['quantity'] as num)} वटा',
                      '${number(item['quantity'] as num)} pcs',
                    ),
                  ].join(', '),
                  item['amount'] as num,
                ),
            const Divider(),
            AmountLine(tr('जम्मा', 'Subtotal'), _subtotal),
            // Always there: a line that appears while he types would move the field and close the keyboard.
            AmountLine(tr('छुट', 'Discount'), 0 - (_discountValue ?? 0)),
            if (business['vatRegistered'] == true)
              AmountLine(
                tr(
                  'भ्याट ${number(business['vatRate'] as num)}%',
                  'VAT ${number(business['vatRate'] as num)}%',
                ),
                totals.vat,
              ),
            AmountLine(tr('कुल रकम', 'Total'), totals.total, bold: true),
            const SizedBox(height: 20),
            TextField(
              controller: _discount,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              onChanged: (_) => setState(() {}),
              decoration: InputDecoration(
                labelText: tr('छुट (नभए खाली छोड्नुहोस्)', 'Discount (leave empty if none)'),
                prefixText: rupeeSign,
                helperMaxLines: 3,
                helperText: (_project?['discount'] as num? ?? 0) > 0
                    ? tr(
                        '${rupees(_project!['discount'] as num)} छुट पहिल्यै दिइसकेको छ। त्यो यहाँ फेरि नलेख्नुहोस्।',
                        '${rupees(_project['discount'] as num)} discount is already given. Do not enter it here again.',
                      )
                    : null,
              ),
            ),
            const SizedBox(height: 20),
            if (_project == null) ...[
              TextField(
                controller: _settled,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                decoration: InputDecoration(
                  labelText: _toMake
                      ? tr(
                          'पेस्की पाएको (नपाए खाली छोड्नुहोस्)',
                          'Advance received (leave empty if none)',
                        )
                      : tr(
                          'अहिले तिरेको (नतिरे खाली छोड्नुहोस्)',
                          'Paid now (leave empty if nothing)',
                        ),
                  prefixText: rupeeSign,
                ),
              ),
              const SizedBox(height: 20),
            ],
            TextField(
              controller: _address,
              maxLength: 200,
              decoration: InputDecoration(
                labelText: tr('ग्राहकको ठेगाना (नलेखे पनि हुन्छ)', "Customer's address (optional)"),
                counterText: '',
              ),
            ),
            const SizedBox(height: 20),
            TextField(
              controller: _pan,
              maxLength: 9,
              keyboardType: TextInputType.number,
              decoration: InputDecoration(
                labelText: tr(
                  'ग्राहकको PAN (नभए खाली छोड्नुहोस्)',
                  "Customer's PAN (leave empty if none)",
                ),
                counterText: '',
              ),
            ),
            const SizedBox(height: 20),
            TextButton(
              onPressed: busy ? null : openBusiness,
              child: Text(
                tr(
                  '${business['name']}: पसलको विवरण सच्याउने',
                  '${business['name']}: edit company details',
                ),
              ),
            ),
          ],
        ),
      ),
      bottomNavigationBar: SaveBar(
        label: tr('बिल बनाउने', 'Make bill'),
        busy: busy,
        onPressed: () => _save(business),
      ),
    );
  }

  /// Whether the items are sold now, or made later as a project.
  List<Widget> _purpose() => [
    SegmentedButton<bool>(
      segments: [
        ButtonSegment(value: false, label: Text(tr('अहिले बेचेको', 'Selling now'))),
        ButtonSegment(value: true, label: Text(tr('अब बनाउने', 'To be made'))),
      ],
      selected: {_toMake},
      onSelectionChanged: busy ? null : (value) => setState(() => _toMake = value.first),
    ),
    const SizedBox(height: 8),
    Text(
      _toMake
          ? tr(
              'यी सामान बनाउने नयाँ प्रोजेक्ट सुरु हुन्छ। स्टक घट्दैन।',
              'Starts a new project to make these items. Stock does not change.',
            )
          : tr('सामान स्टकबाट घट्छ।', 'Products are taken out of stock.'),
    ),
    const SizedBox(height: 16),
    if (_toMake) ...[
      TextField(
        controller: _projectName,
        maxLength: 100,
        decoration: InputDecoration(
          labelText: tr('प्रोजेक्टको नाम', 'Project name'),
          counterText: '',
        ),
      ),
      const SizedBox(height: 16),
    ],
  ];

  List<Widget> _lineEditor() => [
    for (final line in _lines) _lineCard(line),
    OutlinedButton.icon(
      onPressed: busy ? null : _addProduct,
      icon: const Icon(Icons.chair),
      label: Text(tr('मेरा सामानबाट थप्ने', 'Add from my products')),
    ),
    const SizedBox(height: 12),
    OutlinedButton.icon(
      onPressed: busy ? null : () => setState(() => _lines.add(_Line())),
      icon: const Icon(Icons.add),
      label: Text(tr('आफै लेखेर थप्ने', 'Type an item myself')),
    ),
    const SizedBox(height: 16),
  ];

  Widget _lineCard(_Line line) {
    final text = Theme.of(context).textTheme;
    final product = line.product;
    final price = TextField(
      controller: line.price,
      keyboardType: const TextInputType.numberWithOptions(decimal: true),
      onChanged: (_) => setState(() {}),
      decoration: InputDecoration(
        labelText: tr('एउटाको दाम', 'Price of one'),
        prefixText: rupeeSign,
      ),
    );
    return Card.outlined(
      key: ObjectKey(line),
      margin: const EdgeInsets.only(bottom: 16),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 16,
          children: [
            if (product == null)
              TextField(
                controller: line.name,
                maxLength: 100,
                decoration: InputDecoration(
                  labelText: tr('सामान वा काम (मर्मत, भाडा)', 'Item or work (repair, transport)'),
                  counterText: '',
                ),
              )
            else
              Row(
                spacing: 12,
                children: [
                  ProductPhoto(api: widget.api, product: product),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(line.label, style: text.titleLarge),
                        Text(
                          [
                            tr('कोड ${product['code']}', 'Code ${product['code']}'),
                            if ((product['size'] ?? '') != '')
                              tr('साइज ${product['size']}', 'Size ${product['size']}'),
                            tr(
                              'स्टकमा तयार ${number(product['painted'] as int)} वटा',
                              '${number(product['painted'] as int)} ready in stock',
                            ),
                          ].join(', '),
                          style: text.bodyLarge,
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            Row(
              spacing: 12,
              children: [
                Expanded(
                  flex: 2,
                  child: TextField(
                    controller: line.quantity,
                    keyboardType: TextInputType.number,
                    onChanged: (_) => setState(() {}),
                    decoration: InputDecoration(labelText: tr('कति वटा', 'Quantity')),
                  ),
                ),
                Expanded(flex: 3, child: price),
              ],
            ),
            Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text(rupees(line.amount), style: text.titleLarge),
                DeleteButton(
                  tooltip: tr('यो सामान हटाउने', 'Remove this item'),
                  onPressed: busy ? null : () => _remove(line),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

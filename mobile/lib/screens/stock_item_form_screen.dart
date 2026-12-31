import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';

import '../api/api_client.dart';
import '../utils/format.dart';
import '../utils/language.dart';
import '../widgets/backdrop_scaffold.dart';
import '../widgets/cached_photo.dart';
import '../widgets/dialogs.dart';
import '../widgets/loader.dart';
import '../widgets/photo_picker.dart';
import '../widgets/product_option.dart';
import '../widgets/product_tile.dart';
import '../widgets/save_bar.dart';
import '../widgets/unsaved_guard.dart';

/// Adds or changes a piece of furniture or a material. Closes with the saved item, or with one that
/// already exists when he chooses it instead.
class StockItemFormScreen extends StatefulWidget {
  const StockItemFormScreen({
    super.key,
    required this.api,
    required this.isMaterial,
    this.item,
    this.name = '',
  });
  final Api api;
  final bool isMaterial;
  final Json? item;

  /// Fills in the name of a new one.
  final String name;

  @override
  State<StockItemFormScreen> createState() => _StockItemFormScreenState();
}

class _StockItemFormScreenState extends State<StockItemFormScreen> {
  late final _old = widget.item;
  late final _name = TextEditingController(text: _old?['name'] as String? ?? widget.name);
  late final _unit = TextEditingController(text: _old?['unit'] as String?);
  late final _price = TextEditingController(
    text: _old?['price'] == null || _old!['price'] == 0 ? '' : number(_old['price'] as num),
  );

  /// The letters of the chosen kind and colour, which start and end the code.
  String? _kind, _colour;
  final _codeSize = TextEditingController();
  final _design = TextEditingController();
  late final _size = TextEditingController(text: _old?['size'] as String?);

  /// Sent with a new product, so that a retry does not add it twice.
  final _requestId = newId();

  /// A product that has a code keeps it, unless he asks to change it.
  late bool _showCode = !widget.isMaterial && _old?['code'] == null;
  Future<dynamic>? _products, _options;

  /// Asked for here only while the product has none. Its own screen replaces one.
  late final _needsPhoto = !widget.isMaterial && _old?['photo'] == null;
  Uint8List? _photo;
  late final String _before;
  bool _busy = false;

  String get _typed => [
    for (final field in [_name, _unit, _price, _size, _codeSize, _design]) field.text,
    _kind,
    _colour,
  ].join('\n');

  /// The number on furniture that already has a code. Null when empty or wrong.
  int? get _designNo {
    final design = int.tryParse(englishDigits(_design.text.trim()));
    return design == null || design < 1 ? null : design;
  }

  /// The code without its design number, such as SO3W. Null while something is missing or wrong.
  String? get _prefix {
    final size = englishDigits(_codeSize.text.trim());
    if (_kind == null || _colour == null || !RegExp(r'^[0-9]{0,3}$').hasMatch(size)) return null;
    return '$_kind$size$_colour';
  }

  @override
  void initState() {
    super.initState();
    _before = _typed;
    if (!widget.isMaterial && _old == null) {
      _products = widget.api.get('/products');
    }
    if (_showCode) _loadOptions();
  }

  void _loadOptions() {
    _options = widget.api.get('/product-options');
  }

  @override
  void dispose() {
    for (final field in [_name, _unit, _price, _size, _codeSize, _design]) {
      field.dispose();
    }
    super.dispose();
  }

  Future<void> _save() async {
    if (_name.text.trim().isEmpty) {
      return showMessage(context, tr('नाम लेख्नुहोस्', 'Enter the name'));
    }
    if (widget.isMaterial && _unit.text.trim().isEmpty) {
      return showMessage(context, tr('केमा गन्ने छान्नुहोस्', 'Choose how it is counted'));
    }
    final price = _price.text.trim().isEmpty ? 0.0 : parseNumber(_price.text);
    if (price == null || price < 0) {
      return showMessage(context, tr('दाम मिलेन', 'The price is not valid'));
    }
    final prefix = _showCode ? _prefix : null;
    // Only an older product may be saved without a code, when he has not started choosing one.
    final started =
        _kind != null ||
        _colour != null ||
        _codeSize.text.trim().isNotEmpty ||
        _design.text.trim().isNotEmpty;
    if (_showCode && prefix == null && (_old == null || started)) {
      return showMessage(
        context,
        tr(
          'कोडका लागि के हो र कुन रङ हो छान्नुहोस्',
          'For the code, choose what it is and its colour',
        ),
      );
    }
    if (_showCode && _design.text.trim().isNotEmpty && _designNo == null) {
      return showMessage(context, tr('डिजाइन नं. मिलेन', 'The design no. is not valid'));
    }
    if (_needsPhoto && _photo == null) {
      final question = tr(
        'फोटो छैन। फोटो भए एउटै खालका सामान छुट्याउन सजिलो हुन्छ।\nफोटो बिना सेभ गर्ने?',
        'There is no photo. A photo helps to tell similar products apart.\nSave without a photo?',
      );
      if (!await confirm(context, question, yes: tr('हो, सेभ गर्ने', 'Yes, save')) || !mounted) {
        return;
      }
    }
    setState(() => _busy = true);
    final path = widget.isMaterial ? '/materials' : '/products';
    final body = {
      'name': _name.text.trim(),
      if (widget.isMaterial)
        'unit': _unit.text.trim()
      else ...{
        'size': _size.text.trim(),
        'price': price,
        'codePrefix': ?prefix,
        if (prefix != null) 'designNo': ?_designNo,
        if (_old == null) 'requestId': _requestId,
      },
    };
    Json item;
    try {
      item =
          await (_old == null
                  ? widget.api.post(path, body)
                  : widget.api.patch('$path/${_old['id']}', body))
              as Json;
    } catch (error) {
      if (!mounted) return;
      setState(() => _busy = false);
      return showMessage(context, error);
    }
    // The product is saved by now, so a failed photo must not look like a failed product.
    if (_photo != null) {
      try {
        await widget.api.putPhoto('$path/${item['id']}/photo', _photo!);
        item = await widget.api.get('$path/${item['id']}') as Json;
      } catch (_) {
        if (mounted) {
          showMessage(
            context,
            tr(
              'सामान सेभ भयो, तर फोटो गएन। स्टकमा गएर फोटो थप्नुहोस्।',
              'Saved, but the photo was not sent. Add it under Stock.',
            ),
          );
        }
      }
    }
    if (mounted) Navigator.pop(context, item);
  }

  @override
  Widget build(BuildContext context) => UnsavedGuard(
    isChanged: () => _typed != _before || _photo != null,
    busy: _busy,
    child: BackdropScaffold(
      appBar: AppBar(
        title: Text(
          _old != null
              ? tr('सच्याउने', 'Edit')
              : widget.isMaterial
              ? tr('नयाँ सामान', 'New item')
              : tr('नयाँ फर्निचर', 'New furniture'),
        ),
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          if (!widget.isMaterial) ..._code(),
          TextField(
            controller: _name,
            maxLength: 100,
            decoration: InputDecoration(
              labelText: tr('नाम', 'Name'),
              helperText: widget.isMaterial
                  ? tr('जस्तै: प्लाइ १८ एमएम', 'For example: Ply 18 mm')
                  : tr('जस्तै: डाइनिङ कुर्सी', 'For example: Dining chair'),
              counterText: '',
            ),
          ),
          if (!widget.isMaterial) ...[
            const SizedBox(height: 20),
            TextField(
              controller: _size,
              maxLength: 50,
              decoration: InputDecoration(
                labelText: tr('साइज (नलेखे पनि हुन्छ)', 'Size (optional)'),
                helperText: tr('जस्तै: 7x4', 'For example: 7x4'),
                counterText: '',
              ),
            ),
            const SizedBox(height: 20),
            TextField(
              controller: _price,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              decoration: InputDecoration(
                labelText: tr('एउटाको दाम (नलेखे पनि हुन्छ)', 'Price of one (optional)'),
                prefixText: rupeeSign,
              ),
            ),
          ],
          if (_needsPhoto) ...[
            const SizedBox(height: 20),
            if (_photo != null)
              Image.memory(
                _photo!,
                height: 200,
                semanticLabel: tr('सामानको फोटो', 'Photo of the product'),
              ),
            OutlinedButton.icon(
              onPressed: _busy
                  ? null
                  : () async {
                      final photo = await pickPhoto(context, size: smallPhotoSize);
                      if (photo != null && mounted) {
                        setState(() => _photo = photo);
                      }
                    },
              icon: const Icon(Icons.photo_camera),
              label: Text(
                _photo == null
                    ? tr('सामानको फोटो थप्ने', 'Add a photo of the product')
                    : tr('फोटो फेर्ने', 'Change photo'),
              ),
            ),
          ],
          if (widget.isMaterial) ...[
            const SizedBox(height: 20),
            TextField(
              controller: _unit,
              maxLength: 20,
              onChanged: (_) => setState(() {}),
              decoration: InputDecoration(
                labelText: tr('केमा गन्ने?', 'Counted in what?'),
                counterText: '',
              ),
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final unit in [
                  tr('वटा', 'pcs'),
                  tr('फिट', 'ft'),
                  tr('केजी', 'kg'),
                  tr('लिटर', 'litre'),
                  tr('पाता', 'sheet'),
                ])
                  ChoiceChip(
                    label: Text(unit),
                    selected: _unit.text == unit,
                    onSelected: (_) => setState(() => _unit.text = unit),
                  ),
              ],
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

  List<Widget> _code() {
    final text = Theme.of(context).textTheme;
    if (!_showCode) {
      return [
        Row(
          children: [
            Expanded(
              child: Text(
                tr('कोड ${_old!['code']}', 'Code ${_old['code']}'),
                style: text.titleLarge,
              ),
            ),
            TextButton(
              onPressed: () => setState(() {
                _showCode = true;
                _loadOptions();
              }),
              child: Text(tr('कोड फेर्ने', 'Change code')),
            ),
          ],
        ),
        const SizedBox(height: 20),
      ];
    }
    final prefix = _prefix;
    return [
      _option('kind', (letters) => _kind = letters),
      const SizedBox(height: 8),
      TextField(
        controller: _codeSize,
        maxLength: 3,
        keyboardType: TextInputType.number,
        onChanged: (_) => setState(() {}),
        decoration: InputDecoration(
          labelText: tr('कोडमा साइज वा सिट', 'Size or seats in the code'),
          helperText: tr(
            'जस्तै: ३ सिटको सोफा भए ३। नभए खाली छोड्नुहोस्।',
            'For example: 3 for a 3-seat sofa. Leave empty if none.',
          ),
          counterText: '',
        ),
      ),
      const SizedBox(height: 20),
      _option('colour', (letters) => _colour = letters),
      const SizedBox(height: 8),
      TextField(
        controller: _design,
        maxLength: 5,
        keyboardType: TextInputType.number,
        onChanged: (_) => setState(() {}),
        decoration: InputDecoration(
          labelText: tr('डिजाइन नं.', 'Design no.'),
          helperText: tr(
            'पहिल्यै कोड भए त्यसको नम्बर, जस्तै SO3G53 को ५३। नयाँ भए खाली छोड्नुहोस्।',
            'If it already has a code, its last number, such as 53 in SO3G53. Leave empty if new.',
          ),
          counterText: '',
        ),
      ),
      const SizedBox(height: 20),
      Text(
        prefix == null
            ? tr('कोड: छानेपछि आफैं बन्छ', 'Code: made for you once you choose')
            : _designNo != null
            ? tr('कोड: $prefix$_designNo', 'Code: $prefix$_designNo')
            : tr(
                'कोड: $prefix र त्यसपछिको नम्बर आफैं बन्छ',
                'Code: $prefix, followed by the next number',
              ),
        style: text.titleMedium,
      ),
      if (prefix != null) _similar(prefix),
      const SizedBox(height: 20),
    ];
  }

  Widget _option(String type, void Function(String?) choose) => Loader(
    future: _options!,
    onRetry: () => setState(_loadOptions),
    builder: (all) => ProductOptionField(
      api: widget.api,
      type: type,
      all: all as List,
      onChanged: (letters) => setState(() => choose(letters)),
    ),
  );

  /// The products of the same kind, size and colour, so that he does not add one twice.
  Widget _similar(String prefix) => FutureBuilder(
    future: _products,
    builder: (context, snapshot) {
      final same = [
        for (final p in snapshot.data as List? ?? const [])
          if ('${p['code'] ?? ''}'.replaceFirst(RegExp(r'[0-9]+$'), '') == prefix) p as Json,
      ];
      if (same.isEmpty) return const SizedBox.shrink();
      return Card.outlined(
        margin: const EdgeInsets.only(top: 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 16, 20, 4),
              child: Text(
                tr(
                  'यस्तै सामान पहिल्यै छ। त्यही हो भने थिच्नुहोस्:',
                  'Similar products already exist. If it is one of these, tap it:',
                ),
                style: Theme.of(context).textTheme.titleMedium,
              ),
            ),
            for (final p in same)
              ProductTile(
                api: widget.api,
                product: p,
                onTap: _busy ? null : () => Navigator.pop(context, p),
              ),
          ],
        ),
      );
    },
  );
}

import 'package:material_ui/material_ui.dart';

import '../api/api_client.dart';
import '../utils/format.dart';
import '../widgets/dialogs.dart';
import '../widgets/loader.dart';
import '../widgets/product_tile.dart';
import '../widgets/save_bar.dart';
import 'stock_item_form_screen.dart';
import '../utils/language.dart';

/// Finds a piece of furniture by name or code, or adds a new one. Closes with it; it always has a code.
class ProductPickerScreen extends StatefulWidget {
  const ProductPickerScreen({super.key, required this.api});
  final Api api;

  @override
  State<ProductPickerScreen> createState() => _ProductPickerScreenState();
}

class _ProductPickerScreenState extends State<ProductPickerScreen> {
  late Future<dynamic> _products;
  final _search = TextEditingController();

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  void _load() {
    _products = widget.api.get('/products');
  }

  /// Opens the form for a new product, or for [old] when it has no code yet.
  Future<void> _edit([Json? old]) async {
    final product = await Navigator.push(
      context,
      MaterialPageRoute<Json>(
        builder: (_) => StockItemFormScreen(
          api: widget.api,
          isMaterial: false,
          item: old,
          name: _search.text.trim(),
        ),
      ),
    );
    if (product == null || !mounted) return;
    if (product['code'] != null) return Navigator.pop(context, product);
    showMessage(context, tr('बिलमा राख्न कोड चाहिन्छ', 'A bill needs the product to have a code'));
    setState(_load);
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(tr('कुन सामान?', 'Which product?'))),
    body: Column(
      children: [
        Padding(
          padding: const EdgeInsets.all(16),
          child: TextField(
            controller: _search,
            onChanged: (_) => setState(() {}),
            decoration: InputDecoration(
              labelText: tr('नाम वा कोड खोज्नुहोस्', 'Search by name or code'),
              prefixIcon: Icon(Icons.search),
            ),
          ),
        ),
        Expanded(
          child: Loader(
            future: _products,
            onRetry: () => setState(_load),
            builder: (data) => _list(data as List),
          ),
        ),
      ],
    ),
    bottomNavigationBar: SaveBar(
      label: tr('नयाँ सामान', 'New item'),
      busy: false,
      onPressed: () => _edit(),
    ),
  );

  Widget _list(List<dynamic> products) {
    final typed = _search.text.trim().toLowerCase();
    final found = [
      for (final p in products)
        if ('${p['name']}'.toLowerCase().contains(typed) ||
            '${p['code'] ?? ''}'.toLowerCase().contains(englishDigits(typed)))
          p as Json,
    ];
    final isNew = typed.isNotEmpty && !found.any((p) => '${p['name']}'.toLowerCase() == typed);
    if (found.isEmpty && !isNew) {
      return Center(child: Text(tr('भेटिएन। तलबाट नयाँ थप्नुहोस्।', 'Not found. Add it below.')));
    }
    return ListView(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      children: [
        // Here too, because the keyboard covers the button below while he searches.
        if (isNew)
          Card(
            child: ListTile(
              minTileHeight: 64,
              leading: const Icon(Icons.add),
              title: Text(
                tr('“${_search.text.trim()}” नयाँ थप्ने', 'Add “${_search.text.trim()}” as new'),
                style: Theme.of(context).textTheme.titleLarge,
              ),
              onTap: () => _edit(),
            ),
          ),
        for (final p in found)
          ProductTile(
            api: widget.api,
            product: p,
            onTap: () => p['code'] == null ? _edit(p) : Navigator.pop(context, p),
          ),
      ],
    );
  }
}

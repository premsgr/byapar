import 'package:material_ui/material_ui.dart';

import '../api/api_client.dart';
import '../utils/format.dart';
import '../widgets/backdrop_scaffold.dart';
import '../widgets/loader.dart';
import '../widgets/product_photo.dart';
import '../widgets/product_tile.dart';
import '../widgets/save_bar.dart';
import '../widgets/screen_actions.dart';
import 'material_screen.dart';
import 'product_move_screen.dart';
import 'product_screen.dart';
import 'stock_item_form_screen.dart';
import '../utils/language.dart';

/// What is in the workshop: furniture by stage, or materials.
class StockScreen extends StatefulWidget {
  const StockScreen({super.key, required this.api});
  final Api api;

  @override
  State<StockScreen> createState() => _StockScreenState();
}

class _StockScreenState extends State<StockScreen> with ScreenActions {
  late Future<dynamic> _items;
  bool _isMaterial = false;

  @override
  void load() {
    _items = widget.api.get(_isMaterial ? '/materials' : '/products');
  }

  Widget _screen(Json item) => _isMaterial
      ? MaterialScreen(api: widget.api, materialId: item['id'] as int, name: item['name'] as String)
      : ProductScreen(api: widget.api, productId: item['id'] as int, name: item['name'] as String);

  Future<void> _add() async {
    final item = await Navigator.push(
      context,
      MaterialPageRoute<Json>(
        builder: (_) => StockItemFormScreen(api: widget.api, isMaterial: _isMaterial),
      ),
    );
    if (item != null && mounted) await open(_screen(item));
  }

  String _summary(Json item) {
    if (_isMaterial) {
      return '${number(item['quantity'] as num)} ${item['unit']}';
    }
    final counts = [
      for (final stage in stockStages)
        if (item[stage] != 0) '${stages[stage]} ${number(item[stage] as num)}',
    ];
    return [
      codeAndPrice(item),
      if (counts.isEmpty) tr('अहिले छैन', 'None now') else ...counts,
    ].join('\n');
  }

  @override
  Widget build(BuildContext context) => BackdropScaffold(
    appBar: AppBar(title: Text(tr('स्टक', 'Stock'))),
    body: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
          child: SegmentedButton(
            showSelectedIcon: false,
            segments: [
              ButtonSegment(value: false, label: Text(tr('फर्निचर', 'Furniture'))),
              ButtonSegment(
                value: true,
                label: Text(tr('काठ, रङ, सामान', 'Wood, paint, material')),
              ),
            ],
            selected: {_isMaterial},
            onSelectionChanged: (value) => setState(() {
              _isMaterial = value.first;
              load();
            }),
          ),
        ),
        Expanded(
          child: Loader(
            future: _items,
            onRetry: () => setState(load),
            builder: (data) => _list(data as List),
          ),
        ),
      ],
    ),
    bottomNavigationBar: SaveBar(
      label: _isMaterial ? tr('नयाँ सामान', 'New item') : tr('नयाँ फर्निचर', 'New furniture'),
      busy: false,
      onPressed: _add,
    ),
  );

  Widget _list(List<dynamic> items) {
    if (items.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Text(
            _isMaterial
                ? tr(
                    'अहिले केही छैन।\nतलबाट काठ, प्लाइ वा रङ थप्नुहोस्।',
                    'Nothing here yet.\nAdd wood, ply or paint below.',
                  )
                : tr(
                    'अहिले केही छैन।\nतलबाट कुर्सी, टेबल वा खाट थप्नुहोस्।',
                    'Nothing here yet.\nAdd a chair, table or bed below.',
                  ),
            textAlign: TextAlign.center,
          ),
        ),
      );
    }
    final text = Theme.of(context).textTheme;
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        for (final item in items)
          Card(
            child: ListTile(
              leading: _isMaterial ? null : ProductPhoto(api: widget.api, product: item as Json),
              title: Text(item['name'] as String, style: text.titleLarge),
              subtitle: Text(_summary(item as Json), style: text.titleMedium),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => open(_screen(item)),
            ),
          ),
      ],
    );
  }
}

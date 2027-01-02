import 'package:material_ui/material_ui.dart';

import '../api/api_client.dart';
import '../utils/format.dart';
import '../utils/language.dart';
import '../widgets/backdrop_scaffold.dart';
import '../widgets/cached_photo.dart';
import '../widgets/dialogs.dart';
import '../widgets/product_tile.dart';
import '../widgets/save_bar.dart';
import 'product_move_screen.dart';
import 'product_screen.dart';

/// The code and price, how many are at each stage, were delivered before, and are in projects.
String productSummary(Json product) {
  String count(String stage) => '${stages[stage]} ${number(product[stage] as num)}';
  final inStock = [
    for (final stage in stockStages)
      if (product[stage] != 0) count(stage),
  ];
  final inProjects = (product['projects'] as List).fold<num>(0, (sum, use) => sum + use['quantity']);
  return [
    codeAndPrice(product),
    if (inStock.isEmpty) tr('अहिले छैन', 'None now') else ...inStock,
    if (product['delivered'] != 0) count('delivered'),
    if (inProjects != 0)
      tr('प्रोजेक्टमा ${number(inProjects)} वटा', '${number(inProjects)} pcs in projects'),
  ].join('\n');
}

/// Large photos of furniture with the details on them. He swipes to the next one.
class ProductGalleryScreen extends StatefulWidget {
  const ProductGalleryScreen({
    super.key,
    required this.api,
    required this.products,
    required this.index,
  });
  final Api api;
  final List<Json> products;

  /// Which one to show first.
  final int index;

  @override
  State<ProductGalleryScreen> createState() => _ProductGalleryScreenState();
}

class _ProductGalleryScreenState extends State<ProductGalleryScreen> {
  late final _products = [...widget.products];
  late final _pages = PageController(initialPage: widget.index);
  late int _index = widget.index;
  bool _busy = false;

  @override
  void dispose() {
    _pages.dispose();
    super.dispose();
  }

  Future<void> _openProduct() async {
    final index = _index;
    final id = _products[index]['id'] as int;
    await Navigator.push(
      context,
      MaterialPageRoute<void>(
        builder: (_) =>
            ProductScreen(api: widget.api, productId: id, name: _products[index]['name'] as String),
      ),
    );
    if (!mounted) return;
    // Only this one can have changed. Loading them all would lose his place.
    setState(() => _busy = true);
    try {
      _products[index] = await widget.api.get('/products/$id') as Json;
    } catch (error) {
      if (mounted) showMessage(context, error);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => BackdropScaffold(
    appBar: AppBar(title: Text('${number(_index + 1)} / ${number(_products.length)}')),
    body: PageView.builder(
      controller: _pages,
      itemCount: _products.length,
      onPageChanged: (index) => setState(() => _index = index),
      itemBuilder: (_, index) => _page(_products[index]),
    ),
    bottomNavigationBar: SaveBar(
      label: tr('स्टक र पहिलेको लेखाइ', 'Stock and history'),
      busy: _busy,
      onPressed: _openProduct,
    ),
  );

  Widget _page(Json product) {
    final theme = Theme.of(context);
    final colours = theme.colorScheme;
    final onPanel = colours.onInverseSurface;
    return LayoutBuilder(
      builder: (context, space) => Stack(
        fit: StackFit.expand,
        children: [
          CachedPhoto(
            api: widget.api,
            path: '/products/${product['id']}/photo',
            name: product['photo'] as String?,
            label: tr('${product['name']} को फोटो', 'Photo of ${product['name']}'),
            size: null,
            radius: 0,
            fit: BoxFit.contain,
            fallback: Center(
              child: Text(tr('फोटो छैन', 'No photo'), style: theme.textTheme.titleLarge),
            ),
          ),
          Align(
            alignment: Alignment.bottomCenter,
            child: Container(
              width: double.infinity,
              constraints: BoxConstraints(maxHeight: space.maxHeight / 2),
              color: colours.inverseSurface.withValues(alpha: 0.75),
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      product['name'] as String,
                      style: theme.textTheme.headlineSmall?.copyWith(color: onPanel),
                    ),
                    Text(
                      productSummary(product),
                      style: theme.textTheme.titleMedium?.copyWith(color: onPanel),
                    ),
                    for (final use in product['projects'] as List)
                      Padding(
                        padding: const EdgeInsets.only(top: 12),
                        child: Text(
                          projectUse(use as Json),
                          style: theme.textTheme.bodyLarge?.copyWith(color: onPanel),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

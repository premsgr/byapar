import 'package:material_ui/material_ui.dart';

import '../api/api_client.dart';
import '../utils/format.dart';
import '../widgets/backdrop_scaffold.dart';
import '../widgets/dialogs.dart';
import '../widgets/history_tile.dart';
import '../widgets/loader.dart';
import '../widgets/photo_picker.dart';
import '../widgets/cached_photo.dart';
import '../widgets/product_photo.dart';
import '../widgets/product_tile.dart';
import '../widgets/save_bar.dart';
import '../widgets/screen_actions.dart';
import 'photo_screen.dart';
import 'product_move_screen.dart';
import 'stock_item_form_screen.dart';
import '../utils/language.dart';

/// One kind of furniture: how many are at each stage, and every move.
class ProductScreen extends StatefulWidget {
  const ProductScreen({super.key, required this.api, required this.productId, required this.name});
  final Api api;
  final int productId;
  final String name;

  @override
  State<ProductScreen> createState() => _ProductScreenState();
}

class _ProductScreenState extends State<ProductScreen> with ScreenActions {
  late Future<dynamic> _product;

  @override
  void load() {
    _product = widget.api.get('/products/${widget.productId}');
  }

  /// He types what is really there; the difference is recorded.
  Future<void> _count(Json product, String stage) async {
    final had = product[stage] as int;
    final counted = await askNumber(
      context,
      tr('${stages[stage]}: गन्दा कति वटा छ?', '${stages[stage]}: how many did you count?'),
      initial: had.toDouble(),
      max: 99999,
    );
    if (counted == null || !mounted) return;
    final change = counted.round() - had;
    if (counted != counted.roundToDouble()) {
      return showMessage(context, tr('पूरा गन्ती लेख्नुहोस्', 'Enter a whole number'));
    }
    if (change == 0) {
      return showMessage(context, tr('गन्ती मिलेकै छ', 'The count already matches'));
    }
    await run(
      tr(
        '${product['name']}\n${stages[stage]}\n${number(had)} बाट ${number(counted)} बनाउने?',
        '${product['name']}\n${stages[stage]}\nChange ${number(had)} to ${number(counted)}?',
      ),
      tr('हो, ठीक छ', 'Yes, correct'),
      () => widget.api.post('/products/${widget.productId}/moves', {
        'id': newId(),
        'from': change < 0 ? stage : null,
        'to': change > 0 ? stage : null,
        'quantity': change.abs(),
        'date': apiDate(today),
        'note': tr('गन्ती मिलाएको', 'Count corrected'),
      }),
    );
  }

  Future<void> _setPhoto() async {
    final photo = await pickPhoto(context, size: smallPhotoSize);
    if (photo == null || !mounted) return;
    setState(() => busy = true);
    try {
      await widget.api.putPhoto('/products/${widget.productId}/photo', photo);
      if (mounted) showMessage(context, tr('सेभ भयो', 'Saved'));
    } catch (error) {
      if (mounted) showMessage(context, error);
    } finally {
      if (mounted) {
        setState(() {
          busy = false;
          load();
        });
      }
    }
  }

  static String _label(Json move) {
    final count = tr(
      '${number(move['quantity'] as num)} वटा',
      '${number(move['quantity'] as num)} pcs',
    );
    final from = stages[move['from']], to = stages[move['to']];
    if (from == null) return tr('$count थपेको: $to', '$count added: $to');
    if (to == null) return tr('$count घटाएको: $from', '$count removed: $from');
    return '$count: $from → $to';
  }

  @override
  Widget build(BuildContext context) => Loader(
    future: _product,
    onRetry: () => setState(load),
    builder: (data) => _content(data as Json),
    frame: (body) => BackdropScaffold(
      appBar: AppBar(title: Text(widget.name)),
      body: body,
    ),
  );

  Widget _content(Json product) {
    final moves = product['moves'] as List;
    final projects = product['projects'] as List;
    return BackdropScaffold(
      appBar: AppBar(
        title: Text(product['name'] as String),
        actions: [
          TextButton(
            onPressed: () =>
                open(StockItemFormScreen(api: widget.api, isMaterial: false, item: product)),
            child: Text(tr('सच्याउने', 'Edit')),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Row(
            spacing: 16,
            children: [
              InkWell(
                onTap: product['photo'] == null
                    ? null
                    : () => open(
                        PhotoScreen(
                          api: widget.api,
                          path: '/products/${widget.productId}/photo',
                          title: product['name'] as String,
                        ),
                      ),
                child: ProductPhoto(api: widget.api, product: product, size: 120),
              ),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(codeAndPrice(product), style: Theme.of(context).textTheme.titleLarge),
                    TextButton.icon(
                      onPressed: busy ? null : _setPhoto,
                      icon: const Icon(Icons.photo_camera),
                      label: Text(
                        product['photo'] == null
                            ? tr('फोटो थप्ने', 'Add photo')
                            : tr('फोटो फेर्ने', 'Change photo'),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          for (final stage in stockStages) _stage(product, stage),
          if (projects.isNotEmpty) ...[
            const SizedBox(height: 16),
            Text(tr('प्रोजेक्टमा', 'In projects'), style: Theme.of(context).textTheme.titleLarge),
          ],
          for (final use in projects)
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Text(projectUse(use as Json), style: Theme.of(context).textTheme.bodyLarge),
              ),
            ),
          if (moves.isNotEmpty) ...[
            const SizedBox(height: 16),
            Text(tr('पहिलेको लेखाइ', 'History'), style: Theme.of(context).textTheme.titleLarge),
          ],
          for (final m in moves)
            HistoryTile(
              label: _label(m as Json),
              row: m,
              onCancel: busy
                  ? null
                  : () => run(
                      tr('${_label(m)}\nरद्द गर्ने?', '${_label(m)}\nCancel this?'),
                      tr('हो, रद्द', 'Yes, cancel it'),
                      () => widget.api.post('/product-moves/${m['id']}/void'),
                    ),
            ),
        ],
      ),
      bottomNavigationBar: SaveBar(
        label: tr('बनेको थप्ने', 'Add finished pieces'),
        busy: busy,
        onPressed: () => open(ProductMoveScreen(api: widget.api, product: product)),
      ),
    );
  }

  Widget _stage(Json product, String stage) {
    final text = Theme.of(context).textTheme;
    final count = product[stage] as int;
    return Card.outlined(
      margin: const EdgeInsets.only(bottom: 12),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              spacing: 12,
              children: [
                Expanded(child: Text(stages[stage]!, style: text.titleLarge)),
                Text(tr('${number(count)} वटा', '${number(count)} pcs'), style: text.headlineSmall),
              ],
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                if (count > 0)
                  FilledButton.tonal(
                    onPressed: busy
                        ? null
                        : () => open(
                            ProductMoveScreen(api: widget.api, product: product, from: stage),
                          ),
                    child: Text(
                      stage == 'painted'
                          ? tr('पठाएको', 'Delivered')
                          : tr('अर्को चरणमा', 'Next stage'),
                    ),
                  ),
                TextButton(
                  onPressed: busy ? null : () => _count(product, stage),
                  child: Text(tr('गन्ती मिलाउने', 'Correct the count')),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

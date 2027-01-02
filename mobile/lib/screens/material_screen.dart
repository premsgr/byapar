import 'package:material_ui/material_ui.dart';

import '../api/api_client.dart';
import '../utils/format.dart';
import '../widgets/backdrop_scaffold.dart';
import '../widgets/dialogs.dart';
import '../widgets/history_tile.dart';
import '../widgets/loader.dart';
import '../widgets/save_bar.dart';
import '../widgets/screen_actions.dart';
import 'material_move_screen.dart';
import 'stock_item_form_screen.dart';
import '../utils/language.dart';

Map<String, String> get _kinds => {
  'in': tr('आयो', 'received'),
  'used': tr('प्रयोग भयो', 'used'),
  'found': tr('थपेको', 'added'),
  'lost': tr('घटाएको', 'removed'),
};

/// One material: how much is left, and everything that came in or was used.
class MaterialScreen extends StatefulWidget {
  const MaterialScreen({
    super.key,
    required this.api,
    required this.materialId,
    required this.name,
  });
  final Api api;
  final int materialId;
  final String name;

  @override
  State<MaterialScreen> createState() => _MaterialScreenState();
}

class _MaterialScreenState extends State<MaterialScreen> with ScreenActions {
  late Future<dynamic> _material;

  @override
  void load() {
    _material = widget.api.get('/materials/${widget.materialId}');
  }

  /// He types what is really there; the difference is recorded.
  Future<void> _count(Json material) async {
    final had = material['quantity'] as num;
    final counted = await askNumber(
      context,
      tr(
        'गन्दा वा नाप्दा कति ${material['unit']} छ?',
        'How many ${material['unit']} did you count or measure?',
      ),
      initial: had.toDouble(),
      max: 9999999,
    );
    if (counted == null || !mounted) return;
    // Two decimals, like the server: a float subtraction can leave 0.30000000000000004.
    final change = ((counted - had) * 100).round() / 100;
    if (change == 0) {
      return showMessage(context, tr('गन्ती मिलेकै छ', 'The count already matches'));
    }
    await run(
      tr(
        '${material['name']}\n${number(had)} बाट ${number(counted)} ${material['unit']} बनाउने?',
        '${material['name']}\nChange ${number(had)} to ${number(counted)} ${material['unit']}?',
      ),
      tr('हो, ठीक छ', 'Yes, correct'),
      () => widget.api.post('/materials/${widget.materialId}/moves', {
        'id': newId(),
        'kind': change > 0 ? 'found' : 'lost',
        'quantity': change.abs(),
        'date': apiDate(today),
        'note': tr('गन्ती मिलाएको', 'Count corrected'),
      }),
    );
  }

  @override
  Widget build(BuildContext context) => Loader(
    future: _material,
    onRetry: () => setState(load),
    builder: (data) => _content(data as Json),
    frame: (body) => BackdropScaffold(
      appBar: AppBar(title: Text(widget.name)),
      body: body,
    ),
  );

  Widget _content(Json material) {
    final text = Theme.of(context).textTheme;
    final unit = material['unit'] as String;
    final quantity = material['quantity'] as num;
    final price = material['price'] as num?;
    final moves = material['moves'] as List;

    void openMove({required bool isUse}) =>
        open(MaterialMoveScreen(api: widget.api, material: material, isUse: isUse));
    String label(Json m) => tr(
      '${number(m['quantity'] as num)} $unit ${_kinds[m['kind']]}'
          '${m['price'] == 0 ? '' : '\n${rupees(m['price'] as num)} का दरले'}',
      '${number(m['quantity'] as num)} $unit ${_kinds[m['kind']]}${m['price'] == 0 ? '' : '\nat ${rupees(m['price'] as num)} each'}',
    );

    return BackdropScaffold(
      appBar: AppBar(
        title: Text(material['name'] as String),
        actions: [
          TextButton(
            onPressed: () =>
                open(StockItemFormScreen(api: widget.api, isMaterial: true, item: material)),
            child: Text(tr('सच्याउने', 'Edit')),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          Text(
            tr('${number(quantity)} $unit छ', '${number(quantity)} $unit in stock'),
            style: text.headlineMedium,
          ),
          if (price != null)
            Text(
              tr(
                'पछिल्लो दाम: एक $unitको ${rupees(price)}',
                'Last price: ${rupees(price)} per $unit',
              ),
            ),
          const SizedBox(height: 16),
          OutlinedButton(
            onPressed: busy ? null : () => openMove(isUse: false),
            child: Text(tr('सामान आयो', 'Material received')),
          ),
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton(
              onPressed: busy ? null : () => _count(material),
              child: Text(tr('गन्ती मिलाउने', 'Correct the count')),
            ),
          ),
          if (moves.isNotEmpty) ...[
            const SizedBox(height: 16),
            Text(tr('पहिलेको लेखाइ', 'History'), style: text.titleLarge),
          ],
          for (final m in moves)
            HistoryTile(
              label: label(m as Json),
              row: m,
              onCancel: busy
                  ? null
                  : () => run(
                      tr('${label(m)}\nरद्द गर्ने?', '${label(m)}\nCancel this?'),
                      tr('हो, रद्द', 'Yes, cancel it'),
                      () => widget.api.post('/material-moves/${m['id']}/void'),
                      danger: true,
                    ),
            ),
        ],
      ),
      bottomNavigationBar: quantity == 0
          ? null
          : SaveBar(
              label: tr('प्रयोग भयो', 'Material used'),
              busy: busy,
              onPressed: () => openMove(isUse: true),
            ),
    );
  }
}

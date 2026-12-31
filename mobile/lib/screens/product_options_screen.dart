import 'package:material_ui/material_ui.dart';

import '../api/api_client.dart';
import '../utils/language.dart';
import '../widgets/backdrop_scaffold.dart';
import '../widgets/loader.dart';
import '../widgets/product_option.dart';
import '../widgets/screen_actions.dart';

/// The kinds of furniture and the colours he can choose from, with their letters in the code.
class ProductOptionsScreen extends StatefulWidget {
  const ProductOptionsScreen({super.key, required this.api});
  final Api api;

  @override
  State<ProductOptionsScreen> createState() => _ProductOptionsScreenState();
}

class _ProductOptionsScreenState extends State<ProductOptionsScreen> with ScreenActions {
  late Future<dynamic> _options;

  @override
  void load() {
    _options = widget.api.get('/product-options');
  }

  Future<void> _edit(List<dynamic> all, String type, [Json? option]) async {
    final saved = await askProductOption(
      context,
      api: widget.api,
      type: type,
      all: all,
      option: option,
    );
    if (saved != null && mounted) setState(load);
  }

  @override
  Widget build(BuildContext context) => BackdropScaffold(
    appBar: AppBar(title: Text(tr('सामानका किसिम र रङ', 'Product kinds and colours'))),
    body: Loader(
      future: _options,
      onRetry: () => setState(load),
      builder: (data) => ListView(
        padding: const EdgeInsets.all(16),
        children: [
          ..._section(
            data as List,
            'kind',
            tr('किसिम', 'Kinds'),
            tr('नयाँ किसिम थप्ने', 'Add a new kind'),
          ),
          const SizedBox(height: 24),
          ..._section(data, 'colour', tr('रङ', 'Colours'), tr('नयाँ रङ थप्ने', 'Add a new colour')),
        ],
      ),
    ),
  );

  List<Widget> _section(List<dynamic> all, String type, String title, String add) {
    final text = Theme.of(context).textTheme;
    return [
      Text(title, style: text.titleLarge),
      const SizedBox(height: 8),
      for (final o in all)
        if (o['type'] == type)
          Card(
            child: ListTile(
              title: Text(o['name'] as String, style: text.titleMedium),
              subtitle: Text(tr('कोड ${o['letters']}', 'Code ${o['letters']}')),
              trailing: Icon(Icons.edit, semanticLabel: tr('सच्याउने', 'Edit')),
              onTap: () => _edit(all, type, o as Json),
            ),
          ),
      const SizedBox(height: 8),
      OutlinedButton.icon(
        onPressed: () => _edit(all, type),
        icon: const Icon(Icons.add),
        label: Text(add),
      ),
    ];
  }
}

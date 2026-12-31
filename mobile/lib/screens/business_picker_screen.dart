import 'package:material_ui/material_ui.dart';

import '../api/api_client.dart';
import '../utils/language.dart';
import '../widgets/backdrop_scaffold.dart';
import '../widgets/dialogs.dart';
import '../widgets/language_switch.dart';
import '../widgets/loader.dart';

/// Asks the owner which of their businesses to open. With only one, it opens by itself.
class BusinessPickerScreen extends StatefulWidget {
  const BusinessPickerScreen({super.key, required this.api});
  final Api api;

  @override
  State<BusinessPickerScreen> createState() => _BusinessPickerScreenState();
}

class _BusinessPickerScreenState extends State<BusinessPickerScreen> {
  late Future<List<dynamic>> _businesses;

  @override
  void initState() {
    super.initState();
    _load();
  }

  void _load() {
    _businesses = () async {
      final businesses = await widget.api.get('/me/businesses') as List;
      if (businesses.length == 1 && mounted) _choose(businesses.single as Json);
      return businesses;
    }();
  }

  void _choose(Json business) => widget.api.onBusiness?.call(business['id'] as int);

  @override
  Widget build(BuildContext context) {
    final colours = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    return BackdropScaffold(
      // Like the home screen's: the language switch is made for this colour.
      appBar: AppBar(
        backgroundColor: colours.primary,
        foregroundColor: colours.onPrimary,
        shape: const Border(),
        title: Text(
          tr('कुन व्यवसाय?', 'Which business?'),
          style: text.titleLarge?.copyWith(color: colours.onPrimary),
        ),
        actions: const [LanguageSwitch(), SizedBox(width: 8)],
      ),
      body: Loader(
        future: _businesses,
        onRetry: () => setState(_load),
        builder: (businesses) => ListView(
          padding: const EdgeInsets.all(16),
          children: [
            if (businesses.isEmpty)
              Text(
                tr(
                  'तपाईंको लगइनमा कुनै व्यवसाय छैन। एप राखिदिने मान्छेलाई भन्नुहोस्।',
                  'Your login has no business. Ask the person who set up the app.',
                ),
              ),
            for (final b in businesses)
              Card(
                child: ListTile(
                  minTileHeight: 72,
                  leading: const Icon(Icons.storefront_outlined),
                  title: Text(b['name'] as String, style: text.titleLarge),
                  onTap: () => _choose(b as Json),
                ),
              ),
          ],
        ),
      ),
      bottomNavigationBar: SafeArea(
        minimum: const EdgeInsets.all(16),
        child: OutlinedButton(
          onPressed: () => signOut(context, widget.api),
          child: Text(tr('बाहिर निस्कने', 'Sign out')),
        ),
      ),
    );
  }
}

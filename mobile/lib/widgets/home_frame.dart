import 'package:material_ui/material_ui.dart';

import '../api/api_client.dart';
import '../screens/business_screen.dart';
import '../screens/product_options_screen.dart';
import '../screens/settings_screen.dart';
import '../utils/language.dart';
import 'backdrop_scaffold.dart';
import 'business_logo.dart';
import 'dialogs.dart';
import 'language_switch.dart';

/// The company header and the sidebar around both home screens.
class HomeFrame extends StatefulWidget {
  const HomeFrame({super.key, required this.api, required this.body, this.onReturn});
  final Api api;
  final Widget body;

  /// Called when he comes back from a screen in the sidebar.
  final VoidCallback? onReturn;

  @override
  State<HomeFrame> createState() => _HomeFrameState();
}

class _HomeFrameState extends State<HomeFrame> {
  Json? _business;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final business = await widget.api.get(widget.api.isEmployee ? '/me/business' : '/business');
      if (mounted) setState(() => _business = business as Json);
    } catch (_) {
      // The app works without the name and the logo.
    }
  }

  String get _name {
    final name = _business?['name'] as String? ?? '';
    return name.isEmpty ? tr('ब्यापार', 'Byapar') : name;
  }

  Future<void> _open(BuildContext drawer, Widget screen) async {
    Navigator.pop(drawer);
    await Navigator.push(context, MaterialPageRoute<void>(builder: (_) => screen));
    if (!mounted) return;
    _load();
    widget.onReturn?.call();
  }

  Future<void> _openBusiness(BuildContext drawer) async {
    try {
      final business = await widget.api.get('/business') as Json;
      if (drawer.mounted) await _open(drawer, BusinessScreen(api: widget.api, business: business));
    } catch (error) {
      if (mounted) showMessage(context, error);
    }
  }

  @override
  Widget build(BuildContext context) {
    final colours = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    return BackdropScaffold(
      appBar: AppBar(
        backgroundColor: colours.primary,
        foregroundColor: colours.onPrimary,
        shape: const Border(),
        titleSpacing: 0,
        leading: Builder(
          builder: (context) => IconButton(
            onPressed: Scaffold.of(context).openDrawer,
            tooltip: tr('मेनु', 'Menu'),
            icon: const Icon(Icons.menu),
          ),
        ),
        title: Row(
          spacing: 10,
          children: [
            BusinessLogo(api: widget.api, business: _business, size: 38),
            Expanded(
              child: Text(
                _name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: text.titleLarge?.copyWith(color: colours.onPrimary),
              ),
            ),
          ],
        ),
        actions: const [LanguageSwitch(), SizedBox(width: 8)],
      ),
      drawer: Drawer(
        child: Builder(
          builder: (drawer) => SafeArea(
            child: ListView(
              padding: const EdgeInsets.symmetric(vertical: 20),
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 20),
                  child: Row(
                    spacing: 12,
                    children: [
                      BusinessLogo(api: widget.api, business: _business, size: 56),
                      Expanded(child: Text(_name, style: text.headlineSmall)),
                    ],
                  ),
                ),
                const Divider(),
                const SizedBox(height: 8),
                if (!widget.api.isEmployee) ...[
                  _item(
                    Icons.storefront_outlined,
                    tr('पसलको विवरण', 'Company profile'),
                    () => _openBusiness(drawer),
                  ),
                  _item(
                    Icons.palette_outlined,
                    tr('सामानका किसिम र रङ', 'Product kinds and colours'),
                    () => _open(drawer, ProductOptionsScreen(api: widget.api)),
                  ),
                  if (_business?['ownsSeveral'] == true)
                    _item(
                      Icons.swap_horiz,
                      tr('अर्को व्यवसाय खोल्ने', 'Switch business'),
                      () => widget.api.onBusiness?.call(null),
                    ),
                ],
                _item(
                  Icons.settings_outlined,
                  tr('सेटिङ', 'Settings'),
                  () => _open(drawer, SettingsScreen(api: widget.api)),
                ),
                _item(
                  Icons.logout,
                  tr('बाहिर निस्कने', 'Sign out'),
                  () => signOut(context, widget.api),
                ),
              ],
            ),
          ),
        ),
      ),
      body: widget.body,
    );
  }

  Widget _item(IconData icon, String label, VoidCallback onTap) => ListTile(
    minTileHeight: 56,
    leading: Icon(icon),
    title: Text(label, style: Theme.of(context).textTheme.titleMedium),
    onTap: onTap,
  );
}

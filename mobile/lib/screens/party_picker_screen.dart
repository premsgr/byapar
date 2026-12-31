import 'package:material_ui/material_ui.dart';

import '../api/api_client.dart';
import '../widgets/backdrop_scaffold.dart';
import '../widgets/loader.dart';
import '../widgets/save_bar.dart';
import 'party_form_screen.dart';
import '../utils/language.dart';

/// Finds a customer or supplier, or adds a new one. Closes with the chosen party.
class PartyPickerScreen extends StatefulWidget {
  const PartyPickerScreen({super.key, required this.api});
  final Api api;

  @override
  State<PartyPickerScreen> createState() => _PartyPickerScreenState();
}

class _PartyPickerScreenState extends State<PartyPickerScreen> {
  late Future<dynamic> _parties;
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
    _parties = widget.api.get('/parties');
  }

  Future<void> _add() async {
    final party = await Navigator.push(
      context,
      MaterialPageRoute<Json>(
        builder: (_) => PartyFormScreen(api: widget.api, name: _search.text.trim()),
      ),
    );
    if (party != null && mounted) Navigator.pop(context, party);
  }

  @override
  Widget build(BuildContext context) => BackdropScaffold(
    appBar: AppBar(title: Text(tr('कोसँग?', 'With whom?'))),
    body: Column(
      children: [
        Padding(
          padding: const EdgeInsets.all(16),
          child: TextField(
            controller: _search,
            onChanged: (_) => setState(() {}),
            decoration: InputDecoration(
              labelText: tr('नाम खोज्नुहोस्', 'Search by name'),
              prefixIcon: Icon(Icons.search),
            ),
          ),
        ),
        Expanded(
          child: Loader(
            future: _parties,
            onRetry: () => setState(_load),
            builder: (data) {
              final typed = _search.text.trim().toLowerCase();
              final found = [
                for (final p in data as List)
                  if ((p['name'] as String).toLowerCase().contains(typed)) p as Json,
              ];
              if (found.isEmpty) {
                return Center(
                  child: Text(
                    tr('कोही भेटिएन। तलबाट नयाँ थप्नुहोस्।', 'Nobody found. Add them below.'),
                  ),
                );
              }
              return ListView(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                children: [
                  for (final p in found)
                    Card(
                      child: ListTile(
                        title: Text(
                          p['name'] as String,
                          style: Theme.of(context).textTheme.titleLarge,
                        ),
                        onTap: () => Navigator.pop(context, p),
                      ),
                    ),
                ],
              );
            },
          ),
        ),
      ],
    ),
    bottomNavigationBar: SaveBar(label: tr('नयाँ थप्ने', 'Add new'), busy: false, onPressed: _add),
  );
}

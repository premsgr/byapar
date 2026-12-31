import 'package:material_ui/material_ui.dart';

import '../api/api_client.dart';
import '../utils/format.dart';
import '../widgets/backdrop_scaffold.dart';
import '../widgets/loader.dart';
import 'entries_screen.dart';
import 'entry_form_screen.dart';
import 'party_screen.dart';
import '../utils/language.dart';

/// What all customers owe the business, and what the business owes all suppliers.
({num receive, num pay}) partyTotals(List<dynamic> parties) {
  num receive = 0, pay = 0;
  for (final p in parties) {
    final balance = p['balance'] as num;
    balance > 0 ? receive += balance : pay -= balance;
  }
  return (receive: receive, pay: pay);
}

class MoneyScreen extends StatefulWidget {
  const MoneyScreen({super.key, required this.api});
  final Api api;

  @override
  State<MoneyScreen> createState() => _MoneyScreenState();
}

class _MoneyScreenState extends State<MoneyScreen> {
  late Future<dynamic> _parties;

  @override
  void initState() {
    super.initState();
    _load();
  }

  void _load() {
    _parties = widget.api.get('/parties');
  }

  Future<void> _open(Widget screen) async {
    await Navigator.push(context, MaterialPageRoute<void>(builder: (_) => screen));
    if (mounted) setState(_load);
  }

  @override
  Widget build(BuildContext context) => BackdropScaffold(
    appBar: AppBar(title: Text(tr('किनबेच', 'Purchases & sales'))),
    body: Loader(
      future: _parties,
      onRetry: () => setState(_load),
      builder: (data) => _content(data as List),
    ),
  );

  Widget _content(List<dynamic> parties) {
    final text = Theme.of(context).textTheme;
    final totals = partyTotals(parties);
    // Open balances first, the largest on top; settled ones stay below in name order.
    final open = parties.where((p) => p['balance'] != 0).toList()
      ..sort((a, b) => (b['balance'] as num).abs().compareTo((a['balance'] as num).abs()));

    Widget button(IconData icon, String kind) => Expanded(
      child: FilledButton.tonalIcon(
        onPressed: () => _open(EntryFormScreen(api: widget.api, kind: kind)),
        icon: Icon(icon),
        label: Text(entryKinds[kind]!, textAlign: TextAlign.center),
      ),
    );

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Text(
          tr('पाउनु छ ${rupees(totals.receive)}', 'To receive ${rupees(totals.receive)}'),
          style: text.headlineSmall,
        ),
        Text(
          tr('दिनु छ ${rupees(totals.pay)}', 'To pay ${rupees(totals.pay)}'),
          style: text.headlineSmall,
        ),
        const SizedBox(height: 20),
        Row(
          spacing: 12,
          children: [button(Icons.sell, 'sale'), button(Icons.shopping_cart, 'purchase')],
        ),
        const SizedBox(height: 12),
        Row(
          spacing: 12,
          children: [button(Icons.south_west, 'received'), button(Icons.north_east, 'paid')],
        ),
        const SizedBox(height: 12),
        Row(
          spacing: 12,
          children: [
            for (final isSale in [true, false])
              Expanded(
                child: OutlinedButton(
                  onPressed: () => _open(EntriesScreen(api: widget.api, isSale: isSale)),
                  child: Text(
                    isSale ? tr('सबै बेचेको', 'All sales') : tr('सबै किनेको', 'All purchases'),
                  ),
                ),
              ),
          ],
        ),
        const SizedBox(height: 28),
        Text(tr('ग्राहक र साहु', 'Customers and suppliers'), style: text.titleLarge),
        if (parties.isEmpty)
          Padding(
            padding: EdgeInsets.only(top: 8),
            child: Text(
              tr(
                'अहिले कोही छैन। माथिबाट पहिलो किनेको वा बेचेको लेख्नुहोस्।',
                'Nobody here yet. Record the first purchase or sale above.',
              ),
            ),
          ),
        for (final p in [...open, ...parties.where((p) => p['balance'] == 0)])
          Card(
            child: ListTile(
              title: Text(p['name'] as String, style: text.titleLarge),
              subtitle: Text(partyBalance(p['balance'] as num), style: text.titleMedium),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => _open(
                PartyScreen(api: widget.api, partyId: p['id'] as int, name: p['name'] as String),
              ),
            ),
          ),
      ],
    );
  }
}

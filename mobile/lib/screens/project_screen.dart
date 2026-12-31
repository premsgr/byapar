import 'package:material_ui/material_ui.dart';

import '../api/api_client.dart';
import '../utils/format.dart';
import '../widgets/amount_line.dart';
import '../widgets/backdrop_scaffold.dart';
import '../widgets/bill_tile.dart';
import '../widgets/dialogs.dart';
import '../widgets/history_tile.dart';
import '../widgets/employee_avatar.dart';
import '../widgets/loader.dart';
import '../widgets/product_photo.dart';
import '../widgets/save_bar.dart';
import '../widgets/screen_actions.dart';
import 'bill_form_screen.dart';
import 'entry_form_screen.dart';
import 'material_screen.dart';
import 'party_screen.dart';
import 'project_cost_screen.dart';
import 'project_form_screen.dart';
import '../utils/language.dart';

/// One project: what it sells for, what it cost so far, and the profit.
class ProjectScreen extends StatefulWidget {
  const ProjectScreen({super.key, required this.api, required this.projectId, required this.name});
  final Api api;
  final String projectId;
  final String name;

  @override
  State<ProjectScreen> createState() => _ProjectScreenState();
}

class _ProjectScreenState extends State<ProjectScreen> with ScreenActions {
  late Future<dynamic> _project;

  @override
  void load() {
    _project = widget.api.get('/projects/${widget.projectId}');
  }

  void _openParty(dynamic id, dynamic name) =>
      open(PartyScreen(api: widget.api, partyId: id as int, name: name as String));

  void _openEntry(Json project, String kind, {Json? party, num? amount}) => open(
    EntryFormScreen(api: widget.api, kind: kind, party: party, project: project, amount: amount),
  );

  @override
  Widget build(BuildContext context) => Loader(
    future: _project,
    onRetry: () => setState(load),
    builder: (data) => _content(data as Json),
    frame: (body) => BackdropScaffold(
      appBar: AppBar(title: Text(widget.name)),
      body: body,
    ),
  );

  Widget _content(Json project) {
    final text = Theme.of(context).textTheme;
    final [price, sold, labour, material, other, cost, profit] = [
      for (final key in ['price', 'sold', 'labour', 'material', 'other', 'cost', 'profit'])
        project[key] as num,
    ];
    final done = project['done'] == true;
    final note = project['note'] as String;
    final workers = project['workers'] as List;
    final purchases = project['purchases'] as List;
    final costs = project['costs'] as List;
    final materials = project['materials'] as List;
    final bills = project['bills'] as List;
    final billed = bills.any((b) => b['voided'] != true);
    final discount = project['discount'] as num;
    // Null from a server that is older than the app.
    final received = project['received'] as num?;
    final due = project['due'] as num? ?? 0;
    final payments = project['payments'] as List? ?? const [];
    final customer = {'id': project['partyId'], 'name': project['partyName']};
    String paymentLabel(Json e) => '${entryKinds[e['kind']]} ${rupees(e['amount'] as num)}';
    String costLabel(Json c) => '${costKinds[c['kind']]} ${rupees(c['amount'] as num)}';

    return BackdropScaffold(
      appBar: AppBar(
        title: Text(project['name'] as String),
        actions: [
          TextButton(
            onPressed: busy
                ? null
                : () => billed
                      ? showMessage(context, ApiException('billed'))
                      : open(ProjectFormScreen(api: widget.api, project: project)),
            child: Text(tr('सच्याउने', 'Edit')),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          Text(
            // Before a price is agreed, the costs alone would look like a loss.
            price == 0
                ? tr('दाम तय भएको छैन', 'Price not agreed yet')
                : profit < 0
                ? tr('घाटा ${rupees(-profit)}', 'Loss ${rupees(-profit)}')
                : tr('नाफा ${rupees(profit)}', 'Profit ${rupees(profit)}'),
            style: text.headlineMedium?.copyWith(
              color: price > 0 && profit < 0 ? Theme.of(context).colorScheme.error : null,
            ),
          ),
          if (!done)
            Text(tr('अहिलेसम्म लेखेको खर्च अनुसार।', 'Based on the costs recorded so far.')),
          const SizedBox(height: 16),
          AmountLine(tr('बेच्ने दाम', 'Selling price'), price, bold: true),
          if (discount > 0) AmountLine(tr('छुट', 'Discount'), -discount),
          AmountLine(tr('कामदारको ज्याला', 'Employees’ labour'), labour),
          AmountLine(tr('सामान', 'Material'), material),
          AmountLine(tr('भाडा / अरू', 'Transport / other'), other),
          AmountLine(tr('जम्मा खर्च', 'Total cost'), cost, bold: true),
          if (received != null) ...[
            const Divider(),
            AmountLine(tr('ग्राहकले तिरेको', 'Received from customer'), received),
            if (price > 0)
              AmountLine(
                due < 0 ? tr('बढी पाएको', 'Received too much') : tr('पाउन बाँकी', 'Remaining'),
                due.abs(),
                bold: true,
              ),
          ],
          if (sold > 0)
            AmountLine(tr('ग्राहकको हिसाबमा चढेको', 'Added to customer’s balance'), sold),
          if (sold > price && !billed)
            Text(
              tr(
                'हिसाबमा चढेको रकम बेच्ने दामभन्दा बढी छ। ग्राहकको हिसाब हेर्नुहोस्।',
                'The amount in the balance is more than the selling price. Check the customer’s balance.',
              ),
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
          const SizedBox(height: 20),
          Row(
            spacing: 12,
            children: [
              _button(
                Icons.shopping_cart,
                tr('सामान किनेको', 'Purchase'),
                () => _openEntry(project, 'purchase'),
              ),
              _button(
                Icons.local_shipping,
                tr('अरू खर्च', 'Other cost'),
                () => open(ProjectCostScreen(api: widget.api, project: project)),
              ),
            ],
          ),
          if (received != null) ...[
            const SizedBox(height: 12),
            Row(
              spacing: 12,
              children: [
                _button(
                  Icons.south_west,
                  entryKinds['received']!,
                  () => _openEntry(project, 'received', party: customer),
                ),
                if (due > 0)
                  _button(
                    Icons.discount,
                    tr('छुट दिने', 'Give discount'),
                    () => _openEntry(project, 'discount', party: customer),
                  ),
              ],
            ),
          ],
          if (price > 0 && !billed) ...[
            const SizedBox(height: 12),
            OutlinedButton.icon(
              onPressed: busy
                  ? null
                  : () => open(BillFormScreen(api: widget.api, project: project)),
              icon: const Icon(Icons.receipt_long),
              label: Text(tr('बिल बनाउने', 'Make bill')),
            ),
          ],
          if (bills.isNotEmpty) _heading(tr('बिल', 'Bill')),
          for (final b in bills) BillTile(api: widget.api, bill: b as Json, busy: busy, run: run),
          if (payments.isNotEmpty) _heading(tr('पाएको पैसा र छुट', 'Money received and discounts')),
          for (final e in payments)
            // Cancelling this one would cancel the whole sale, so that is left to the customer's page.
            if (e['kind'] == 'sale')
              _tile(
                '${entryKinds['received']} ${rupees(e['amount'] as num)}',
                [
                  tr('बेच्दा नै पाएको', 'Received with the sale'),
                  dayLabel(fromApiDate(e['date'] as String)),
                  if (e['voided'] == true) tr('रद्द भयो', 'Cancelled'),
                ].join('\n'),
                onTap: () => _openParty(project['partyId'], project['partyName']),
              )
            else
              HistoryTile(
                label: paymentLabel(e as Json),
                row: e,
                onCancel: busy
                    ? null
                    : () => run(
                        tr(
                          '${project['partyName']}\n${paymentLabel(e)} रद्द गर्ने?',
                          '${project['partyName']}\nCancel ${paymentLabel(e)}?',
                        ),
                        tr('हो, रद्द', 'Yes, cancel it'),
                        () => widget.api.post('/entries/${e['id']}/void'),
                      ),
              ),
          _heading(tr('ग्राहक', 'Customer')),
          _tile(
            project['partyName'] as String,
            note.isEmpty ? tr('हिसाब हेर्ने', 'View balance') : note,
            onTap: () => _openParty(project['partyId'], project['partyName']),
          ),
          _heading(tr('के के बनाउने', 'What to make')),
          for (final item in project['items'] as List)
            _tile(
              tr(
                '${item['name']}, ${number(item['quantity'] as num)} वटा',
                '${item['name']}, ${number(item['quantity'] as num)} pcs',
              ),
              [
                if ((item['size'] ?? '') != '')
                  tr('साइज: ${item['size']}', 'Size: ${item['size']}'),
                if ((item['note'] ?? '') != '') item['note'],
                if (item['code'] != null) tr('कोड ${item['code']}', 'Code ${item['code']}'),
                tr(
                  '${rupees(item['price'] as num)} का दरले ${rupees(item['amount'] as num)}',
                  '${rupees(item['price'] as num)} each, ${rupees(item['amount'] as num)}',
                ),
              ].join('\n'),
              leading: item['productId'] == null
                  ? null
                  : ProductPhoto(
                      api: widget.api,
                      product: {
                        'id': item['productId'],
                        'name': item['name'],
                        'photo': item['photo'],
                      },
                    ),
            ),
          if (workers.isNotEmpty) _heading(tr('काम गरेका', 'Who worked')),
          for (final w in workers)
            _tile(
              w['name'] as String,
              leading: EmployeeAvatar(api: widget.api, employee: w as Json),
              tr(
                '${number(w['hours'] as num)} घण्टा, ${rupees(w['earned'] as num)}',
                '${number(w['hours'] as num)} hours, ${rupees(w['earned'] as num)}',
              ),
            ),
          if (purchases.isNotEmpty) _heading(tr('किनेको सामान', 'Purchases')),
          for (final e in purchases)
            _tile(
              rupees(e['amount'] as num),
              [
                e['partyName'],
                if (e['note'] != '') e['note'],
                dayLabel(fromApiDate(e['date'] as String)),
              ].join('\n'),
              onTap: () => _openParty(e['partyId'], e['partyName']),
            ),
          if (materials.isNotEmpty) _heading(tr('स्टकबाट लगेको', 'Taken from stock')),
          for (final m in materials)
            _tile(
              '${m['name']}, ${number(m['quantity'] as num)} ${m['unit']}',
              '${rupees(m['cost'] as num)}\n${dayLabel(fromApiDate(m['date'] as String))}',
              onTap: () => open(
                MaterialScreen(
                  api: widget.api,
                  materialId: m['materialId'] as int,
                  name: m['name'] as String,
                ),
              ),
            ),
          if (costs.isNotEmpty) _heading(tr('अरू खर्च', 'Other cost')),
          for (final c in costs)
            HistoryTile(
              label: costLabel(c as Json),
              row: c,
              onCancel: busy
                  ? null
                  : () => run(
                      tr('${costLabel(c)} रद्द गर्ने?', 'Cancel ${costLabel(c)}?'),
                      tr('हो, रद्द', 'Yes, cancel it'),
                      () => widget.api.post('/project-costs/${c['id']}/void'),
                    ),
            ),
          const SizedBox(height: 28),
          OutlinedButton(
            onPressed: busy
                ? null
                : () => run(
                    done
                        ? tr(
                            '${project['name']}\nफेरि काम सुरु गर्ने?',
                            '${project['name']}\nStart work again?',
                          )
                        : tr(
                            '${project['name']}\nकाम सकियो? अब हाजिरी र किनेकोमा यो प्रोजेक्ट देखिँदैन।',
                            '${project['name']}\nIs the work finished? The project will no longer be offered in attendance and purchases.',
                          ),
                    done ? tr('हो, सुरु', 'Yes, start') : tr('हो, सकियो', 'Yes, finished'),
                    () => widget.api.patch('/projects/${widget.projectId}', {'done': !done}),
                  ),
            child: Text(
              done
                  ? tr('फेरि काम सुरु गर्ने', 'Start work again')
                  : tr('काम सकियो', 'Work finished'),
            ),
          ),
        ],
      ),
      bottomNavigationBar: billed || sold >= price
          ? null
          : SaveBar(
              label: tr('ग्राहकको हिसाबमा चढाउने', 'Add to customer’s balance'),
              busy: busy,
              onPressed: () => _openEntry(
                project,
                'sale',
                party: customer,
                // Kept to paisa: a float subtraction can leave 0.30000000000000004.
                amount: ((price - sold) * 100).round() / 100,
              ),
            ),
    );
  }

  Widget _button(IconData icon, String label, VoidCallback onTap) => Expanded(
    child: FilledButton.tonalIcon(
      onPressed: busy ? null : onTap,
      icon: Icon(icon),
      label: Text(label, textAlign: TextAlign.center),
    ),
  );

  Widget _heading(String label) => Padding(
    padding: const EdgeInsets.only(top: 28),
    child: Text(label, style: Theme.of(context).textTheme.titleLarge),
  );

  Widget _tile(String title, String subtitle, {Widget? leading, VoidCallback? onTap}) {
    final text = Theme.of(context).textTheme;
    return Card(
      child: ListTile(
        leading: leading,
        title: Text(title, style: text.titleMedium),
        subtitle: Text(subtitle, style: text.bodyLarge),
        trailing: onTap == null ? null : const Icon(Icons.chevron_right),
        onTap: onTap,
      ),
    );
  }
}

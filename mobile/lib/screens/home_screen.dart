import 'package:material_ui/material_ui.dart';
import 'package:nepali_utils/nepali_utils.dart' show NepaliDateTime;

import '../api/api_client.dart';
import '../utils/format.dart';
import '../utils/language.dart';
import '../widgets/call_button.dart';
import '../widgets/home_button.dart';
import '../widgets/home_frame.dart';
import '../widgets/screen_actions.dart';
import 'advance_requests_screen.dart';
import 'attendance_screen.dart';
import 'bills_screen.dart';
import 'dues_screen.dart';
import 'employees_screen.dart';
import 'give_money_screen.dart';
import 'money_screen.dart';
import 'projects_screen.dart';
import 'salary_screen.dart';
import 'stock_screen.dart';

typedef _Today = ({
  List<dynamic> attendance,
  ({num receive, num pay}) totals,
  int waiting,
  List<dynamic> due,
});

/// The owner's dashboard: how today stands, then everything else, the most used first.
class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key, required this.api, this.now = NepaliDateTime.nepalNow});
  final Api api;

  /// The time in Nepal, which tests set.
  final NepaliDateTime Function() now;

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> with ScreenActions {
  late Future<_Today> _today;
  late final AppLifecycleListener _lifecycle;

  @override
  void initState() {
    super.initState();
    // The phone may have been put away in the morning and be opened again in the evening.
    _lifecycle = AppLifecycleListener(onResume: () => setState(load));
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    super.dispose();
  }

  @override
  void load() {
    _today = () async {
      final [
        attendance as List,
        parties as List,
        advances as List,
        reminders as List,
      ] = await Future.wait([
        widget.api.get('/attendance', {'date': apiDate(today)}),
        widget.api.get('/parties'),
        widget.api.get('/advance-requests'),
        widget.api.get('/reminders'),
      ]);
      return (
        attendance: attendance,
        totals: partyTotals(parties),
        waiting: advances.where((r) => r['answer'] == null).length,
        due: [
          for (final r in reminders)
            if (r['date'] == apiDate(today) || isOverdue(r as Json)) r,
        ],
      );
    }();
  }

  @override
  Widget build(BuildContext context) {
    final api = widget.api;
    return HomeFrame(
      api: api,
      onReturn: () => setState(load),
      body: FutureBuilder(
        future: _today,
        builder: (context, snapshot) {
          final data = snapshot.data;
          final rows = data?.attendance ?? const [];
          final isLate =
              widget.now().hour >= 18 && rows.isNotEmpty && rows.every((r) => r['hours'] == null);
          return ListView(
            padding: const EdgeInsets.all(16),
            children: [
              Text(dayLabel(today), style: Theme.of(context).textTheme.headlineSmall),
              const SizedBox(height: 12),
              if (snapshot.hasError && snapshot.connectionState == ConnectionState.done)
                Card(
                  margin: EdgeInsets.zero,
                  child: ListTile(
                    title: Text('${snapshot.error}'),
                    trailing: TextButton(
                      onPressed: () => setState(load),
                      child: Text(tr('फेरि प्रयास', 'Try again')),
                    ),
                  ),
                )
              else
                _figures(data),
              for (final r in data?.due ?? const []) _dueCard(r as Json),
              const SizedBox(height: 16),
              HomeGrid(
                children: [
                  HomeButton(
                    Icons.how_to_reg,
                    tr('हाजिरी', 'Attendance'),
                    () => open(AttendanceScreen(api: api)),
                    alert: isLate ? tr('हाजिरी बाँकी', 'Not marked') : null,
                  ),
                  HomeButton(
                    Icons.payments,
                    tr('पेस्की', 'Advance'),
                    () => open(GiveMoneyScreen(api: api)),
                  ),
                  HomeButton(
                    Icons.account_balance_wallet,
                    tr('तलब', 'Salary'),
                    () => open(SalaryScreen(api: api)),
                  ),
                  HomeButton(
                    Icons.front_hand,
                    tr('पेस्कीको माग', 'Advance requests'),
                    () => open(AdvanceRequestsScreen(api: api)),
                    count: data?.waiting ?? 0,
                  ),
                  HomeButton(
                    Icons.groups,
                    tr('कामदार', 'Employees'),
                    () => open(EmployeesScreen(api: api)),
                  ),
                  HomeButton(
                    Icons.chair_alt,
                    tr('प्रोजेक्ट', 'Projects'),
                    () => open(ProjectsScreen(api: api)),
                  ),
                  HomeButton(
                    Icons.receipt_long,
                    tr('बिल', 'Bills'),
                    () => open(BillsScreen(api: api)),
                  ),
                  HomeButton(
                    Icons.inventory_2,
                    tr('स्टक', 'Stock'),
                    () => open(StockScreen(api: api)),
                  ),
                  HomeButton(
                    Icons.storefront,
                    tr('किनबेच', 'Purchases & sales'),
                    () => open(MoneyScreen(api: api)),
                  ),
                ],
              ),
            ],
          );
        },
      ),
    );
  }

  /// Money he planned to ask for or pay today, or on a day that has passed.
  Widget _dueCard(Json reminder) {
    final text = Theme.of(context).textTheme;
    final receive = reminder['kind'] == 'receive';
    final (name, amount) = (reminder['partyName'], rupees(reminder['amount'] as num));
    return Card(
      margin: const EdgeInsets.only(top: 12),
      child: ListTile(
        title: Text(
          receive
              ? tr('$name सँग $amount माग्ने', 'Ask $name for $amount')
              : tr('$name लाई $amount दिने', 'Pay $name $amount'),
          style: text.titleLarge,
        ),
        subtitle: Text(
          [dueLabel(reminder), if (reminder['note'] != '') reminder['note']].join('\n'),
          style: text.bodyLarge?.copyWith(
            color: isOverdue(reminder) ? Theme.of(context).colorScheme.error : null,
          ),
        ),
        trailing: CallButton(reminder['phone'] as String),
        onTap: () => open(DuesScreen(api: widget.api, receive: receive)),
      ),
    );
  }

  /// The same height while it loads, so that the buttons below stay where they are.
  Widget _figures(_Today? data) {
    final text = Theme.of(context).textTheme;
    final muted = Theme.of(context).colorScheme.onSurfaceVariant;
    Widget figure(String label, String? value, Widget screen) => InkWell(
      onTap: () => open(screen),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 14, 14, 0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: 2,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(label, style: text.bodyMedium?.copyWith(color: muted)),
                ),
                Icon(Icons.chevron_right, size: 20, color: muted),
              ],
            ),
            Text(value ?? '…', style: text.headlineSmall),
            // The bottom margin. It gives way when a font that loads late makes the text taller.
            const Flexible(child: SizedBox(height: 12)),
          ],
        ),
      ),
    );
    Widget pair(Widget left, Widget right) => IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(child: left),
          const VerticalDivider(),
          Expanded(child: right),
        ],
      ),
    );
    return Card(
      margin: EdgeInsets.zero,
      clipBehavior: Clip.antiAlias,
      child: Column(
        children: [
          // The figure's bottom margin needs a bounded height.
          IntrinsicHeight(
            child: figure(
              tr('आज काममा', 'Present today'),
              data == null ? null : _present(data.attendance),
              AttendanceScreen(api: widget.api),
            ),
          ),
          const Divider(),
          pair(
            figure(
              tr('पाउनु छ', 'To receive'),
              data == null ? null : rupees(data.totals.receive),
              DuesScreen(api: widget.api, receive: true),
            ),
            figure(
              tr('दिनु छ', 'To pay'),
              data == null ? null : rupees(data.totals.pay),
              DuesScreen(api: widget.api, receive: false),
            ),
          ),
        ],
      ),
    );
  }

  String _present(List<dynamic> rows) {
    if (rows.isEmpty) return tr('कामदार छैन', 'No employees');
    if (rows.every((r) => r['hours'] == null)) return tr('राखेको छैन', 'Not marked yet');
    final present = rows.where((r) => (r['hours'] ?? 0) > 0).length;
    return '${number(present)} / ${number(rows.length)}';
  }
}

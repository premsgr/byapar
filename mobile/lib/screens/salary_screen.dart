import 'package:material_ui/material_ui.dart';

import '../api/api_client.dart';
import '../utils/format.dart';
import '../widgets/arrow_picker.dart';
import '../widgets/backdrop_scaffold.dart';
import '../widgets/employee_avatar.dart';
import '../widgets/loader.dart';
import 'employee_month_screen.dart';
import '../utils/language.dart';

class SalaryScreen extends StatefulWidget {
  const SalaryScreen({super.key, required this.api});
  final Api api;

  @override
  State<SalaryScreen> createState() => _SalaryScreenState();
}

class _SalaryScreenState extends State<SalaryScreen> {
  var _month = Month.of(today);
  late Future<dynamic> _rows;

  @override
  void initState() {
    super.initState();
    _load();
  }

  void _load() {
    _rows = widget.api.get('/salary', _month.range);
  }

  void _show(Month month) => setState(() {
    _month = month;
    _load();
  });

  @override
  Widget build(BuildContext context) => BackdropScaffold(
    appBar: AppBar(title: Text(tr('तलब', 'Salary'))),
    body: Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
          child: ArrowPicker(
            label: _month.label,
            onBack: () => _show(_month.previous),
            onForward: _month.isCurrent ? null : () => _show(_month.next),
          ),
        ),
        Expanded(
          child: Loader(
            future: _rows,
            onRetry: () => setState(_load),
            builder: (d) => _list(d as List),
          ),
        ),
      ],
    ),
  );

  Widget _list(List<dynamic> rows) {
    final total = rows.fold<num>(
      0,
      (sum, r) => (r['due'] as num) > 0 ? sum + (r['due'] as num) : sum,
    );
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: Text(
            tr('जम्मा दिन बाँकी ${rupees(total)}', 'Total to pay ${rupees(total)}'),
            style: Theme.of(context).textTheme.titleLarge,
          ),
        ),
        for (final r in rows)
          Card(
            child: ListTile(
              leading: EmployeeAvatar(api: widget.api, employee: r as Json),
              title: Text(r['name'] as String, style: Theme.of(context).textTheme.titleLarge),
              subtitle: Text(
                balanceLabel(r['due'] as num),
                style: Theme.of(context).textTheme.titleMedium,
              ),
              trailing: const Icon(Icons.chevron_right),
              onTap: () async {
                await Navigator.push(
                  context,
                  MaterialPageRoute<void>(
                    builder: (_) => EmployeeMonthScreen(
                      api: widget.api,
                      month: _month,
                      employeeId: r['employeeId'] as int,
                      name: r['name'] as String,
                    ),
                  ),
                );
                if (mounted) setState(_load);
              },
            ),
          ),
      ],
    );
  }
}

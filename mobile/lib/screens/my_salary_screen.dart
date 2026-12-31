import 'package:material_ui/material_ui.dart';

import '../api/api_client.dart';
import '../utils/format.dart';
import '../widgets/arrow_picker.dart';
import '../widgets/backdrop_scaffold.dart';
import '../widgets/loader.dart';
import '../widgets/salary_month.dart';
import '../utils/language.dart';

/// The signed-in employee's own salary, one month at a time.
class MySalaryScreen extends StatefulWidget {
  const MySalaryScreen({super.key, required this.api, this.month});
  final Api api;

  /// The month to start with, instead of this one.
  final Month? month;

  @override
  State<MySalaryScreen> createState() => _MySalaryScreenState();
}

class _MySalaryScreenState extends State<MySalaryScreen> {
  late var _month = widget.month ?? Month.of(today);
  late Future<dynamic> _data;

  @override
  void initState() {
    super.initState();
    _load();
  }

  void _load() {
    _data = widget.api.get('/me/month', _month.range);
  }

  void _show(Month month) => setState(() {
    _month = month;
    _load();
  });

  @override
  Widget build(BuildContext context) => BackdropScaffold(
    appBar: AppBar(title: Text(tr('मेरो तलब', 'My salary'))),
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
            future: _data,
            onRetry: () => setState(_load),
            builder: (data) => SalaryMonth(data: data as Json),
          ),
        ),
      ],
    ),
  );
}

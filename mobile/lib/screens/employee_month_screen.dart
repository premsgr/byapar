import 'package:material_ui/material_ui.dart';

import '../api/api_client.dart';
import '../utils/format.dart';
import '../widgets/backdrop_scaffold.dart';
import '../widgets/dialogs.dart';
import '../widgets/loader.dart';
import '../widgets/salary_month.dart';
import '../utils/language.dart';

class EmployeeMonthScreen extends StatefulWidget {
  const EmployeeMonthScreen({
    super.key,
    required this.api,
    required this.month,
    required this.employeeId,
    required this.name,
  });

  final Api api;
  final Month month;
  final int employeeId;
  final String name;

  @override
  State<EmployeeMonthScreen> createState() => _EmployeeMonthScreenState();
}

class _EmployeeMonthScreenState extends State<EmployeeMonthScreen> {
  late Future<dynamic> _data;
  var _paymentId = newId();
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  void _load() {
    _data = widget.api.get('/employees/${widget.employeeId}/month', widget.month.range);
  }

  Future<void> _run(Future<dynamic> Function() action) async {
    setState(() => _busy = true);
    try {
      await action();
      if (mounted) showMessage(context, tr('सेभ भयो', 'Saved'));
    } catch (error) {
      if (mounted) showMessage(context, error);
    } finally {
      if (mounted) {
        setState(() {
          _busy = false;
          _load();
        });
      }
    }
  }

  Future<void> _pay(double due) async {
    final amount = await askNumber(
      context,
      tr('${widget.name}: कति तलब दिनुभयो?', '${widget.name}: how much salary did you pay?'),
      initial: due,
      max: due,
    );
    if (amount == null || amount == 0 || !mounted) return;
    await _run(() async {
      try {
        await widget.api.post('/payments', {
          'id': _paymentId,
          'employeeId': widget.employeeId,
          'kind': 'salary',
          'amount': amount,
          'paidOn': apiDate(today),
          'month': widget.month.range,
        });
        _paymentId = newId();
      } on ApiException catch (error) {
        if (error.code == 'already_saved') _paymentId = newId();
        rethrow;
      }
    });
  }

  Future<void> _cancel(Json payment) async {
    final question = tr(
      '${paymentKinds[payment['kind']]} ${rupees(payment['amount'] as num)} रद्द गर्ने?',
      'Cancel ${paymentKinds[payment['kind']]} ${rupees(payment['amount'] as num)}?',
    );
    if (!await confirm(context, question, yes: tr('हो, रद्द', 'Yes, cancel it'), danger: true) ||
        !mounted) {
      return;
    }
    await _run(() => widget.api.post('/payments/${payment['id']}/void'));
  }

  @override
  Widget build(BuildContext context) => BackdropScaffold(
    appBar: AppBar(title: Text(widget.name)),
    body: Loader(
      future: _data,
      onRetry: () => setState(_load),
      builder: (data) => SalaryMonth(
        data: data as Json,
        title: widget.month.label,
        busy: _busy,
        onPay: _pay,
        onCancel: _cancel,
      ),
    ),
  );
}

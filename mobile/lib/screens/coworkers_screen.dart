import 'package:material_ui/material_ui.dart';

import '../api/api_client.dart';
import '../widgets/backdrop_scaffold.dart';
import '../widgets/call_button.dart';
import '../widgets/employee_avatar.dart';
import '../widgets/loader.dart';
import '../widgets/screen_actions.dart';
import '../utils/language.dart';

/// The people who work here, as an employee sees them: name and phone.
class CoworkersScreen extends StatefulWidget {
  const CoworkersScreen({super.key, required this.api});
  final Api api;

  @override
  State<CoworkersScreen> createState() => _CoworkersScreenState();
}

class _CoworkersScreenState extends State<CoworkersScreen> with ScreenActions {
  late Future<dynamic> _coworkers;

  @override
  void load() {
    _coworkers = widget.api.get('/me/coworkers');
  }

  @override
  Widget build(BuildContext context) => BackdropScaffold(
    appBar: AppBar(title: Text(tr('कामदार', 'Employees'))),
    body: Loader(
      future: _coworkers,
      onRetry: () => setState(load),
      builder: (data) => ListView(
        padding: const EdgeInsets.all(16),
        children: [
          for (final e in data as List)
            Card(
              child: ListTile(
                leading: EmployeeAvatar(api: widget.api, employee: e as Json),
                title: Text(e['name'] as String, style: Theme.of(context).textTheme.titleLarge),
                subtitle: Text(
                  e['phone'] == ''
                      ? tr('फोन लेखिएको छैन', 'No phone number')
                      : e['phone'] as String,
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                trailing: CallButton(e['phone'] as String),
              ),
            ),
        ],
      ),
    ),
  );
}

import 'package:material_ui/material_ui.dart';

import '../api/api_client.dart';
import '../utils/format.dart';
import '../widgets/backdrop_scaffold.dart';
import '../widgets/loader.dart';
import '../widgets/save_bar.dart';
import 'bills_screen.dart';
import 'project_form_screen.dart';
import 'project_screen.dart';
import '../utils/language.dart';

/// All projects, the unfinished ones first.
class ProjectsScreen extends StatefulWidget {
  const ProjectsScreen({super.key, required this.api});
  final Api api;

  @override
  State<ProjectsScreen> createState() => _ProjectsScreenState();
}

class _ProjectsScreenState extends State<ProjectsScreen> {
  late Future<dynamic> _projects;

  @override
  void initState() {
    super.initState();
    _load();
  }

  void _load() {
    _projects = widget.api.get('/projects');
  }

  Future<void> _open(Widget screen) async {
    await Navigator.push(context, MaterialPageRoute<Object?>(builder: (_) => screen));
    if (mounted) setState(_load);
  }

  @override
  Widget build(BuildContext context) => BackdropScaffold(
    appBar: AppBar(
      title: Text(tr('प्रोजेक्ट', 'Projects')),
      actions: [
        TextButton(
          onPressed: () => _open(BillsScreen(api: widget.api)),
          child: Text(tr('सबै बिल', 'All bills')),
        ),
      ],
    ),
    body: Loader(
      future: _projects,
      onRetry: () => setState(_load),
      builder: (data) => _content(data as List),
    ),
    bottomNavigationBar: SaveBar(
      label: tr('नयाँ प्रोजेक्ट', 'New project'),
      busy: false,
      onPressed: () => _open(ProjectFormScreen(api: widget.api)),
    ),
  );

  Widget _content(List<dynamic> projects) {
    if (projects.isEmpty) {
      return Center(
        child: Padding(
          padding: EdgeInsets.all(24),
          child: Text(
            tr(
              'अहिले कुनै प्रोजेक्ट छैन।\nतलबाट ग्राहकको पहिलो काम थप्नुहोस्।',
              'There are no projects yet.\nAdd the first customer’s work below.',
            ),
            textAlign: TextAlign.center,
          ),
        ),
      );
    }
    final done = projects.where((p) => p['done'] == true);
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        for (final p in projects)
          if (p['done'] != true) _tile(p as Json),
        if (done.isNotEmpty) ...[
          const SizedBox(height: 24),
          Text(tr('सकिएका', 'Finished'), style: Theme.of(context).textTheme.titleLarge),
          for (final p in done) _tile(p as Json),
        ],
      ],
    );
  }

  /// Without the profit: the customer may be looking at the phone too.
  Widget _tile(Json project) {
    final text = Theme.of(context).textTheme;
    return Card(
      child: ListTile(
        title: Text(project['name'] as String, style: text.titleLarge),
        subtitle: Text(
          '${project['partyName']}\n${rupees(project['price'] as num)}',
          style: text.titleMedium,
        ),
        trailing: const Icon(Icons.chevron_right),
        onTap: () => _open(
          ProjectScreen(
            api: widget.api,
            projectId: project['id'] as String,
            name: project['name'] as String,
          ),
        ),
      ),
    );
  }
}

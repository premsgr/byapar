import 'package:material_ui/material_ui.dart';

import '../api/api_client.dart';
import '../utils/format.dart';
import '../widgets/backdrop_scaffold.dart';
import '../widgets/loader.dart';
import '../widgets/product_photo.dart';
import '../widgets/screen_actions.dart';
import '../utils/language.dart';

/// The projects as an employee sees them: who for and what to make, without any money.
class MyProjectsScreen extends StatefulWidget {
  const MyProjectsScreen({super.key, required this.api});
  final Api api;

  @override
  State<MyProjectsScreen> createState() => _MyProjectsScreenState();
}

class _MyProjectsScreenState extends State<MyProjectsScreen> with ScreenActions {
  late Future<dynamic> _projects;

  @override
  void load() {
    _projects = widget.api.get('/me/projects');
  }

  @override
  Widget build(BuildContext context) => BackdropScaffold(
    appBar: AppBar(title: Text(tr('प्रोजेक्ट', 'Projects'))),
    body: Loader(
      future: _projects,
      onRetry: () => setState(load),
      builder: (data) => _list(data as List),
    ),
  );

  Widget _list(List<dynamic> projects) {
    if (projects.isEmpty) {
      return Center(child: Text(tr('अहिले कुनै प्रोजेक्ट छैन।', 'There are no projects now.')));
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

  Widget _tile(Json project) {
    final text = Theme.of(context).textTheme;
    return Card(
      child: ListTile(
        title: Text(project['name'] as String, style: text.titleLarge),
        subtitle: Text(project['partyName'] as String, style: text.titleMedium),
        trailing: const Icon(Icons.chevron_right),
        onTap: () => open(
          _MyProjectScreen(
            api: widget.api,
            projectId: project['id'] as String,
            name: project['name'] as String,
          ),
        ),
      ),
    );
  }
}

class _MyProjectScreen extends StatefulWidget {
  const _MyProjectScreen({required this.api, required this.projectId, required this.name});
  final Api api;
  final String projectId;
  final String name;

  @override
  State<_MyProjectScreen> createState() => _MyProjectScreenState();
}

class _MyProjectScreenState extends State<_MyProjectScreen> with ScreenActions {
  late Future<dynamic> _project;

  @override
  void load() {
    _project = widget.api.get('/me/projects/${widget.projectId}');
  }

  @override
  Widget build(BuildContext context) => BackdropScaffold(
    appBar: AppBar(title: Text(widget.name)),
    body: Loader(
      future: _project,
      onRetry: () => setState(load),
      builder: (data) => _content(data as Json),
    ),
  );

  Widget _content(Json project) {
    final text = Theme.of(context).textTheme;
    return ListView(
      padding: const EdgeInsets.all(20),
      children: [
        Text(project['partyName'] as String, style: text.headlineSmall),
        if (project['note'] != '') Text(project['note'] as String, style: text.titleMedium),
        if (project['done'] == true)
          Text(tr('काम सकियो', 'Work finished'), style: text.titleMedium),
        const SizedBox(height: 20),
        Text(tr('के के बनाउने', 'What to make'), style: text.titleLarge),
        for (final item in project['items'] as List)
          Card(
            child: ListTile(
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
              title: Text(item['name'] as String, style: text.titleLarge),
              subtitle: Text(
                [
                  tr(
                    '${number(item['quantity'] as num)} वटा',
                    '${number(item['quantity'] as num)} pcs',
                  ),
                  if ((item['size'] ?? '') != '')
                    tr('साइज: ${item['size']}', 'Size: ${item['size']}'),
                  if ((item['note'] ?? '') != '') item['note'],
                  if (item['code'] != null) tr('कोड ${item['code']}', 'Code ${item['code']}'),
                ].join('\n'),
                style: text.titleMedium,
              ),
            ),
          ),
      ],
    );
  }
}

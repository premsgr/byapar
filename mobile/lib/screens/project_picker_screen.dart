import 'package:material_ui/material_ui.dart';

import '../api/api_client.dart';
import '../widgets/backdrop_scaffold.dart';
import '../widgets/loader.dart';
import '../utils/language.dart';

/// Chooses an unfinished project, or any project of [partyId], who may pay after the work. Closes with its id and name; both are null for "no project".
class ProjectPickerScreen extends StatefulWidget {
  const ProjectPickerScreen({super.key, required this.api, this.partyId});
  final Api api;
  final int? partyId;

  @override
  State<ProjectPickerScreen> createState() => _ProjectPickerScreenState();
}

class _ProjectPickerScreenState extends State<ProjectPickerScreen> {
  late Future<dynamic> _projects;

  @override
  void initState() {
    super.initState();
    _load();
  }

  void _load() {
    _projects = widget.api.get('/projects');
  }

  @override
  Widget build(BuildContext context) => BackdropScaffold(
    appBar: AppBar(title: Text(tr('कुन प्रोजेक्ट?', 'Which project?'))),
    body: Loader(
      future: _projects,
      onRetry: () => setState(_load),
      builder: (data) => ListView(
        children: [
          for (final p in data as List)
            if (widget.partyId == null ? p['done'] != true : p['partyId'] == widget.partyId)
              _tile(p['name'] as String, p['partyName'] as String, p['id'] as String),
          _tile(
            tr('कुनै होइन', 'None'),
            widget.partyId == null
                ? tr('यो प्रोजेक्टको खर्चमा जोडिँदैन', 'Not added to any project’s cost')
                : tr('ग्राहकको हिसाबमा मात्र जोडिन्छ', 'Only added to the customer’s balance'),
            null,
          ),
        ],
      ),
    ),
  );

  Widget _tile(String title, String subtitle, String? id) {
    final text = Theme.of(context).textTheme;
    return Card(
      child: ListTile(
        title: Text(title, style: text.titleLarge),
        subtitle: Text(subtitle, style: text.titleMedium),
        onTap: () => Navigator.pop<Json>(context, {'id': id, 'name': id == null ? null : title}),
      ),
    );
  }
}

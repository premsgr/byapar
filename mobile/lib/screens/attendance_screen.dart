import 'package:material_ui/material_ui.dart';

import '../api/api_client.dart';
import '../utils/format.dart';
import '../widgets/arrow_picker.dart';
import '../widgets/backdrop_scaffold.dart';
import '../widgets/dialogs.dart';
import '../widgets/employee_avatar.dart';
import '../widgets/loader.dart';
import '../widgets/save_bar.dart';
import '../widgets/unsaved_guard.dart';
import 'project_picker_screen.dart';
import '../utils/language.dart';

/// Hours to show first: what is saved, or a full day when the whole day is new.
/// On a day already saved, someone without an entry counts as absent, never as paid.
Map<int, double> startingHours(List<dynamic> rows) {
  final isNewDay = rows.every((r) => r['hours'] == null);
  return {
    for (final r in rows)
      r['employeeId'] as int: (r['hours'] as num?)?.toDouble() ?? (isNewDay ? 8 : 0),
  };
}

class AttendanceScreen extends StatefulWidget {
  const AttendanceScreen({super.key, required this.api});
  final Api api;

  @override
  State<AttendanceScreen> createState() => _AttendanceScreenState();
}

class _AttendanceScreenState extends State<AttendanceScreen> {
  var _day = today;
  late Future<List<dynamic>> _rows;
  Map<int, double> _hours = {};

  /// The project each person worked on: its id and name, both null for none.
  Map<int, Json> _projects = {};

  /// What he types as a new advance for each person.
  final _advances = <int, TextEditingController>{};

  /// The id of each new advance. Kept until the day is saved, so that a retry is stored once.
  final _advanceIds = <int, String>{};
  bool _hasProjects = false;
  bool _saved = false;
  bool _changed = false;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    for (final field in _advances.values) {
      field.dispose();
    }
    super.dispose();
  }

  void _load() {
    final day = _day;
    _hours = {};
    _advanceIds.clear();
    for (final field in _advances.values) {
      field.clear();
    }
    _changed = false;
    _rows = () async {
      final [rows as List, projects as List] = await Future.wait([
        widget.api.get('/attendance', {'date': apiDate(day)}),
        widget.api.get('/projects'),
      ]);
      // A slow answer for a day he has already left must not replace the current one.
      if (mounted && day == _day) {
        setState(() {
          _hours = startingHours(rows);
          _saved = rows.any((r) => r['hours'] != null);
          _projects = {
            for (final r in rows)
              r['employeeId'] as int: {'id': r['projectId'], 'name': r['projectName']},
          };
          _hasProjects = projects.any((p) => p['done'] != true);
        });
      }
      return rows;
    }();
  }

  Future<void> _save(List<dynamic> rows) async {
    final advances = <int, double>{};
    for (final r in rows) {
      final id = r['employeeId'] as int;
      final typed = _advances[id]?.text.trim() ?? '';
      if (typed.isEmpty) continue;
      final amount = parseNumber(typed);
      if (amount == null || amount <= 0) {
        return showMessage(
          context,
          tr('${r['name']}: पेस्कीको रकम मिलेन', '${r['name']}: the advance is not valid'),
        );
      }
      advances[id] = amount;
    }
    if (advances.isNotEmpty) {
      final question = [
        tr('पेस्की दिनुभयो?', 'Did you give these advances?'),
        for (final r in rows)
          if (advances[r['employeeId']] case final amount?) '${r['name']}: ${rupees(amount)}',
      ].join('\n');
      if (!await confirm(context, question, yes: tr('हो, दिएँ', 'Yes, given')) || !mounted) return;
    }
    setState(() => _busy = true);
    try {
      await widget.api.put('/attendance', {
        'date': apiDate(_day),
        'entries': [
          for (final MapEntry(:key, :value) in _hours.entries)
            {
              'employeeId': key,
              'hours': value,
              'projectId': value > 0 ? _projects[key]!['id'] : null,
              if (advances[key] case final amount?)
                'advance': {'id': _advanceIds[key] ??= newId(), 'amount': amount},
            },
        ],
      });
      if (!mounted) return;
      // Also shows the new advances as already given.
      setState(_load);
      showMessage(context, tr('हाजिरी सेभ भयो', 'Attendance saved'));
    } catch (error) {
      if (!mounted) return;
      // An earlier try did arrive, with other amounts. Show what is saved, so that nothing is given twice.
      if (error is ApiException && error.code == 'already_saved') setState(_load);
      showMessage(context, error);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _set(int id, double hours) => setState(() {
    _hours[id] = hours;
    _changed = true;
  });

  Future<void> _askOther(int id, String name) async {
    final hours = await askNumber(
      context,
      tr('$name: कति घण्टा?', '$name: how many hours?'),
      initial: _hours[id],
      max: 24,
    );
    if (hours != null) _set(id, (hours * 2).round() / 2);
  }

  Future<void> _pickProject(int id) async {
    final project = await Navigator.push(
      context,
      MaterialPageRoute<Json>(builder: (_) => ProjectPickerScreen(api: widget.api)),
    );
    if (project == null || !mounted) return;
    setState(() {
      _projects[id] = project;
      _changed = true;
    });
  }

  @override
  Widget build(BuildContext context) => UnsavedGuard(
    isChanged: () => _changed,
    busy: _busy,
    child: BackdropScaffold(
      appBar: AppBar(title: Text(tr('हाजिरी', 'Attendance'))),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
            child: ArrowPicker.day(
              day: _day,
              onChanged: (day) async {
                if (_busy || !await mayLeave(context, changed: _changed) || !mounted) {
                  return;
                }
                setState(() {
                  _day = day;
                  _load();
                });
              },
            ),
          ),
          Expanded(
            child: Loader(
              future: _rows,
              onRetry: () => setState(_load),
              builder: (rows) => rows.isEmpty
                  ? Center(child: Text(tr('पहिले कामदार थप्नुहोस्।', 'Add an employee first.')))
                  : ListView(
                      padding: const EdgeInsets.all(16),
                      children: [
                        if (!_saved)
                          Text(
                            tr(
                              'यो दिन सेभ भएको छैन। नआएको वा थप काम गरेको मात्र मिलाउनुहोस्।',
                              'This day is not saved. Change only those who were absent or worked extra.',
                            ),
                            style: TextStyle(color: Theme.of(context).colorScheme.error),
                          ),
                        for (final r in rows) _row(r as Json),
                      ],
                    ),
            ),
          ),
        ],
      ),
      bottomNavigationBar: FutureBuilder(
        future: _rows,
        builder: (context, snapshot) => SaveBar(
          label: _saved && !_changed ? tr('सेभ भएको छ', 'Saved') : tr('सेभ गर्नुहोस्', 'Save'),
          busy: _busy,
          onPressed: _hours.isEmpty || !snapshot.hasData || (_saved && !_changed)
              ? null
              : () => _save(snapshot.data!),
        ),
      ),
    ),
  );

  Widget _row(Json row) {
    final id = row['employeeId'] as int;
    final name = row['name'] as String;
    final given = (row['advanceToday'] ?? 0) as num;
    final text = Theme.of(context).textTheme;
    final choices = {
      0.0: tr('आएन', 'Absent'),
      8.0: tr('पूरा दिन', 'Full day'),
      12.0: tr('पूरा + ४ घण्टा', 'Full + 4 hours'),
    };
    final hours = _hours[id] ?? 0;
    final project = _projects[id]?['name'] as String?;
    final isOther = !choices.containsKey(hours);
    return Card(
      margin: const EdgeInsets.only(top: 12),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: 12,
          children: [
            Row(
              spacing: 12,
              children: [
                EmployeeAvatar(api: widget.api, employee: row),
                Expanded(child: Text(name, style: text.titleLarge)),
              ],
            ),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final MapEntry(:key, :value) in choices.entries)
                  _chip(value, hours == key, () => _set(id, key)),
                _chip(
                  isOther
                      ? tr('${number(hours)} घण्टा', '${number(hours)} hours')
                      : tr('अरू', 'Other'),
                  isOther,
                  () => _askOther(id, name),
                ),
              ],
            ),
            if (hours > 0 && (_hasProjects || project != null))
              TextButton.icon(
                onPressed: _busy ? null : () => _pickProject(id),
                icon: const Icon(Icons.chair_alt),
                label: Text(
                  project == null
                      ? tr('कुन प्रोजेक्ट? छान्नुहोस्', 'Which project?')
                      : tr('प्रोजेक्ट: $project', 'Project: $project'),
                ),
              ),
            TextField(
              controller: _advances[id] ??= TextEditingController(),
              enabled: !_busy,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              onChanged: (_) {
                if (!_changed) setState(() => _changed = true);
              },
              decoration: InputDecoration(
                labelText: tr('पेस्की दिएको भए', 'Advance given, if any'),
                prefixText: rupeeSign,
                helperText: given > 0
                    ? tr(
                        'यो दिन ${rupees(given)} दिइसकेको छ। लेखेको त्यसमा थपिन्छ।',
                        '${rupees(given)} already given this day. This is added to it.',
                      )
                    : null,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _chip(String label, bool selected, VoidCallback onTap) =>
      ChoiceChip(label: Text(label), selected: selected, onSelected: _busy ? null : (_) => onTap());
}

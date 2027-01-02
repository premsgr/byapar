import 'package:material_ui/material_ui.dart';

import '../api/api_client.dart';
import '../utils/format.dart';
import '../utils/language.dart';
import '../widgets/backdrop_scaffold.dart';
import '../widgets/cached_photo.dart';
import '../widgets/dialogs.dart';
import '../widgets/employee_avatar.dart';
import '../widgets/loader.dart';
import '../widgets/photo_picker.dart';
import '../widgets/screen_actions.dart';
import '../widgets/support_card.dart';
import 'change_pin_screen.dart';
import 'profile_screen.dart';

/// What someone can change about themselves, and the language of the app.
class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key, required this.api});
  final Api api;

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> with ScreenActions {
  /// The owner's name and login phone, or the employee's own row.
  late Future<Json> _me;

  @override
  void load() {
    _me = () async {
      if (!widget.api.isEmployee) return await widget.api.get('/me/profile') as Json;
      final month = await widget.api.get('/me/month', Month.of(today).range);
      return month['salary'] as Json;
    }();
  }

  Future<void> _setPhoto() async {
    final photo = await pickPhoto(context, size: smallPhotoSize);
    if (photo == null || !mounted) return;
    setState(() => busy = true);
    try {
      await widget.api.putPhoto('/me/photo', photo);
      if (mounted) showMessage(context, tr('सेभ भयो', 'Saved'));
    } catch (error) {
      if (mounted) showMessage(context, error);
    } finally {
      if (mounted) {
        setState(() {
          busy = false;
          load();
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) => BackdropScaffold(
    appBar: AppBar(title: Text(tr('सेटिङ', 'Settings'))),
    body: ListView(
      padding: const EdgeInsets.all(16),
      children: [
        _heading(tr('मेरो विवरण', 'My profile')),
        Loader(
          future: _me,
          onRetry: () => setState(load),
          builder: (me) => widget.api.isEmployee ? _employee(me) : _owner(me),
        ),
        Card(
          child: ListTile(
            minTileHeight: 64,
            leading: const Icon(Icons.lock_outline),
            title: Text(tr('पिन फेर्ने', 'Change PIN')),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => open(ChangePinScreen(api: widget.api)),
          ),
        ),
        const SizedBox(height: 24),
        _heading(tr('भाषा', 'Language')),
        SegmentedButton(
          segments: const [
            ButtonSegment(value: false, label: Text('नेपाली')),
            ButtonSegment(value: true, label: Text('English')),
          ],
          selected: {isEnglish.value},
          onSelectionChanged: (value) => setEnglish(value.first),
        ),
        const SizedBox(height: 24),
        _heading(tr('सहयोग', 'Help')),
        const SupportCard(),
      ],
    ),
  );

  Widget _heading(String label) => Padding(
    padding: const EdgeInsets.only(bottom: 8),
    child: Text(label, style: Theme.of(context).textTheme.titleLarge),
  );

  Widget _owner(Json me) => Card(
    child: ListTile(
      minTileHeight: 72,
      leading: EmployeeAvatar.owner(api: widget.api, employee: me),
      title: Text(me['name'] == '' ? tr('नाम राखेको छैन', 'No name yet') : me['name'] as String),
      subtitle: Text(localDigits(me['phone'] as String)),
      trailing: Icon(Icons.edit, semanticLabel: tr('सच्याउने', 'Edit')),
      onTap: () => open(ProfileScreen(api: widget.api, profile: me)),
    ),
  );

  Widget _employee(Json me) => Card(
    child: Padding(
      padding: const EdgeInsets.all(16),
      child: Row(
        spacing: 16,
        children: [
          EmployeeAvatar(api: widget.api, employee: me, size: 72),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(me['name'] as String, style: Theme.of(context).textTheme.titleLarge),
                TextButton.icon(
                  onPressed: busy ? null : _setPhoto,
                  icon: const Icon(Icons.photo_camera),
                  label: Text(
                    me['photo'] == null
                        ? tr('फोटो थप्ने', 'Add photo')
                        : tr('फोटो फेर्ने', 'Change photo'),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    ),
  );
}

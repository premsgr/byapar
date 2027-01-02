import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../utils/format.dart';
import '../utils/language.dart';
import 'dialogs.dart';

/// The version of the app, and a way to tell us about a problem. Both values are set by the Makefile.
class SupportCard extends StatelessWidget {
  const SupportCard({super.key, this.phone = const String.fromEnvironment('SUPPORT_PHONE')});

  /// Ten digits. Empty when the app is run without one: then only the version shows.
  final String phone;

  static const version = String.fromEnvironment('APP_VERSION', defaultValue: 'dev');

  /// A WhatsApp chat with the version already typed, so that every report says it.
  static Uri uri(String phone) =>
      Uri.https('wa.me', '/977$phone', {'text': 'Byapar $version\n${tr('समस्या', 'Problem')}: '});

  Future<void> _send(BuildContext context) async {
    var opened = false;
    try {
      opened = await launchUrl(uri(phone), mode: LaunchMode.externalApplication);
    } catch (_) {
      // Neither WhatsApp nor a browser.
    }
    if (!opened && context.mounted) {
      final number = localDigits(phone);
      showMessage(
        context,
        tr('WhatsApp खुलेन। फोन गर्नुहोस्: $number', 'Could not open WhatsApp. Call $number'),
      );
    }
  }

  @override
  Widget build(BuildContext context) => Card(
    child: Column(
      children: [
        if (phone.isNotEmpty)
          ListTile(
            minTileHeight: 64,
            leading: const Icon(Icons.chat_outlined),
            title: Text(tr('समस्या पठाउने', 'Send a problem')),
            subtitle: Text(tr('WhatsApp मा लेख्नुहोस्', 'Write to us on WhatsApp')),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => _send(context),
          ),
        ListTile(
          minTileHeight: 64,
          leading: const Icon(Icons.info_outline),
          title: Text(tr('एपको भर्सन', 'App version')),
          subtitle: const Text(version),
        ),
      ],
    ),
  );
}

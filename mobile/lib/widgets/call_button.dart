import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../utils/format.dart';
import '../utils/language.dart';
import 'dialogs.dart';

/// Opens the phone's dialer with [phone] filled in. Nothing is shown without a number.
class CallButton extends StatelessWidget {
  const CallButton(this.phone, {super.key});
  final String phone;

  /// Null when there is no number in [phone]. The first one, when two are written.
  static Uri? uri(String phone) {
    final number = RegExp(r'\+?[0-9][0-9 ()-]{2,}').firstMatch(englishDigits(phone))?[0];
    return number == null
        ? null
        : Uri(scheme: 'tel', path: number.replaceAll(RegExp('[^0-9+]'), ''));
  }

  Future<void> _call(BuildContext context, Uri uri) async {
    var opened = false;
    try {
      opened = await launchUrl(uri);
    } catch (_) {
      // A tablet without a phone app.
    }
    if (!opened && context.mounted) {
      showMessage(context, tr('फोन खुलेन: $phone', 'Could not open the phone: $phone'));
    }
  }

  @override
  Widget build(BuildContext context) => switch (uri(phone)) {
    null => const SizedBox.shrink(),
    final uri => IconButton.filledTonal(
      onPressed: () => _call(context, uri),
      tooltip: tr('फोन गर्ने', 'Call'),
      iconSize: 28,
      icon: const Icon(Icons.call),
    ),
  };
}

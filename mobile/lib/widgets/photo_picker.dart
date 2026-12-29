import 'dart:typed_data';

import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';

import 'dialogs.dart';
import '../utils/language.dart';

/// Takes or chooses a photo, made small enough to send. Null when he changes his mind.
/// A bill needs [size] 2000 to stay readable.
Future<Uint8List?> pickPhoto(BuildContext context, {double size = 2000}) async {
  final source = await showModalBottomSheet<ImageSource>(
    context: context,
    builder: (context) => SafeArea(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 12,
          children: [
            FilledButton.icon(
              onPressed: () => Navigator.pop(context, ImageSource.camera),
              icon: const Icon(Icons.photo_camera),
              label: Text(tr('फोटो खिच्ने', 'Take a photo')),
            ),
            OutlinedButton.icon(
              onPressed: () => Navigator.pop(context, ImageSource.gallery),
              icon: const Icon(Icons.photo_library),
              label: Text(tr('फोनमा भएको फोटो', 'Choose from the phone')),
            ),
          ],
        ),
      ),
    ),
  );
  if (source == null) return null;
  try {
    final file = await ImagePicker().pickImage(
      source: source,
      maxWidth: size,
      maxHeight: size,
      imageQuality: 80,
    );
    return await file?.readAsBytes();
  } catch (_) {
    if (context.mounted) {
      showMessage(context, tr('फोटो लिन सकिएन।', 'Could not get the photo.'));
    }
    return null;
  }
}

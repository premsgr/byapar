import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';

import '../utils/language.dart';
import 'cached_photo.dart';
import 'photo_picker.dart';

/// Someone's round photo, with a button to add or change it. The form sends the photo when it is saved.
class PhotoField extends StatelessWidget {
  const PhotoField({
    super.key,
    required this.photo,
    required this.saved,
    required this.hasSaved,
    required this.busy,
    required this.onPicked,
  });

  /// Chosen now and not sent yet.
  final Uint8List? photo;

  /// Shown until one is chosen, 80 wide.
  final Widget saved;
  final bool hasSaved;
  final bool busy;
  final ValueChanged<Uint8List> onPicked;

  @override
  Widget build(BuildContext context) => Row(
    spacing: 16,
    children: [
      if (photo case final photo?)
        ClipOval(
          child: Image.memory(
            photo,
            width: 80,
            height: 80,
            fit: BoxFit.cover,
            semanticLabel: tr('छानेको फोटो', 'Chosen photo'),
          ),
        )
      else
        saved,
      Expanded(
        child: OutlinedButton.icon(
          onPressed: busy
              ? null
              : () async {
                  final picked = await pickPhoto(context, size: smallPhotoSize);
                  if (picked != null && context.mounted) onPicked(picked);
                },
          icon: const Icon(Icons.photo_camera),
          label: Text(
            photo != null || hasSaved
                ? tr('फोटो फेर्ने', 'Change photo')
                : tr('फोटो थप्ने', 'Add photo'),
          ),
        ),
      ),
    ],
  );
}

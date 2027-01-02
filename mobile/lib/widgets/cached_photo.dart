import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';

import '../api/api_client.dart';
import '../utils/language.dart';

/// Enough to recognise what is in it. Larger ones would make the lists slow on mobile data.
const smallPhotoSize = 1000.0;

/// A photo from the server, small and square unless [size] is null, or [fallback] when there is none.
class CachedPhoto extends StatefulWidget {
  const CachedPhoto({
    super.key,
    required this.api,
    required this.path,
    required this.name,
    required this.label,
    required this.size,
    required this.fallback,
    this.radius = 12,
    this.fit = BoxFit.cover,
  });
  final Api api;
  final String path;

  /// Changes when the photo is replaced. Null when there is none.
  final String? name;

  /// What a screen reader says.
  final String label;

  /// Null fills the space there is.
  final double? size;
  final double radius;
  final BoxFit fit;
  final Widget fallback;

  /// Every photo loaded since the app was opened, so that the lists don't fetch them again.
  /// shortcut: never emptied, keep only the latest ones when there are several hundred photos.
  static final _loaded = <String, Future<Uint8List>>{};

  @override
  State<CachedPhoto> createState() => _CachedPhotoState();
}

class _CachedPhotoState extends State<CachedPhoto> {
  Future<Uint8List>? _photo;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(CachedPhoto old) {
    super.didUpdateWidget(old);
    if (old.name != widget.name || old.path != widget.path) _load();
  }

  void _load() {
    final name = widget.name;
    _photo = name == null
        ? null
        : CachedPhoto._loaded[name] ??= widget.api.getBytes(widget.path).onError<Object>((
            error,
            stack,
          ) {
            CachedPhoto._loaded.remove(name); // Tried again the next time it is shown.
            return Future.error(error, stack);
          });
  }

  @override
  Widget build(BuildContext context) => ClipRRect(
    borderRadius: BorderRadius.circular(widget.radius),
    child: ColoredBox(
      color: Theme.of(context).colorScheme.surfaceContainerHighest,
      child: SizedBox.square(
        dimension: widget.size,
        child: _photo == null
            ? widget.fallback
            : FutureBuilder(
                future: _photo,
                builder: (context, snapshot) {
                  if (snapshot.hasError) {
                    return Icon(
                      Icons.broken_image,
                      semanticLabel: tr('फोटो खुलेन', 'The photo could not be opened'),
                    );
                  }
                  if (!snapshot.hasData) return const SizedBox.shrink();
                  return Image.memory(
                    snapshot.data!,
                    fit: widget.fit,
                    cacheWidth: widget.size == null
                        ? null
                        : (widget.size! * MediaQuery.devicePixelRatioOf(context)).round(),
                    semanticLabel: widget.label,
                  );
                },
              ),
      ),
    ),
  );
}

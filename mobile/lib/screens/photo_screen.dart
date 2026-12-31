import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';

import '../api/api_client.dart';
import '../widgets/backdrop_scaffold.dart';
import '../widgets/loader.dart';

/// One photo, to look at closely.
class PhotoScreen extends StatefulWidget {
  const PhotoScreen({super.key, required this.api, required this.path, required this.title});
  final Api api;

  /// Where the photo is, such as /entries/1/photo.
  final String path;
  final String title;

  @override
  State<PhotoScreen> createState() => _PhotoScreenState();
}

class _PhotoScreenState extends State<PhotoScreen> {
  late Future<Uint8List> _photo;

  @override
  void initState() {
    super.initState();
    _load();
  }

  void _load() {
    _photo = widget.api.getBytes(widget.path);
  }

  @override
  Widget build(BuildContext context) => BackdropScaffold(
    appBar: AppBar(title: Text(widget.title)),
    body: Loader(
      future: _photo,
      onRetry: () => setState(_load),
      builder: (bytes) => InteractiveViewer(
        maxScale: 6,
        child: Center(child: Image.memory(bytes, semanticLabel: widget.title)),
      ),
    ),
  );
}

import 'package:material_ui/material_ui.dart';

import '../api/api_client.dart';
import '../utils/language.dart';
import 'cached_photo.dart';

/// A small square photo of a product, or a note that it has none.
class ProductPhoto extends StatelessWidget {
  const ProductPhoto({super.key, required this.api, required this.product, this.size = 72});
  final Api api;
  final Json product;
  final double size;

  @override
  Widget build(BuildContext context) => CachedPhoto(
    api: api,
    path: '/products/${product['id']}/photo',
    name: product['photo'] as String?,
    label: tr('${product['name']} को फोटो', 'Photo of ${product['name']}'),
    size: size,
    fallback: Center(child: Text(tr('फोटो छैन', 'No photo'), textAlign: TextAlign.center)),
  );
}

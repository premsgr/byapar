import 'package:material_ui/material_ui.dart';

import '../api/api_client.dart';
import '../utils/language.dart';
import 'cached_photo.dart';

/// The photo of a product in the top half, which stays, and its [details], which scroll below it.
class ProductDetails extends StatelessWidget {
  const ProductDetails({
    super.key,
    required this.api,
    required this.product,
    required this.details,
    this.onPhotoTap,
  });
  final Api api;
  final Json product;
  final List<Widget> details;
  final VoidCallback? onPhotoTap;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, space) => Column(
      children: [
        // Without a photo the details get the room.
        SizedBox(
          width: double.infinity,
          height: product['photo'] == null ? 72 : space.maxHeight / 2,
          child: InkWell(
            onTap: product['photo'] == null ? null : onPhotoTap,
            child: CachedPhoto(
              api: api,
              path: '/products/${product['id']}/photo',
              name: product['photo'] as String?,
              label: tr('${product['name']} को फोटो', 'Photo of ${product['name']}'),
              size: null,
              radius: 0,
              fit: BoxFit.contain,
              fallback: Center(
                child: Text(
                  tr('फोटो छैन', 'No photo'),
                  style: Theme.of(context).textTheme.titleLarge,
                ),
              ),
            ),
          ),
        ),
        Expanded(
          child: ListView(padding: const EdgeInsets.all(16), children: details),
        ),
      ],
    ),
  );
}

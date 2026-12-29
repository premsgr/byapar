import 'package:material_ui/material_ui.dart';

import '../api/api_client.dart';
import '../utils/language.dart';
import 'cached_photo.dart';

/// The company's logo, or a shop icon until there is one.
class BusinessLogo extends StatelessWidget {
  const BusinessLogo({super.key, required this.api, required this.business, this.size = 40});
  final Api api;
  final Json? business;
  final double size;

  @override
  Widget build(BuildContext context) => CachedPhoto(
    api: api,
    path: '/business/true/photo',
    name: business?['photo'] as String?,
    label: tr('पसलको लोगो', 'Company logo'),
    size: size,
    radius: size / 5,
    fit: BoxFit.contain,
    fallback: Icon(
      Icons.storefront,
      size: size * 0.6,
      color: Theme.of(context).colorScheme.primary,
    ),
  );
}

import 'package:material_ui/material_ui.dart';

import '../api/api_client.dart';
import '../utils/format.dart';
import 'product_photo.dart';
import '../utils/language.dart';

/// The code, colour, size and price of a piece of furniture, as far as they are known.
String codeAndPrice(Json product) => [
  tr('कोड ${product['code']}', 'Code ${product['code']}'),
  if (product['colour'] != null) tr('रङ ${product['colour']}', 'Colour ${product['colour']}'),
  if ((product['size'] ?? '') != '') tr('साइज ${product['size']}', 'Size ${product['size']}'),
  if (product['price'] != 0) rupees(product['price'] as num),
].join(', ');

/// One project a product is in: for whom, how many, the size and price there, and the note.
String projectUse(Json use) => [
  '${use['partyName']}, ${use['projectName']}',
  [
    tr('${number(use['quantity'] as num)} वटा', '${number(use['quantity'] as num)} pcs'),
    if (use['size'] != '') tr('साइज ${use['size']}', 'Size ${use['size']}'),
    tr('एउटाको ${rupees(use['price'] as num)}', '${rupees(use['price'] as num)} each'),
  ].join(', '),
  if (use['note'] != '') use['note'],
].join('\n');

/// The products whose name or code contains what he typed.
List<Json> findProducts(List<dynamic> products, String typed) {
  final text = typed.trim().toLowerCase();
  return [
    for (final p in products)
      if ('${p['name']}'.toLowerCase().contains(text) ||
          '${p['code']}'.toLowerCase().contains(englishDigits(text)))
        p as Json,
  ];
}

/// A piece of furniture to choose, with its photo, code, price and how many are ready.
class ProductTile extends StatelessWidget {
  const ProductTile({super.key, required this.api, required this.product, required this.onTap});

  final Api api;
  final Json product;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Card(
      child: ListTile(
        leading: ProductPhoto(api: api, product: product),
        title: Text(product['name'] as String, style: text.titleLarge),
        subtitle: Text(
          tr(
            '${codeAndPrice(product)}\nस्टकमा तयार ${number(product['painted'] as int)} वटा',
            '${codeAndPrice(product)}\n${number(product['painted'] as int)} ready in stock',
          ),
          style: text.titleMedium,
        ),
        onTap: onTap,
      ),
    );
  }
}

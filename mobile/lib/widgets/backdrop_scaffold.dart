import 'package:material_ui/material_ui.dart';

/// The [Scaffold] of every screen, with faint icons of workshop and business tools behind it.
class BackdropScaffold extends StatelessWidget {
  const BackdropScaffold({
    super.key,
    this.appBar,
    this.drawer,
    this.body,
    this.bottomNavigationBar,
    this.isSignIn = false,
  });

  final PreferredSizeWidget? appBar;
  final Widget? drawer;
  final Widget? body;
  final Widget? bottomNavigationBar;

  /// The sign-in page is green instead of grey.
  final bool isSignIn;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colours = theme.colorScheme;
    return Stack(
      fit: StackFit.expand,
      children: [
        ColoredBox(color: isSignIn ? colours.primaryContainer : theme.scaffoldBackgroundColor),
        RepaintBoundary(
          child: CustomPaint(
            painter: _IconPainter(
              isSignIn
                  ? colours.primary.withValues(alpha: 0.1)
                  : colours.outlineVariant.withValues(alpha: 0.7),
            ),
          ),
        ),
        Scaffold(
          backgroundColor: Colors.transparent,
          appBar: appBar,
          drawer: drawer,
          body: body,
          bottomNavigationBar: bottomNavigationBar,
        ),
      ],
    );
  }
}

class _IconPainter extends CustomPainter {
  const _IconPainter(this.colour);
  final Color colour;

  static const _icons = [
    Icons.handyman_outlined,
    Icons.calculate_outlined,
    Icons.chair_outlined,
    Icons.receipt_long_outlined,
    Icons.local_shipping_outlined,
    Icons.carpenter_outlined,
    Icons.payments_outlined,
    Icons.straighten_outlined,
    Icons.storefront_outlined,
    Icons.format_paint_outlined,
    Icons.bar_chart,
    Icons.table_restaurant_outlined,
    Icons.inventory_2_outlined,
    Icons.hardware_outlined,
    Icons.account_balance_wallet_outlined,
    Icons.door_front_door_outlined,
    Icons.calendar_month_outlined,
  ];
  static const _step = 60.0;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.clipRect(Offset.zero & size);
    final glyphs = [
      for (final icon in _icons)
        TextPainter(
          text: TextSpan(
            text: String.fromCharCode(icon.codePoint),
            style: TextStyle(fontFamily: icon.fontFamily, fontSize: 28, color: colour),
          ),
          textDirection: TextDirection.ltr,
        )..layout(),
    ];
    for (var row = 0; row * _step < size.height + _step; row++) {
      for (var column = 0; column * _step < size.width + _step; column++) {
        // 5 and 1 keep the same icon far from itself.
        final glyph = glyphs[(row * 5 + column) % glyphs.length];
        canvas
          ..save()
          ..translate((column + (row.isOdd ? 0.5 : 0)) * _step, (row + 0.5) * _step)
          ..rotate(((row * 3 + column * 2) % 5 - 2) * 0.17);
        glyph.paint(canvas, Offset(-glyph.width / 2, -glyph.height / 2));
        canvas.restore();
      }
    }
    for (final glyph in glyphs) {
      glyph.dispose();
    }
  }

  @override
  bool shouldRepaint(_IconPainter old) => old.colour != colour;
}

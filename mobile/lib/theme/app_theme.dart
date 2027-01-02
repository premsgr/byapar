import 'package:material_ui/material_ui.dart';

const _green = Color(0xFF14532D);
const _line = Color(0xFFDDE3DF);

final _colours = ColorScheme.fromSeed(seedColor: _green).copyWith(
  primary: _green,
  onPrimary: Colors.white,
  primaryContainer: const Color(0xFFDFF0E5),
  onPrimaryContainer: _green,
  secondaryContainer: const Color(0xFFDFF0E5),
  onSecondaryContainer: _green,
  surface: Colors.white,
  surfaceContainerHighest: const Color(0xFFE9EEEB),
  onSurface: const Color(0xFF17211B),
  onSurfaceVariant: const Color(0xFF55635B),
  outline: const Color(0xFF8A968F),
  outlineVariant: _line,
);

TextTheme _text() {
  final typography = Typography.material2021();
  final base = typography.englishLike
      .merge(typography.black)
      .apply(bodyColor: _colours.onSurface, displayColor: _colours.onSurface);
  TextStyle style(TextStyle? from, double size, FontWeight weight) =>
      from!.copyWith(fontSize: size, fontWeight: weight, letterSpacing: 0);
  return base.copyWith(
    displaySmall: style(base.displaySmall, 32, FontWeight.w700),
    headlineMedium: style(base.headlineMedium, 24, FontWeight.w700),
    headlineSmall: style(base.headlineSmall, 20, FontWeight.w700),
    titleLarge: style(base.titleLarge, 18, FontWeight.w600),
    titleMedium: style(base.titleMedium, 16, FontWeight.w400),
    bodyLarge: style(base.bodyLarge, 16, FontWeight.w400),
    bodyMedium: style(base.bodyMedium, 15, FontWeight.w400),
    labelLarge: style(base.labelLarge, 16, FontWeight.w600),
  );
}

final _rounded = RoundedRectangleBorder(borderRadius: BorderRadius.circular(10));
const _buttonText = TextStyle(fontSize: 17, fontWeight: FontWeight.w600);

/// For buttons that cancel, remove or decline something.
final dangerText = TextButton.styleFrom(foregroundColor: _colours.error);
final dangerOutlined = OutlinedButton.styleFrom(foregroundColor: _colours.error);
final dangerFilled = FilledButton.styleFrom(
  backgroundColor: _colours.error,
  foregroundColor: _colours.onError,
);
final dangerIcon = IconButton.styleFrom(
  foregroundColor: _colours.error,
  minimumSize: const Size.square(52),
);

final _inputs = InputDecorationTheme(
  filled: true,
  fillColor: Colors.white,
  border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
  enabledBorder: OutlineInputBorder(
    borderRadius: BorderRadius.circular(10),
    borderSide: BorderSide(color: _colours.outline),
  ),
  helperStyle: const TextStyle(fontSize: 14),
  helperMaxLines: 3,
);

final appTheme = ThemeData(
  colorScheme: _colours,
  textTheme: _text(),
  scaffoldBackgroundColor: const Color(0xFFF4F6F5),
  visualDensity: VisualDensity.standard,
  appBarTheme: AppBarTheme(
    backgroundColor: Colors.white,
    foregroundColor: _colours.onSurface,
    surfaceTintColor: Colors.transparent,
    centerTitle: false,
    titleTextStyle: _text().headlineSmall,
    shape: const Border(bottom: BorderSide(color: _line)),
  ),
  cardTheme: CardThemeData(
    color: Colors.white,
    surfaceTintColor: Colors.transparent,
    elevation: 0,
    margin: const EdgeInsets.symmetric(vertical: 5),
    clipBehavior: Clip.antiAlias,
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(12),
      side: const BorderSide(color: _line),
    ),
  ),
  listTileTheme: const ListTileThemeData(
    contentPadding: EdgeInsets.symmetric(horizontal: 16, vertical: 4),
  ),
  dividerTheme: const DividerThemeData(color: _line, space: 1),
  filledButtonTheme: FilledButtonThemeData(
    style: FilledButton.styleFrom(
      minimumSize: const Size(64, 54),
      shape: _rounded,
      textStyle: _buttonText,
    ),
  ),
  textButtonTheme: TextButtonThemeData(
    style: TextButton.styleFrom(
      minimumSize: const Size(64, 52),
      shape: _rounded,
      textStyle: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
    ),
  ),
  outlinedButtonTheme: OutlinedButtonThemeData(
    style: OutlinedButton.styleFrom(
      minimumSize: const Size(64, 54),
      backgroundColor: Colors.white,
      side: BorderSide(color: _colours.outline),
      shape: _rounded,
      textStyle: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
    ),
  ),
  segmentedButtonTheme: SegmentedButtonThemeData(
    style: SegmentedButton.styleFrom(
      backgroundColor: Colors.white,
      selectedBackgroundColor: _colours.primaryContainer,
      // Segments take their height from padding, not from minimumSize.
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 18),
      shape: _rounded,
      textStyle: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
    ),
  ),
  chipTheme: ChipThemeData(
    backgroundColor: Colors.white,
    selectedColor: _green,
    checkmarkColor: Colors.white,
    side: BorderSide(color: _colours.outline),
    shape: _rounded,
    labelStyle: TextStyle(
      fontSize: 16,
      color: WidgetStateColor.resolveWith(
        (states) => states.contains(WidgetState.selected) ? Colors.white : _colours.onSurface,
      ),
    ),
    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 13),
  ),
  snackBarTheme: const SnackBarThemeData(
    behavior: SnackBarBehavior.floating,
    contentTextStyle: TextStyle(fontSize: 16, color: Colors.white),
  ),
  drawerTheme: const DrawerThemeData(
    backgroundColor: Colors.white,
    surfaceTintColor: Colors.transparent,
  ),
  dialogTheme: const DialogThemeData(backgroundColor: Colors.white),
  dropdownMenuTheme: DropdownMenuThemeData(
    inputDecorationTheme: _inputs,
    menuStyle: const MenuStyle(backgroundColor: WidgetStatePropertyAll(Colors.white)),
  ),
  inputDecorationTheme: _inputs,
);

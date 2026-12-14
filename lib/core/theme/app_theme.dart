import 'package:flutter/material.dart';

/// Cyberpunk x Swiss.
/// Swiss: strict grid, flush-left heavy type, numbered sections, hairline rules.
/// Cyberpunk: near-black ground, neon signal colours, mono read-outs, cut corners.
class AppTheme {
  static const Color background = Color(0xFF0A0A0D);
  static const Color surface = Color(0xFF131318);
  static const Color surfaceHi = Color(0xFF1C1C24);

  static const Color primary = Color(0xFFFF2A55);
  static const Color onPrimary = Color(0xFF0A0A0D);
  static const Color accent = Color(0xFFFF2A55);

  static const Color ink = Color(0xFFF2F2F0);
  static const Color ink70 = Color(0xB3F2F2F0);
  static const Color ink54 = Color(0x8AF2F2F0);
  static const Color ink38 = Color(0x61F2F2F0);
  static const Color ink30 = Color(0x4DF2F2F0);
  static const Color ink24 = Color(0x3DF2F2F0);
  static const Color ink12 = Color(0x1FF2F2F0);
  static const Color ink10 = Color(0x1AF2F2F0);

  static const Color blue = Color(0xFF00E5FF);
  static const Color cyan = Color(0xFF00E5FF);
  static const Color green = Color(0xFF39FF88);
  static const Color yellow = Color(0xFFE8FF00);
  static const Color amber = Color(0xFFFFB000);

  static const String mono = 'SpaceMono';
  static const String sans = 'SpaceGrotesk';

  static const double stroke = 1;
  static const double radius = 0;
  static const double cut = 10;

  static const BorderSide line = BorderSide(color: ink24, width: stroke);
  static const BorderSide lineStrong = BorderSide(color: ink, width: stroke);

  static const TextStyle label = TextStyle(
    fontFamily: mono,
    fontSize: 11,
    fontWeight: FontWeight.w700,
    letterSpacing: 1.4,
    color: ink,
  );

  static const TextStyle display = TextStyle(
    fontFamily: sans,
    fontSize: 40,
    height: 0.95,
    fontWeight: FontWeight.w700,
    letterSpacing: -1.6,
    color: ink,
  );

  static const ShapeBorder sheetShape = Border(top: BorderSide(color: primary));

  static const OutlinedBorder boxShape = BeveledRectangleBorder(
    side: line,
    borderRadius: BorderRadius.only(
      topLeft: Radius.circular(cut),
      bottomRight: Radius.circular(cut),
    ),
  );

  static BeveledRectangleBorder cutShape({
    Color border = ink24,
    double corner = cut,
    double width = stroke,
  }) =>
      BeveledRectangleBorder(
        side: BorderSide(color: border, width: width),
        borderRadius: BorderRadius.only(
          topLeft: Radius.circular(corner),
          bottomRight: Radius.circular(corner),
        ),
      );

  /// Panel decoration. Kept under the old name so every screen picks up the
  /// new look. `shadow` > 0 now means "glow" in the border colour.
  static BoxDecoration brutal({
    Color color = surface,
    double shadow = 0,
    double corner = radius,
    bool circle = false,
    Color border = ink24,
  }) {
    return BoxDecoration(
      color: color,
      shape: circle ? BoxShape.circle : BoxShape.rectangle,
      border: Border.all(color: border, width: stroke),
      boxShadow: shadow <= 0
          ? null
          : [
              BoxShadow(
                  color: border.withValues(alpha: 0.45),
                  blurRadius: shadow * 3,
                  spreadRadius: 0),
            ],
    );
  }

  static ShapeDecoration panel({
    Color color = surface,
    Color border = ink24,
    bool glow = false,
    double corner = cut,
  }) {
    return ShapeDecoration(
      color: color,
      shape: cutShape(border: border, corner: corner),
      shadows: glow
          ? [BoxShadow(color: border.withValues(alpha: 0.5), blurRadius: 14)]
          : null,
    );
  }

  static final ThemeData theme = _build();

  static ThemeData _build() {
    final base = ThemeData(
      brightness: Brightness.dark,
      useMaterial3: true,
      fontFamily: sans,
      scaffoldBackgroundColor: background,
      colorScheme: const ColorScheme.dark(
        primary: primary,
        onPrimary: onPrimary,
        secondary: cyan,
        onSecondary: onPrimary,
        error: primary,
        surface: surface,
        onSurface: ink,
        outline: ink24,
      ),
    );

    return base.copyWith(
      splashFactory: NoSplash.splashFactory,
      highlightColor: ink10,
      dividerColor: ink12,
      dividerTheme: const DividerThemeData(color: ink12, thickness: 1),
      iconTheme: const IconThemeData(color: ink),
      appBarTheme: const AppBarTheme(
        backgroundColor: background,
        foregroundColor: ink,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
        shape: Border(bottom: BorderSide(color: ink12)),
        titleTextStyle: TextStyle(
          fontFamily: mono,
          fontSize: 14,
          fontWeight: FontWeight.w700,
          letterSpacing: 2,
          color: ink,
        ),
      ),
      bottomSheetTheme: const BottomSheetThemeData(
        backgroundColor: surface,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        shape: sheetShape,
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: surface,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        shape: cutShape(border: primary),
        titleTextStyle: const TextStyle(
          fontFamily: mono,
          fontSize: 15,
          fontWeight: FontWeight.w700,
          letterSpacing: 1,
          color: ink,
        ),
        contentTextStyle: const TextStyle(color: ink70, fontSize: 14),
      ),
      popupMenuTheme: PopupMenuThemeData(
        color: surfaceHi,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        shape: cutShape(),
        textStyle: const TextStyle(color: ink, fontSize: 14),
      ),
      tabBarTheme: const TabBarThemeData(
        labelColor: ink,
        unselectedLabelColor: ink38,
        indicatorColor: primary,
        dividerColor: Colors.transparent,
        labelStyle: label,
        unselectedLabelStyle: label,
        tabAlignment: TabAlignment.start,
      ),
      sliderTheme: const SliderThemeData(
        trackHeight: 2,
        activeTrackColor: primary,
        inactiveTrackColor: ink12,
        thumbColor: ink,
        overlayColor: Colors.transparent,
        trackShape: RectangularSliderTrackShape(),
        thumbShape: FaderThumbShape(),
        overlayShape: RoundSliderOverlayShape(overlayRadius: 14),
      ),
      switchTheme: SwitchThemeData(
        thumbColor: WidgetStateProperty.resolveWith((states) =>
            states.contains(WidgetState.selected) ? onPrimary : ink54),
        trackColor: WidgetStateProperty.resolveWith((states) =>
            states.contains(WidgetState.selected) ? primary : surfaceHi),
        trackOutlineColor: WidgetStateProperty.resolveWith((states) =>
            states.contains(WidgetState.selected) ? primary : ink24),
        trackOutlineWidth: const WidgetStatePropertyAll(1),
      ),
      progressIndicatorTheme: const ProgressIndicatorThemeData(
        color: primary,
        linearTrackColor: ink12,
        circularTrackColor: ink12,
      ),
      inputDecorationTheme: const InputDecorationTheme(
        filled: true,
        fillColor: surface,
        hintStyle: TextStyle(color: ink38),
        labelStyle: TextStyle(color: ink54),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.zero,
          borderSide: line,
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.zero,
          borderSide: line,
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.zero,
          borderSide: BorderSide(color: primary, width: 1.5),
        ),
      ),
      textSelectionTheme: const TextSelectionThemeData(
        cursorColor: primary,
        selectionColor: Color(0x55FF2A55),
        selectionHandleColor: primary,
      ),
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          backgroundColor: primary,
          foregroundColor: onPrimary,
          disabledBackgroundColor: ink12,
          elevation: 0,
          shape: cutShape(border: primary, corner: 8),
          textStyle: label,
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: ink,
          side: line,
          shape: cutShape(corner: 8),
          textStyle: label,
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(foregroundColor: ink, textStyle: label),
      ),
      listTileTheme: const ListTileThemeData(
        iconColor: ink,
        textColor: ink,
      ),
      chipTheme: ChipThemeData(
        backgroundColor: surface,
        selectedColor: primary,
        labelStyle: label,
        side: line,
        shape: cutShape(corner: 6),
      ),
      snackBarTheme: const SnackBarThemeData(
        backgroundColor: surfaceHi,
        contentTextStyle: TextStyle(color: ink, fontFamily: mono),
        behavior: SnackBarBehavior.floating,
        elevation: 0,
      ),
    );
  }
}

/// Thin vertical fader cap with a neon centre line.
class FaderThumbShape extends SliderComponentShape {
  const FaderThumbShape({this.width = 10, this.height = 22});

  final double width;
  final double height;

  @override
  Size getPreferredSize(bool isEnabled, bool isDiscrete) => Size(width, height);

  @override
  void paint(
    PaintingContext context,
    Offset center, {
    required Animation<double> activationAnimation,
    required Animation<double> enableAnimation,
    required bool isDiscrete,
    required TextPainter labelPainter,
    required RenderBox parentBox,
    required SliderThemeData sliderTheme,
    required TextDirection textDirection,
    required double value,
    required double textScaleFactor,
    required Size sizeWithOverflow,
  }) {
    final canvas = context.canvas;
    final rect = Rect.fromCenter(center: center, width: width, height: height);
    final accent = sliderTheme.activeTrackColor ?? AppTheme.primary;
    canvas.drawRect(rect, Paint()..color = AppTheme.background);
    canvas.drawRect(
        rect,
        Paint()
          ..color = sliderTheme.thumbColor ?? AppTheme.ink
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1);
    canvas.drawLine(
        Offset(rect.left + 2, center.dy),
        Offset(rect.right - 2, center.dy),
        Paint()
          ..color = accent
          ..strokeWidth = 2);
  }
}

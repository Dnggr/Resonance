import 'package:flutter/material.dart';

class AppTheme {
  static const Color primary = Color(0xFFFF4F00);
  static const Color background = Color(0xFFE4E2DC);
  static const Color surface = Color(0xFFF6F5F1);
  static const Color accent = Color(0xFFD9261C);

  static const Color ink = Color(0xFF111111);
  static const Color ink70 = Color(0xD9111111);
  static const Color ink54 = Color(0xA6111111);
  static const Color ink38 = Color(0x8C111111);
  static const Color ink30 = Color(0x66111111);
  static const Color ink24 = Color(0x4D111111);
  static const Color ink12 = Color(0x24111111);
  static const Color ink10 = Color(0x1A111111);

  static const Color blue = Color(0xFF1463FF);
  static const Color green = Color(0xFF00A86B);
  static const Color yellow = Color(0xFFFFC400);
  static const Color amber = Color(0xFFB86E00);

  static const String mono = 'SpaceMono';
  static const String sans = 'SpaceGrotesk';

  static const double stroke = 2;
  static const double radius = 4;

  static const BorderSide line = BorderSide(color: ink, width: stroke);

  static const TextStyle label = TextStyle(
    fontFamily: mono,
    fontSize: 11,
    fontWeight: FontWeight.w700,
    letterSpacing: 1.2,
    color: ink,
  );

  static const ShapeBorder sheetShape = Border(top: line);

  static const RoundedRectangleBorder boxShape = RoundedRectangleBorder(
    side: line,
    borderRadius: BorderRadius.all(Radius.circular(radius)),
  );

  static BoxDecoration brutal({
    Color color = surface,
    double shadow = 3,
    double corner = radius,
    bool circle = false,
  }) {
    return BoxDecoration(
      color: color,
      shape: circle ? BoxShape.circle : BoxShape.rectangle,
      borderRadius: circle ? null : BorderRadius.circular(corner),
      border: Border.all(color: ink, width: stroke),
      boxShadow: shadow <= 0
          ? null
          : [BoxShadow(color: ink, offset: Offset(shadow, shadow))],
    );
  }

  static final ThemeData theme = _build();

  static ThemeData _build() {
    final base = ThemeData(
      brightness: Brightness.light,
      useMaterial3: true,
      fontFamily: sans,
      scaffoldBackgroundColor: background,
      colorScheme: const ColorScheme.light(
        primary: primary,
        onPrimary: ink,
        secondary: blue,
        onSecondary: surface,
        error: accent,
        surface: surface,
        onSurface: ink,
        outline: ink,
      ),
    );

    return base.copyWith(
      splashFactory: NoSplash.splashFactory,
      highlightColor: ink10,
      dividerColor: ink,
      iconTheme: const IconThemeData(color: ink),
      appBarTheme: const AppBarTheme(
        backgroundColor: background,
        foregroundColor: ink,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
        shape: Border(bottom: line),
        titleTextStyle: TextStyle(
          fontFamily: mono,
          fontSize: 15,
          fontWeight: FontWeight.w700,
          letterSpacing: 1,
          color: ink,
        ),
      ),
      bottomSheetTheme: const BottomSheetThemeData(
        backgroundColor: surface,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        shape: sheetShape,
      ),
      dialogTheme: const DialogThemeData(
        backgroundColor: surface,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        shape: boxShape,
        titleTextStyle: TextStyle(
          fontFamily: mono,
          fontSize: 16,
          fontWeight: FontWeight.w700,
          color: ink,
        ),
      ),
      popupMenuTheme: const PopupMenuThemeData(
        color: surface,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        shape: boxShape,
      ),
      navigationBarTheme: const NavigationBarThemeData(
        backgroundColor: surface,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        height: 64,
        indicatorColor: primary,
        indicatorShape: boxShape,
        iconTheme: WidgetStatePropertyAll(IconThemeData(color: ink)),
        labelTextStyle: WidgetStatePropertyAll(label),
      ),
      tabBarTheme: const TabBarThemeData(
        labelColor: ink,
        unselectedLabelColor: ink38,
        indicatorColor: primary,
        dividerColor: Colors.transparent,
        labelStyle: label,
        unselectedLabelStyle: label,
      ),
      sliderTheme: const SliderThemeData(
        trackHeight: 6,
        activeTrackColor: primary,
        inactiveTrackColor: ink12,
        thumbColor: surface,
        overlayColor: Colors.transparent,
        trackShape: RectangularSliderTrackShape(),
        thumbShape: FaderThumbShape(),
        overlayShape: RoundSliderOverlayShape(overlayRadius: 14),
      ),
      switchTheme: SwitchThemeData(
        thumbColor: const WidgetStatePropertyAll(ink),
        trackColor: WidgetStateProperty.resolveWith((states) =>
            states.contains(WidgetState.selected) ? primary : surface),
        trackOutlineColor: const WidgetStatePropertyAll(ink),
        trackOutlineWidth: const WidgetStatePropertyAll(stroke),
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
          borderRadius: BorderRadius.all(Radius.circular(radius)),
          borderSide: line,
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.all(Radius.circular(radius)),
          borderSide: line,
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.all(Radius.circular(radius)),
          borderSide: BorderSide(color: primary, width: 3),
        ),
      ),
      textSelectionTheme: const TextSelectionThemeData(
        cursorColor: primary,
        selectionColor: Color(0x55FF4F00),
        selectionHandleColor: primary,
      ),
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          backgroundColor: primary,
          foregroundColor: ink,
          elevation: 0,
          shape: boxShape,
          textStyle: label,
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: ink,
          side: line,
          shape: const RoundedRectangleBorder(
              borderRadius: BorderRadius.all(Radius.circular(radius))),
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
      snackBarTheme: const SnackBarThemeData(
        backgroundColor: ink,
        contentTextStyle: TextStyle(color: surface, fontFamily: mono),
        behavior: SnackBarBehavior.floating,
        elevation: 0,
      ),
    );
  }
}

class FaderThumbShape extends SliderComponentShape {
  const FaderThumbShape({this.width = 12, this.height = 24});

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
    canvas.drawRect(
        rect.shift(const Offset(2, 2)), Paint()..color = AppTheme.ink);
    canvas.drawRect(
        rect, Paint()..color = sliderTheme.thumbColor ?? AppTheme.surface);
    canvas.drawRect(
        rect,
        Paint()
          ..color = AppTheme.ink
          ..style = PaintingStyle.stroke
          ..strokeWidth = AppTheme.stroke);
    canvas.drawLine(
        Offset(center.dx, rect.top + 5),
        Offset(center.dx, rect.bottom - 5),
        Paint()
          ..color = AppTheme.primary
          ..strokeWidth = 2);
  }
}

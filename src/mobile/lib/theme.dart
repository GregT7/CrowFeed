import 'package:material_ui/material_ui.dart';

/// Colors from the slot machine in `src/machine/slot_game/renderer.py`.
abstract final class Pixel {
  static const ink = Color(0xFF120B07);
  static const background = Color(0xFF0C0806);
  static const woodDark = Color(0xFF1E120C);
  static const wood = Color(0xFF3A2214);
  static const border = Color(0xFF7A5220);
  static const gold = Color(0xFFE8BC40);
  static const goldLight = Color(0xFFFFE68C);
  static const cream = Color(0xFFFFF4D6);
  static const reel = Color(0xFF120E0E);
  static const muted = Color(0xFFC4A470);
  static const red = Color(0xFFE63030);
  static const green = Color(0xFF28C850);
  static const blue = Color(0xFF0096FF);
  static const pink = Color(0xFFFF3C96);
}

const _square = RoundedRectangleBorder();

OutlineInputBorder _field(Color color) => OutlineInputBorder(
  borderRadius: BorderRadius.zero,
  borderSide: BorderSide(color: color, width: 2),
);

ThemeData pixelTheme() {
  const scheme = ColorScheme.dark(
    primary: Pixel.gold,
    onPrimary: Pixel.ink,
    primaryContainer: Pixel.wood,
    onPrimaryContainer: Pixel.cream,
    secondary: Pixel.goldLight,
    onSecondary: Pixel.ink,
    secondaryContainer: Pixel.wood,
    onSecondaryContainer: Pixel.cream,
    surface: Pixel.woodDark,
    onSurface: Pixel.cream,
    onSurfaceVariant: Pixel.muted,
    surfaceContainerLowest: Pixel.background,
    surfaceContainerLow: Pixel.woodDark,
    surfaceContainer: Pixel.woodDark,
    surfaceContainerHigh: Pixel.wood,
    surfaceContainerHighest: Pixel.wood,
    outline: Pixel.border,
    outlineVariant: Pixel.wood,
    error: Color(0xFFFF6B5E),
    onError: Pixel.ink,
  );
  final base = ThemeData(
    colorScheme: scheme,
    fontFamily: 'Jersey10',
    scaffoldBackgroundColor: Pixel.background,
    canvasColor: Pixel.woodDark,
    splashFactory: NoSplash.splashFactory,
  );
  final text = Typography.englishLike2021
      .merge(base.textTheme)
      .apply(
        bodyColor: Pixel.cream,
        displayColor: Pixel.cream,
        fontSizeFactor: 1.3,
      );
  const label = TextStyle(fontFamily: 'Jersey10', fontSize: 20);
  return base.copyWith(
    textTheme: text,
    appBarTheme: const AppBarTheme(
      backgroundColor: Pixel.woodDark,
      foregroundColor: Pixel.cream,
      elevation: 0,
      scrolledUnderElevation: 0,
      centerTitle: true,
      shape: Border(bottom: BorderSide(color: Pixel.gold, width: 4)),
      titleTextStyle: TextStyle(
        fontFamily: 'Jersey10',
        fontSize: 28,
        color: Pixel.cream,
      ),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        backgroundColor: Pixel.gold,
        foregroundColor: Pixel.ink,
        disabledBackgroundColor: Pixel.wood,
        disabledForegroundColor: Pixel.muted,
        shape: const RoundedRectangleBorder(
          side: BorderSide(color: Pixel.ink, width: 2),
        ),
        minimumSize: const Size(64, 46),
        textStyle: label,
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        foregroundColor: Pixel.goldLight,
        side: const BorderSide(color: Pixel.gold, width: 2),
        shape: _square,
        minimumSize: const Size(64, 44),
        textStyle: label,
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        foregroundColor: Pixel.goldLight,
        shape: _square,
        textStyle: label,
      ),
    ),
    iconButtonTheme: IconButtonThemeData(
      style: IconButton.styleFrom(shape: _square),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: Pixel.ink,
      isDense: true,
      contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
      border: _field(Pixel.border),
      enabledBorder: _field(Pixel.border),
      disabledBorder: _field(Pixel.wood),
      focusedBorder: _field(Pixel.goldLight),
      errorBorder: _field(Pixel.red),
      focusedErrorBorder: _field(Pixel.red),
      labelStyle: const TextStyle(color: Pixel.goldLight),
      floatingLabelStyle: const TextStyle(color: Pixel.goldLight),
      hintStyle: const TextStyle(color: Pixel.muted),
      helperStyle: const TextStyle(color: Pixel.muted),
      helperMaxLines: 2,
      errorMaxLines: 3,
    ),
    cardTheme: const CardThemeData(
      color: Pixel.woodDark,
      elevation: 0,
      shape: RoundedRectangleBorder(
        side: BorderSide(color: Pixel.gold, width: 2),
      ),
    ),
    dialogTheme: const DialogThemeData(
      backgroundColor: Pixel.woodDark,
      shape: RoundedRectangleBorder(
        side: BorderSide(color: Pixel.gold, width: 3),
      ),
    ),
    datePickerTheme: const DatePickerThemeData(
      backgroundColor: Pixel.woodDark,
      shape: RoundedRectangleBorder(
        side: BorderSide(color: Pixel.gold, width: 3),
      ),
      dayShape: WidgetStatePropertyAll(_square),
    ),
    timePickerTheme: const TimePickerThemeData(
      backgroundColor: Pixel.woodDark,
      shape: RoundedRectangleBorder(
        side: BorderSide(color: Pixel.gold, width: 3),
      ),
      hourMinuteShape: _square,
      dayPeriodShape: _square,
    ),
    checkboxTheme: CheckboxThemeData(
      shape: _square,
      side: const BorderSide(color: Pixel.gold, width: 2),
      fillColor: WidgetStateProperty.resolveWith(
        (states) =>
            states.contains(WidgetState.selected) ? Pixel.gold : Pixel.ink,
      ),
      checkColor: const WidgetStatePropertyAll(Pixel.ink),
    ),
    sliderTheme: SliderThemeData(
      trackHeight: 8,
      activeTrackColor: Pixel.gold,
      inactiveTrackColor: Pixel.ink,
      thumbColor: Pixel.goldLight,
      overlayShape: const RoundSliderOverlayShape(overlayRadius: 14),
      trackShape: const RectangularSliderTrackShape(),
      thumbShape: const _PixelThumb(),
      tickMarkShape: SliderTickMarkShape.noTickMark,
      valueIndicatorShape: const RectangularSliderValueIndicatorShape(),
    ),
    navigationBarTheme: NavigationBarThemeData(
      backgroundColor: Pixel.woodDark,
      indicatorColor: Pixel.gold,
      indicatorShape: _square,
      height: 68,
      iconTheme: WidgetStateProperty.resolveWith(
        (states) => IconThemeData(
          color: states.contains(WidgetState.selected)
              ? Pixel.ink
              : Pixel.goldLight,
        ),
      ),
      labelTextStyle: WidgetStateProperty.resolveWith(
        (states) => TextStyle(
          fontFamily: 'Jersey10',
          fontSize: 14,
          color: states.contains(WidgetState.selected)
              ? Pixel.goldLight
              : Pixel.muted,
        ),
      ),
    ),
    listTileTheme: const ListTileThemeData(
      textColor: Pixel.cream,
      iconColor: Pixel.gold,
      shape: _square,
    ),
    dividerTheme: const DividerThemeData(color: Pixel.wood, thickness: 2),
    progressIndicatorTheme: const ProgressIndicatorThemeData(
      color: Pixel.gold,
      linearTrackColor: Pixel.wood,
    ),
    tooltipTheme: const TooltipThemeData(
      decoration: BoxDecoration(color: Pixel.cream),
      textStyle: TextStyle(fontFamily: 'Jersey10', color: Pixel.ink),
    ),
  );
}

class _PixelThumb extends SliderComponentShape {
  const _PixelThumb();

  @override
  Size getPreferredSize(bool isEnabled, bool isDiscrete) => const Size(14, 24);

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
    final rect = Rect.fromCenter(center: center, width: 14, height: 24);
    context.canvas.drawRect(rect, Paint()..color = Pixel.ink);
    context.canvas.drawRect(
      rect.deflate(2),
      Paint()
        ..color = Color.lerp(
          Pixel.muted,
          Pixel.goldLight,
          enableAnimation.value,
        )!,
    );
  }
}

/// A wood panel with a gold frame and an optional title.
class PixelPanel extends StatelessWidget {
  const PixelPanel({super.key, this.title, required this.child});

  final String? title;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(bottom: 16),
      decoration: const BoxDecoration(
        color: Pixel.woodDark,
        border: Border.fromBorderSide(BorderSide(color: Pixel.gold, width: 3)),
        boxShadow: [BoxShadow(color: Colors.black, offset: Offset(4, 4))],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (title != null)
            Container(
              color: Pixel.wood,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              child: Text(
                title!,
                style: const TextStyle(color: Pixel.goldLight, fontSize: 22),
              ),
            ),
          Material(
            type: MaterialType.transparency,
            child: Padding(padding: const EdgeInsets.all(12), child: child),
          ),
        ],
      ),
    );
  }
}

/// A framed row for a [ListTile].
class PixelTile extends StatelessWidget {
  const PixelTile({super.key, required this.child, this.border = Pixel.border});

  final Widget child;
  final Color border;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Material(
        color: Pixel.woodDark,
        shape: RoundedRectangleBorder(
          side: BorderSide(color: border, width: 2),
        ),
        child: child,
      ),
    );
  }
}

/// A square on/off button.
class PixelToggle extends StatelessWidget {
  const PixelToggle({
    super.key,
    required this.on,
    required this.onTap,
    required this.child,
    this.color = Pixel.gold,
  });

  final bool on;
  final VoidCallback? onTap;
  final Widget child;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      toggled: on,
      child: GestureDetector(
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
          decoration: BoxDecoration(
            color: on ? Pixel.wood : Pixel.ink,
            border: Border.all(color: on ? color : Pixel.border, width: 2),
          ),
          child: DefaultTextStyle.merge(
            style: TextStyle(color: on ? Pixel.cream : Pixel.muted),
            child: child,
          ),
        ),
      ),
    );
  }
}

/// The small pixel-art icon for a food.
class FoodIcon extends StatelessWidget {
  const FoodIcon(this.food, {super.key, this.size = 40});

  final String food;
  final double size;

  @override
  Widget build(BuildContext context) {
    return Image.asset(
      'assets/foods/$food.png',
      width: size,
      height: size,
      filterQuality: FilterQuality.none,
      isAntiAlias: false,
      excludeFromSemantics: true,
    );
  }
}

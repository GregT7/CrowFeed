import 'package:material_ui/material_ui.dart';

import 'pixel_icon.dart';

export 'pixel_icon.dart';

/// Colors from the slot machine in `src/machine/slot_game/renderer.py`.
abstract final class Pixel {
  static const ink = Color(0xFF120B07);
  static const background = Color(0xFF1C0E0A);
  static const woodDark = Color(0xFF2A160B);
  static const wood = Color(0xFF522C14);
  static const plank = Color(0xFF341C0E);
  static const plankLight = Color(0xFF402312);
  static const plankShade = Color(0xFF2E180C);
  static const grain = Color(0xFF2D180C);
  static const border = Color(0xFF9A6A2C);
  static const gold = Color(0xFFE8BC40);
  static const goldDark = Color(0xFFC48C20);
  static const goldLight = Color(0xFFFFE68C);
  static const cream = Color(0xFFFFF4D6);
  static const reel = Color(0xFF120E0E);
  static const muted = Color(0xFFD2B482);
  static const red = Color(0xFFE63030);
  static const green = Color(0xFF28C850);
  static const blue = Color(0xFF0096FF);
  static const pink = Color(0xFFFF3C96);
  static const orange = Color(0xFFFF8200);
  static const purple = Color(0xFF9650FF);
  static const teal = Color(0xFF1EC8B4);

  /// The slot machine's win-line colors.
  static const accents = [gold, blue, pink, green, orange, purple, teal];

  /// A stable accent color for [name].
  static Color accentFor(String name) {
    var hash = 0;
    for (final unit in name.codeUnits) {
      hash = (hash * 31 + unit) & 0x7fffffff;
    }
    return accents[hash % accents.length];
  }
}

const pixelFont = 'Jersey10';

const _square = RoundedRectangleBorder();

TextStyle _font(double size, Color color) =>
    TextStyle(fontFamily: pixelFont, fontSize: size, color: color);

Paint _paint(Color color) => Paint()
  ..color = color
  ..isAntiAlias = false;

/// Paints the slot machine's wooden planks into [rect].
void paintPlanks(Canvas canvas, Rect rect, {double shade = 0}) {
  Color tone(Color c) => shade == 0 ? c : Color.lerp(c, Pixel.ink, shade)!;
  const block = 3.0;
  const plank = 12 * block;
  canvas.save();
  canvas.clipRect(rect);
  canvas.drawRect(rect, _paint(tone(Pixel.plank)));
  final light = _paint(tone(Pixel.plankLight));
  final dark = _paint(tone(Pixel.plankShade));
  final grain = _paint(tone(Pixel.grain));
  final joint = _paint(tone(Pixel.woodDark));
  var row = 0;
  for (var y = rect.top; y < rect.bottom; y += plank, row++) {
    canvas.drawRect(Rect.fromLTWH(rect.left, y, rect.width, block), light);
    canvas.drawRect(
      Rect.fromLTWH(rect.left, y + plank - 2 * block, rect.width, block),
      dark,
    );
    canvas.drawRect(
      Rect.fromLTWH(rect.left, y + plank - block, rect.width, block),
      joint,
    );
    for (
      var x = rect.left + (row * 11 % 24) * block;
      x < rect.right;
      x += 24 * block
    ) {
      canvas.drawRect(
        Rect.fromLTWH(x, y + (4 + row % 3) * block, 8 * block, block),
        grain,
      );
    }
    for (
      var x = rect.left + (row * 23 % 64) * block;
      x < rect.right;
      x += 64 * block
    ) {
      canvas.drawRect(Rect.fromLTWH(x, y, block, plank), joint);
    }
  }
  canvas.restore();
}

/// Paints a beveled pixel frame around [rect].
void paintFrame(
  Canvas canvas,
  Rect rect,
  Color color, {
  double width = 4,
  bool rivets = false,
}) {
  final light = Color.lerp(color, Colors.white, 0.45)!;
  final dark = Color.lerp(color, Colors.black, 0.3)!;
  final half = width / 2;
  canvas.drawRect(
    Rect.fromLTWH(rect.left, rect.top, rect.width, width),
    _paint(color),
  );
  canvas.drawRect(
    Rect.fromLTWH(rect.left, rect.bottom - width, rect.width, width),
    _paint(color),
  );
  canvas.drawRect(
    Rect.fromLTWH(rect.left, rect.top, width, rect.height),
    _paint(color),
  );
  canvas.drawRect(
    Rect.fromLTWH(rect.right - width, rect.top, width, rect.height),
    _paint(color),
  );
  canvas.drawRect(
    Rect.fromLTWH(rect.left, rect.top, rect.width, half),
    _paint(light),
  );
  canvas.drawRect(
    Rect.fromLTWH(rect.left, rect.bottom - half, rect.width, half),
    _paint(dark),
  );
  if (rivets && rect.width > 60 && rect.height > 40) {
    const size = 6.0;
    final inset = width + 3;
    for (final corner in [
      Offset(rect.left + inset, rect.top + inset),
      Offset(rect.right - inset - size, rect.top + inset),
      Offset(rect.left + inset, rect.bottom - inset - size),
      Offset(rect.right - inset - size, rect.bottom - inset - size),
    ]) {
      canvas.drawRect(corner & const Size(size, size), _paint(Pixel.ink));
      canvas.drawRect(corner & const Size(4, 4), _paint(color));
    }
  }
}

/// A wooden board with a pixel frame.
class WoodDecoration extends Decoration {
  const WoodDecoration({
    this.frame = Pixel.gold,
    this.width = 4,
    this.shade = 0,
    this.rivets = false,
    this.shadow = false,
  });

  final Color? frame;
  final double width;
  final double shade;
  final bool rivets;
  final bool shadow;

  @override
  EdgeInsetsGeometry get padding =>
      frame == null ? EdgeInsets.zero : EdgeInsets.all(width);

  @override
  BoxPainter createBoxPainter([VoidCallback? onChanged]) => _WoodPainter(this);
}

class _WoodPainter extends BoxPainter {
  _WoodPainter(this.d);

  final WoodDecoration d;

  @override
  void paint(Canvas canvas, Offset offset, ImageConfiguration configuration) {
    final rect = offset & configuration.size!;
    if (d.shadow) {
      canvas.drawRect(rect.shift(const Offset(4, 4)), _paint(Colors.black54));
    }
    paintPlanks(canvas, rect, shade: d.shade);
    if (d.frame != null) {
      paintFrame(canvas, rect, d.frame!, width: d.width, rivets: d.rivets);
    }
  }
}

/// The wooden wall behind every page.
class WoodBackground extends StatelessWidget {
  const WoodBackground({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: const WoodDecoration(frame: null, shade: 0.35),
      child: child,
    );
  }
}

/// Wooden planks for an [AppBar]'s `flexibleSpace`.
class WoodBar extends StatelessWidget {
  const WoodBar({super.key});

  @override
  Widget build(BuildContext context) {
    return const SizedBox.expand(
      child: DecoratedBox(
        decoration: WoodDecoration(frame: null),
        child: DecoratedBox(
          decoration: BoxDecoration(
            border: Border(bottom: BorderSide(color: Pixel.gold, width: 4)),
          ),
        ),
      ),
    );
  }
}

class _WoodTransitions extends PageTransitionsBuilder {
  const _WoodTransitions(this.inner);

  final PageTransitionsBuilder inner;

  @override
  DelegatedTransitionBuilder? get delegatedTransition =>
      inner.delegatedTransition;

  @override
  Duration get transitionDuration => inner.transitionDuration;

  @override
  Duration get reverseTransitionDuration => inner.reverseTransitionDuration;

  @override
  Widget buildTransitions<T>(
    PageRoute<T> route,
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
    return inner.buildTransitions(
      route,
      context,
      animation,
      secondaryAnimation,
      WoodBackground(child: child),
    );
  }
}

/// A beveled square border for buttons and cards.
class PixelBorder extends OutlinedBorder {
  const PixelBorder({
    super.side = const BorderSide(color: Pixel.ink, width: 2),
  });

  @override
  EdgeInsetsGeometry get dimensions => EdgeInsets.all(side.width);

  @override
  Path getInnerPath(Rect rect, {TextDirection? textDirection}) =>
      Path()..addRect(rect.deflate(side.width));

  @override
  Path getOuterPath(Rect rect, {TextDirection? textDirection}) =>
      Path()..addRect(rect);

  @override
  PixelBorder copyWith({BorderSide? side}) =>
      PixelBorder(side: side ?? this.side);

  @override
  PixelBorder scale(double t) => PixelBorder(side: side.scale(t));

  @override
  void paint(Canvas canvas, Rect rect, {TextDirection? textDirection}) {
    if (side.style == BorderStyle.none || side.width <= 0) return;
    final w = side.width;
    final inner = rect.deflate(w);
    canvas.drawRect(
      Rect.fromLTWH(inner.left, inner.top, inner.width, 2),
      _paint(Colors.white.withValues(alpha: 0.35)),
    );
    canvas.drawRect(
      Rect.fromLTWH(inner.left, inner.bottom - 3, inner.width, 3),
      _paint(Colors.black.withValues(alpha: 0.3)),
    );
    final p = _paint(side.color);
    canvas.drawRect(Rect.fromLTWH(rect.left, rect.top, rect.width, w), p);
    canvas.drawRect(
      Rect.fromLTWH(rect.left, rect.bottom - w, rect.width, w),
      p,
    );
    canvas.drawRect(Rect.fromLTWH(rect.left, rect.top, w, rect.height), p);
    canvas.drawRect(Rect.fromLTWH(rect.right - w, rect.top, w, rect.height), p);
  }

  @override
  bool operator ==(Object other) => other is PixelBorder && other.side == side;

  @override
  int get hashCode => side.hashCode;
}

/// A sunken wooden input field with a pixel frame.
class PixelInputBorder extends InputBorder {
  const PixelInputBorder({
    super.borderSide = const BorderSide(color: Pixel.border, width: 3),
  });

  @override
  bool get isOutline => true;

  @override
  EdgeInsetsGeometry get dimensions => EdgeInsets.all(borderSide.width);

  @override
  PixelInputBorder copyWith({BorderSide? borderSide}) =>
      PixelInputBorder(borderSide: borderSide ?? this.borderSide);

  @override
  PixelInputBorder scale(double t) =>
      PixelInputBorder(borderSide: borderSide.scale(t));

  @override
  ShapeBorder? lerpFrom(ShapeBorder? a, double t) {
    if (a is PixelInputBorder) {
      return PixelInputBorder(
        borderSide: BorderSide.lerp(a.borderSide, borderSide, t),
      );
    }
    return super.lerpFrom(a, t);
  }

  @override
  ShapeBorder? lerpTo(ShapeBorder? b, double t) {
    if (b is PixelInputBorder) {
      return PixelInputBorder(
        borderSide: BorderSide.lerp(borderSide, b.borderSide, t),
      );
    }
    return super.lerpTo(b, t);
  }

  @override
  Path getInnerPath(Rect rect, {TextDirection? textDirection}) =>
      Path()..addRect(rect.deflate(borderSide.width));

  @override
  Path getOuterPath(Rect rect, {TextDirection? textDirection}) =>
      Path()..addRect(rect);

  @override
  bool get preferPaintInterior => true;

  @override
  void paintInterior(
    Canvas canvas,
    Rect rect,
    Paint paint, {
    TextDirection? textDirection,
  }) {
    canvas.drawRect(rect, paint);
    final grain = _paint(Color.lerp(paint.color, Pixel.wood, 0.35)!);
    canvas.save();
    canvas.clipRect(rect);
    var row = 0;
    for (var y = rect.top + 8; y < rect.bottom; y += 12, row++) {
      for (var x = rect.left + (row * 17 % 40); x < rect.right; x += 64) {
        canvas.drawRect(Rect.fromLTWH(x, y, 18, 2), grain);
      }
    }
    canvas.drawRect(
      Rect.fromLTWH(rect.left, rect.top, rect.width, 6),
      _paint(Colors.black.withValues(alpha: 0.4)),
    );
    canvas.restore();
  }

  @override
  void paint(
    Canvas canvas,
    Rect rect, {
    double? gapStart,
    double gapExtent = 0.0,
    double gapPercentage = 0.0,
    TextDirection? textDirection,
  }) {
    final w = borderSide.width;
    final color = borderSide.color;
    final p = _paint(color);
    final light = _paint(Color.lerp(color, Colors.white, 0.4)!);
    final dark = _paint(Color.lerp(color, Colors.black, 0.35)!);
    void top(double from, double to) {
      if (to <= from) return;
      canvas.drawRect(Rect.fromLTRB(from, rect.top, to, rect.top + w), p);
      canvas.drawRect(Rect.fromLTRB(from, rect.top, to, rect.top + 1), light);
    }

    if (gapStart == null || gapExtent <= 0 || gapPercentage == 0) {
      top(rect.left, rect.right);
    } else {
      final extent = gapExtent * gapPercentage + 8;
      final start = rect.left + gapStart - 4;
      top(rect.left, start);
      top(start + extent, rect.right);
    }
    canvas.drawRect(
      Rect.fromLTWH(rect.left, rect.bottom - w, rect.width, w),
      p,
    );
    canvas.drawRect(
      Rect.fromLTWH(rect.left, rect.bottom - 1, rect.width, 1),
      dark,
    );
    canvas.drawRect(Rect.fromLTWH(rect.left, rect.top, w, rect.height), p);
    canvas.drawRect(Rect.fromLTWH(rect.right - w, rect.top, w, rect.height), p);
  }

  @override
  bool operator ==(Object other) =>
      other is PixelInputBorder && other.borderSide == borderSide;

  @override
  int get hashCode => borderSide.hashCode;
}

PixelInputBorder _field(Color color) =>
    PixelInputBorder(borderSide: BorderSide(color: color, width: 3));

ThemeData pixelTheme() {
  const scheme = ColorScheme.dark(
    primary: Pixel.gold,
    onPrimary: Pixel.ink,
    primaryContainer: Pixel.wood,
    onPrimaryContainer: Pixel.cream,
    secondary: Pixel.teal,
    onSecondary: Pixel.ink,
    secondaryContainer: Pixel.wood,
    onSecondaryContainer: Pixel.cream,
    tertiary: Pixel.pink,
    onTertiary: Pixel.ink,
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
    fontFamily: pixelFont,
    scaffoldBackgroundColor: Colors.transparent,
    canvasColor: Pixel.woodDark,
    splashFactory: NoSplash.splashFactory,
    highlightColor: Pixel.gold.withValues(alpha: 0.15),
  );
  final text = Typography.englishLike2021
      .merge(base.textTheme)
      .apply(
        fontFamily: pixelFont,
        bodyColor: Pixel.cream,
        displayColor: Pixel.cream,
        fontSizeFactor: 1.3,
      );
  const label = TextStyle(fontFamily: pixelFont, fontSize: 20);
  const defaults = PageTransitionsTheme();
  return base.copyWith(
    textTheme: text,
    primaryTextTheme: text,
    pageTransitionsTheme: PageTransitionsTheme(
      builders: {
        for (final platform in TargetPlatform.values)
          platform: _WoodTransitions(
            defaults.builders[platform] ?? const ZoomPageTransitionsBuilder(),
          ),
      },
    ),
    actionIconTheme: ActionIconThemeData(
      backButtonIconBuilder: (_) => const PixelIcon(Icons.arrow_back),
      closeButtonIconBuilder: (_) => const PixelIcon(Icons.close),
    ),
    iconTheme: const IconThemeData(color: Pixel.goldLight),
    appBarTheme: const AppBarTheme(
      backgroundColor: Pixel.wood,
      foregroundColor: Pixel.cream,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      scrolledUnderElevation: 0,
      centerTitle: true,
      shape: Border(bottom: BorderSide(color: Pixel.gold, width: 4)),
      iconTheme: IconThemeData(color: Pixel.goldLight),
      actionsIconTheme: IconThemeData(color: Pixel.goldLight),
      titleTextStyle: TextStyle(
        fontFamily: pixelFont,
        fontSize: 30,
        color: Pixel.goldLight,
        shadows: [Shadow(color: Pixel.ink, offset: Offset(2, 2))],
      ),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        backgroundColor: Pixel.gold,
        foregroundColor: Pixel.ink,
        disabledBackgroundColor: Pixel.wood,
        disabledForegroundColor: Pixel.muted.withValues(alpha: 0.6),
        shape: const PixelBorder(),
        side: const BorderSide(color: Pixel.ink, width: 2),
        minimumSize: const Size(64, 46),
        textStyle: label,
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        backgroundColor: Pixel.woodDark,
        foregroundColor: Pixel.cream,
        side: const BorderSide(color: Pixel.teal, width: 3),
        shape: const PixelBorder(),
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
    textSelectionTheme: TextSelectionThemeData(
      cursorColor: Pixel.goldLight,
      selectionColor: Pixel.blue.withValues(alpha: 0.4),
      selectionHandleColor: Pixel.gold,
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: Pixel.woodDark,
      isDense: true,
      contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
      border: _field(Pixel.border),
      enabledBorder: _field(Pixel.border),
      disabledBorder: _field(Pixel.wood),
      focusedBorder: _field(Pixel.teal),
      errorBorder: _field(Pixel.red),
      focusedErrorBorder: _field(Pixel.red),
      prefixIconColor: Pixel.goldLight,
      suffixIconColor: Pixel.goldLight,
      labelStyle: _font(18, Pixel.goldLight),
      floatingLabelStyle: _font(18, Pixel.goldLight),
      hintStyle: _font(18, Pixel.muted),
      helperStyle: _font(15, Pixel.muted),
      errorStyle: _font(15, const Color(0xFFFF8A7E)),
      suffixStyle: _font(18, Pixel.muted),
      prefixStyle: _font(18, Pixel.muted),
      helperMaxLines: 2,
      errorMaxLines: 3,
    ),
    cardTheme: const CardThemeData(
      color: Pixel.plank,
      elevation: 0,
      shape: PixelBorder(side: BorderSide(color: Pixel.gold, width: 3)),
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: Pixel.plank,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      shape: const PixelBorder(side: BorderSide(color: Pixel.gold, width: 4)),
      titleTextStyle: _font(26, Pixel.goldLight),
      contentTextStyle: _font(18, Pixel.cream),
    ),
    bottomSheetTheme: const BottomSheetThemeData(
      backgroundColor: Pixel.plank,
      shape: PixelBorder(side: BorderSide(color: Pixel.gold, width: 3)),
    ),
    snackBarTheme: SnackBarThemeData(
      backgroundColor: Pixel.wood,
      contentTextStyle: _font(18, Pixel.cream),
      shape: const PixelBorder(side: BorderSide(color: Pixel.gold, width: 3)),
    ),
    popupMenuTheme: PopupMenuThemeData(
      color: Pixel.woodDark,
      shape: const PixelBorder(side: BorderSide(color: Pixel.gold, width: 3)),
      textStyle: _font(18, Pixel.cream),
    ),
    dropdownMenuTheme: DropdownMenuThemeData(
      textStyle: _font(18, Pixel.cream),
      menuStyle: MenuStyle(
        backgroundColor: const WidgetStatePropertyAll(Pixel.woodDark),
        shape: const WidgetStatePropertyAll(
          PixelBorder(side: BorderSide(color: Pixel.gold, width: 3)),
        ),
      ),
    ),
    datePickerTheme: DatePickerThemeData(
      backgroundColor: Pixel.plank,
      headerBackgroundColor: Pixel.wood,
      headerForegroundColor: Pixel.goldLight,
      shape: const PixelBorder(side: BorderSide(color: Pixel.gold, width: 4)),
      dayShape: const WidgetStatePropertyAll(_square),
      yearShape: const WidgetStatePropertyAll(_square),
      rangePickerShape: const PixelBorder(
        side: BorderSide(color: Pixel.gold, width: 4),
      ),
      headerHeadlineStyle: _font(30, Pixel.goldLight),
      headerHelpStyle: _font(16, Pixel.cream),
      weekdayStyle: _font(16, Pixel.muted),
      dayStyle: _font(17, Pixel.cream),
      yearStyle: _font(17, Pixel.cream),
    ),
    timePickerTheme: TimePickerThemeData(
      backgroundColor: Pixel.plank,
      shape: const PixelBorder(side: BorderSide(color: Pixel.gold, width: 4)),
      hourMinuteShape: _square,
      dayPeriodShape: _square,
      dialBackgroundColor: Pixel.ink,
      dialHandColor: Pixel.orange,
      helpTextStyle: _font(16, Pixel.goldLight),
      hourMinuteTextStyle: _font(48, Pixel.cream),
      dayPeriodTextStyle: _font(18, Pixel.cream),
      dialTextStyle: _font(18, Pixel.cream),
    ),
    checkboxTheme: CheckboxThemeData(
      shape: _square,
      side: const BorderSide(color: Pixel.gold, width: 2),
      fillColor: WidgetStateProperty.resolveWith(
        (states) =>
            states.contains(WidgetState.selected) ? Pixel.green : Pixel.ink,
      ),
      checkColor: const WidgetStatePropertyAll(Pixel.ink),
    ),
    sliderTheme: SliderThemeData(
      trackHeight: 8,
      activeTrackColor: Pixel.orange,
      inactiveTrackColor: Pixel.ink,
      thumbColor: Pixel.goldLight,
      overlayShape: const RoundSliderOverlayShape(overlayRadius: 14),
      trackShape: const RectangularSliderTrackShape(),
      thumbShape: const _PixelThumb(),
      tickMarkShape: SliderTickMarkShape.noTickMark,
      valueIndicatorShape: const RectangularSliderValueIndicatorShape(),
      valueIndicatorTextStyle: _font(16, Pixel.ink),
    ),
    navigationBarTheme: NavigationBarThemeData(
      backgroundColor: Colors.transparent,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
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
          fontFamily: pixelFont,
          fontSize: 14,
          color: states.contains(WidgetState.selected)
              ? Pixel.goldLight
              : Pixel.muted,
        ),
      ),
    ),
    listTileTheme: ListTileThemeData(
      textColor: Pixel.cream,
      iconColor: Pixel.gold,
      shape: _square,
      titleTextStyle: _font(20, Pixel.cream),
      subtitleTextStyle: _font(16, Pixel.muted),
      leadingAndTrailingTextStyle: _font(16, Pixel.muted),
    ),
    dividerTheme: const DividerThemeData(color: Pixel.wood, thickness: 2),
    progressIndicatorTheme: const ProgressIndicatorThemeData(
      color: Pixel.orange,
      linearTrackColor: Pixel.ink,
      borderRadius: BorderRadius.zero,
      strokeCap: StrokeCap.square,
    ),
    tooltipTheme: TooltipThemeData(
      decoration: const BoxDecoration(color: Pixel.cream),
      textStyle: _font(16, Pixel.ink),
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
    context.canvas.drawRect(rect, _paint(Pixel.ink));
    context.canvas.drawRect(
      rect.deflate(2),
      _paint(
        Color.lerp(
          Pixel.muted,
          sliderTheme.thumbColor ?? Pixel.goldLight,
          enableAnimation.value,
        )!,
      ),
    );
  }
}

/// A wood panel with a pixel frame and an optional title.
class PixelPanel extends StatelessWidget {
  const PixelPanel({super.key, this.title, this.accent, required this.child});

  final String? title;

  /// Frame and title color. Defaults to a color picked from [title].
  final Color? accent;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final color =
        accent ?? (title == null ? Pixel.gold : Pixel.accentFor(title!));
    return Container(
      margin: const EdgeInsets.only(bottom: 16),
      decoration: WoodDecoration(
        frame: color,
        shade: 0.15,
        rivets: title == null,
        shadow: true,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (title != null)
            Container(
              decoration: BoxDecoration(
                color: Color.lerp(color, Pixel.ink, 0.6),
                border: Border(bottom: BorderSide(color: color, width: 3)),
              ),
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              child: Text(
                title!,
                style: TextStyle(
                  fontFamily: pixelFont,
                  color: Color.lerp(color, Colors.white, 0.55),
                  fontSize: 23,
                  shadows: const [
                    Shadow(color: Pixel.ink, offset: Offset(2, 2)),
                  ],
                ),
              ),
            ),
          Material(
            type: MaterialType.transparency,
            color: Pixel.woodDark,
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
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      decoration: WoodDecoration(frame: border, width: 3, shade: 0.35),
      child: Material(color: Pixel.woodDark, child: child),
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
            color: on ? Color.lerp(color, Pixel.ink, 0.65) : Pixel.ink,
            border: Border.all(color: on ? color : Pixel.border, width: 3),
          ),
          child: DefaultTextStyle.merge(
            style: TextStyle(
              fontFamily: pixelFont,
              color: on ? Pixel.cream : Pixel.muted,
            ),
            child: child,
          ),
        ),
      ),
    );
  }
}

/// A wooden popup with a title, content, and buttons.
class PixelDialog extends StatelessWidget {
  const PixelDialog({
    super.key,
    required this.title,
    required this.content,
    this.actions = const [],
    this.accent = Pixel.gold,
  });

  final Widget title;
  final Widget content;
  final List<Widget> actions;
  final Color accent;

  @override
  Widget build(BuildContext context) {
    return Dialog(
      backgroundColor: Colors.transparent,
      elevation: 0,
      shape: _square,
      insetPadding: const EdgeInsets.all(24),
      child: Container(
        constraints: const BoxConstraints(maxWidth: 420),
        decoration: WoodDecoration(
          frame: accent,
          width: 5,
          shade: 0.1,
          rivets: true,
          shadow: true,
        ),
        padding: const EdgeInsets.all(18),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              DefaultTextStyle.merge(
                style: _font(26, Color.lerp(accent, Colors.white, 0.5)!),
                child: title,
              ),
              const SizedBox(height: 12),
              DefaultTextStyle.merge(
                style: _font(19, Pixel.cream),
                child: content,
              ),
              if (actions.isNotEmpty) ...[
                const SizedBox(height: 18),
                Wrap(
                  alignment: WrapAlignment.end,
                  spacing: 10,
                  runSpacing: 8,
                  children: actions,
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// The pixel-art icon for a food.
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
      fit: BoxFit.contain,
      filterQuality: FilterQuality.medium,
      excludeFromSemantics: true,
    );
  }
}

import 'package:material_ui/material_ui.dart';

import 'pixel_icon.dart';

export 'pixel_dropdown.dart';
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
  static const muted = Color(0xFFB4C4E8);
  static const red = Color(0xFFE63030);
  static const green = Color(0xFF28C850);
  static const blue = Color(0xFF0096FF);
  static const pink = Color(0xFFFF3C96);
  static const orange = Color(0xFFFF8200);
  static const purple = Color(0xFF9650FF);
  static const teal = Color(0xFF1EC8B4);

  /// Deep blue fills and edges shared by every container.
  static const panel = Color(0xFF1C2E6B);
  static const panelAlt = Color(0xFF243A82);
  static const field = Color(0xFF111C47);
  static const bar = Color(0xFF152257);
  static const edge = Color(0xFF4F6BC4);
  static const edgeLight = Color(0xFF8FA8F5);
  static const selected = Color(0xFF3B57B8);
  static const failFill = Color(0xFF6B1C3A);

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

/// A solid filled box with a chunky beveled pixel edge and a hard shadow.
///
/// Every container in the app uses this. Wood stays behind the page.
class PixelFill extends Decoration {
  const PixelFill({
    this.fill = Pixel.panel,
    this.frame = Pixel.edge,
    this.width = 3,
    this.shadow = false,
    this.sunken = false,
  });

  /// A fill tinted toward [color] that still carries light text.
  ///
  /// Gold and orange turn brown when mixed with blue, so they use a
  /// brighter blue fill and keep their own color for the frame.
  static Color tint(Color color, [double amount = 0.35]) {
    final hue = HSVColor.fromColor(color).hue;
    if (hue >= 15 && hue <= 70) {
      return Color.lerp(Pixel.panel, const Color(0xFF5A6CF0), amount * 1.3)!;
    }
    return Color.lerp(Pixel.panel, color, amount)!;
  }

  final Color fill;
  final Color frame;
  final double width;
  final bool shadow;
  final bool sunken;

  @override
  EdgeInsetsGeometry get padding => EdgeInsets.all(width);

  @override
  BoxPainter createBoxPainter([VoidCallback? onChanged]) => _FillPainter(this);
}

class _FillPainter extends BoxPainter {
  _FillPainter(this.d);

  final PixelFill d;

  @override
  void paint(Canvas canvas, Offset offset, ImageConfiguration configuration) {
    final rect = offset & configuration.size!;
    if (d.shadow) {
      canvas.drawRect(rect.shift(const Offset(4, 4)), _paint(Colors.black54));
    }
    canvas.drawRect(rect, _paint(d.fill));
    final w = d.width;
    if (w <= 0) return;
    final inner = rect.deflate(w);
    final light = Color.lerp(d.fill, Colors.white, 0.16)!;
    final dark = Color.lerp(d.fill, Colors.black, 0.35)!;
    final top = _paint(d.sunken ? dark : light);
    final bottom = _paint(d.sunken ? light : dark);
    canvas.drawRect(Rect.fromLTWH(inner.left, inner.top, inner.width, 3), top);
    canvas.drawRect(Rect.fromLTWH(inner.left, inner.top, 3, inner.height), top);
    canvas.drawRect(
      Rect.fromLTWH(inner.left, inner.bottom - 3, inner.width, 3),
      bottom,
    );
    canvas.drawRect(
      Rect.fromLTWH(inner.right - 3, inner.top, 3, inner.height),
      bottom,
    );
    paintFrame(canvas, rect, d.frame, width: w);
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

/// A filled header for an [AppBar]'s `flexibleSpace`.
class PixelBar extends StatelessWidget {
  const PixelBar({super.key});

  @override
  Widget build(BuildContext context) {
    return const SizedBox.expand(
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: Pixel.bar,
          border: Border(bottom: BorderSide(color: Pixel.edgeLight, width: 4)),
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

/// A sunken filled input field with a pixel frame.
class PixelInputBorder extends InputBorder {
  const PixelInputBorder({
    super.borderSide = const BorderSide(color: Pixel.edgeLight, width: 3),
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
    canvas.save();
    canvas.clipRect(rect);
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
    primaryContainer: Pixel.selected,
    onPrimaryContainer: Pixel.cream,
    secondary: Pixel.teal,
    onSecondary: Pixel.ink,
    secondaryContainer: Pixel.selected,
    onSecondaryContainer: Pixel.cream,
    tertiary: Pixel.pink,
    onTertiary: Pixel.ink,
    surface: Pixel.panel,
    onSurface: Pixel.cream,
    onSurfaceVariant: Pixel.muted,
    surfaceContainerLowest: Pixel.field,
    surfaceContainerLow: Pixel.panel,
    surfaceContainer: Pixel.panel,
    surfaceContainerHigh: Pixel.edge,
    surfaceContainerHighest: Pixel.edge,
    outline: Pixel.edgeLight,
    outlineVariant: Pixel.edge,
    error: Color(0xFFFF6B5E),
    onError: Pixel.ink,
  );
  final base = ThemeData(
    colorScheme: scheme,
    fontFamily: pixelFont,
    scaffoldBackgroundColor: Colors.transparent,
    canvasColor: Pixel.panel,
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
      backgroundColor: Pixel.bar,
      foregroundColor: Pixel.cream,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      scrolledUnderElevation: 0,
      centerTitle: true,
      shape: Border(bottom: BorderSide(color: Pixel.edgeLight, width: 4)),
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
        disabledBackgroundColor: Pixel.panelAlt,
        disabledForegroundColor: Pixel.muted.withValues(alpha: 0.6),
        shape: const PixelBorder(),
        side: const BorderSide(color: Pixel.ink, width: 2),
        minimumSize: const Size(64, 46),
        textStyle: label,
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        backgroundColor: Pixel.selected,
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
      fillColor: Pixel.field,
      isDense: true,
      contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
      border: _field(Pixel.edgeLight),
      enabledBorder: _field(Pixel.edgeLight),
      disabledBorder: _field(Pixel.edge),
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
      color: Pixel.panel,
      elevation: 0,
      shape: PixelBorder(side: BorderSide(color: Pixel.edgeLight, width: 3)),
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: Pixel.panel,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      shape: const PixelBorder(
        side: BorderSide(color: Pixel.edgeLight, width: 4),
      ),
      titleTextStyle: _font(26, Pixel.goldLight),
      contentTextStyle: _font(18, Pixel.cream),
    ),
    bottomSheetTheme: const BottomSheetThemeData(
      backgroundColor: Pixel.panel,
      shape: PixelBorder(side: BorderSide(color: Pixel.edgeLight, width: 3)),
    ),
    snackBarTheme: SnackBarThemeData(
      backgroundColor: Pixel.selected,
      contentTextStyle: _font(18, Pixel.cream),
      shape: const PixelBorder(
        side: BorderSide(color: Pixel.edgeLight, width: 3),
      ),
    ),
    popupMenuTheme: PopupMenuThemeData(
      color: Pixel.panel,
      shape: const PixelBorder(
        side: BorderSide(color: Pixel.edgeLight, width: 3),
      ),
      textStyle: _font(18, Pixel.cream),
    ),
    dropdownMenuTheme: DropdownMenuThemeData(
      textStyle: _font(18, Pixel.cream),
      menuStyle: MenuStyle(
        backgroundColor: const WidgetStatePropertyAll(Pixel.panel),
        shape: const WidgetStatePropertyAll(
          PixelBorder(side: BorderSide(color: Pixel.edgeLight, width: 3)),
        ),
      ),
    ),
    datePickerTheme: DatePickerThemeData(
      backgroundColor: Pixel.panel,
      headerBackgroundColor: Pixel.edge,
      headerForegroundColor: Pixel.goldLight,
      shape: const PixelBorder(
        side: BorderSide(color: Pixel.edgeLight, width: 4),
      ),
      dayShape: const WidgetStatePropertyAll(_square),
      yearShape: const WidgetStatePropertyAll(_square),
      rangePickerShape: const PixelBorder(
        side: BorderSide(color: Pixel.edgeLight, width: 4),
      ),
      headerHeadlineStyle: _font(30, Pixel.goldLight),
      headerHelpStyle: _font(16, Pixel.cream),
      weekdayStyle: _font(16, Pixel.muted),
      dayStyle: _font(17, Pixel.cream),
      yearStyle: _font(17, Pixel.cream),
    ),
    timePickerTheme: TimePickerThemeData(
      backgroundColor: Pixel.panel,
      shape: const PixelBorder(
        side: BorderSide(color: Pixel.edgeLight, width: 4),
      ),
      hourMinuteShape: _square,
      dayPeriodShape: _square,
      dialBackgroundColor: Pixel.field,
      dialHandColor: Pixel.orange,
      helpTextStyle: _font(16, Pixel.goldLight),
      hourMinuteTextStyle: _font(48, Pixel.cream),
      dayPeriodTextStyle: _font(18, Pixel.cream),
      dialTextStyle: _font(18, Pixel.cream),
    ),
    checkboxTheme: CheckboxThemeData(
      shape: _square,
      side: const BorderSide(color: Pixel.edgeLight, width: 2),
      fillColor: WidgetStateProperty.resolveWith(
        (states) =>
            states.contains(WidgetState.selected) ? Pixel.green : Pixel.field,
      ),
      checkColor: const WidgetStatePropertyAll(Pixel.ink),
    ),
    sliderTheme: SliderThemeData(
      trackHeight: 8,
      activeTrackColor: Pixel.orange,
      inactiveTrackColor: Pixel.field,
      thumbColor: Pixel.goldLight,
      overlayShape: const RoundSliderOverlayShape(overlayRadius: 14),
      trackShape: const RectangularSliderTrackShape(),
      thumbShape: const _PixelThumb(),
      tickMarkShape: SliderTickMarkShape.noTickMark,
      valueIndicatorShape: const RectangularSliderValueIndicatorShape(),
      valueIndicatorTextStyle: _font(16, Pixel.ink),
    ),
    switchTheme: SwitchThemeData(
      thumbColor: WidgetStateProperty.resolveWith(
        (states) =>
            states.contains(WidgetState.selected) ? Pixel.cream : Pixel.muted,
      ),
      trackColor: WidgetStateProperty.resolveWith(
        (states) =>
            states.contains(WidgetState.selected) ? Pixel.teal : Pixel.field,
      ),
      trackOutlineColor: const WidgetStatePropertyAll(Pixel.edgeLight),
    ),
    listTileTheme: ListTileThemeData(
      textColor: Pixel.cream,
      iconColor: Pixel.gold,
      shape: _square,
      titleTextStyle: _font(20, Pixel.cream),
      subtitleTextStyle: _font(16, Pixel.muted),
      leadingAndTrailingTextStyle: _font(16, Pixel.muted),
    ),
    dividerTheme: const DividerThemeData(color: Pixel.edge, thickness: 2),
    progressIndicatorTheme: const ProgressIndicatorThemeData(
      color: Pixel.orange,
      linearTrackColor: Pixel.field,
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

/// A filled panel with a pixel frame and an optional title.
class PixelPanel extends StatelessWidget {
  const PixelPanel({
    super.key,
    this.title,
    this.accent,
    this.fill = Pixel.panel,
    this.icon,
    required this.child,
  });

  final String? title;

  /// Frame and title color. Defaults to a color picked from [title].
  final Color? accent;
  final Color fill;
  final IconData? icon;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final color =
        accent ?? (title == null ? Pixel.edgeLight : Pixel.accentFor(title!));
    return Container(
      margin: const EdgeInsets.only(bottom: 16),
      decoration: PixelFill(fill: fill, frame: color, width: 4, shadow: true),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (title != null)
            Container(
              decoration: BoxDecoration(
                color: PixelFill.tint(color, 0.45),
                border: Border(bottom: BorderSide(color: color, width: 3)),
              ),
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              child: Row(
                children: [
                  if (icon != null) ...[
                    PixelIcon(icon, size: 22, color: Pixel.cream),
                    const SizedBox(width: 8),
                  ],
                  Expanded(
                    child: Text(
                      title!,
                      style: const TextStyle(
                        fontFamily: pixelFont,
                        color: Pixel.cream,
                        fontSize: 23,
                        shadows: [
                          Shadow(color: Pixel.ink, offset: Offset(2, 2)),
                        ],
                      ),
                    ),
                  ),
                ],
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

/// A filled, framed row for a [ListTile].
class PixelTile extends StatelessWidget {
  const PixelTile({
    super.key,
    required this.child,
    this.border = Pixel.edge,
    this.fill = Pixel.panel,
  });

  final Widget child;
  final Color border;
  final Color fill;

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      decoration: PixelFill(fill: fill, frame: border, shadow: true),
      child: Material(color: Colors.transparent, child: child),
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
    this.color = Pixel.teal,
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
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
          decoration: PixelFill(
            fill: on ? PixelFill.tint(color, 0.4) : Pixel.field,
            frame: on ? color : Pixel.edge,
            sunken: !on,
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

/// A filled popup with a title, content, and buttons.
class PixelDialog extends StatelessWidget {
  const PixelDialog({
    super.key,
    required this.title,
    required this.content,
    this.actions = const [],
    this.accent = Pixel.edgeLight,
    this.icon,
  });

  final Widget title;
  final Widget content;
  final List<Widget> actions;
  final Color accent;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    return Dialog(
      backgroundColor: Colors.transparent,
      elevation: 0,
      shape: _square,
      insetPadding: const EdgeInsets.all(20),
      child: Container(
        constraints: const BoxConstraints(maxWidth: 420),
        decoration: PixelFill(frame: accent, width: 5, shadow: true),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Container(
              decoration: BoxDecoration(
                color: PixelFill.tint(accent, 0.45),
                border: Border(bottom: BorderSide(color: accent, width: 3)),
              ),
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
              child: Row(
                children: [
                  if (icon != null) ...[
                    PixelIcon(icon, size: 26, color: Pixel.cream),
                    const SizedBox(width: 10),
                  ],
                  Expanded(
                    child: DefaultTextStyle.merge(
                      style: _font(26, Pixel.cream).copyWith(
                        shadows: const [
                          Shadow(color: Pixel.ink, offset: Offset(2, 2)),
                        ],
                      ),
                      child: title,
                    ),
                  ),
                ],
              ),
            ),
            Flexible(
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(14),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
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
          ],
        ),
      ),
    );
  }
}

/// One stat: an icon, a label, and its value in a small filled cell.
class PixelStat extends StatelessWidget {
  const PixelStat({
    super.key,
    required this.icon,
    required this.label,
    required this.value,
    this.color = Pixel.goldLight,
  });

  final IconData icon;
  final String label;
  final String value;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
      decoration: const PixelFill(
        fill: Pixel.field,
        frame: Pixel.edge,
        width: 2,
        sunken: true,
      ),
      child: Row(
        children: [
          PixelIcon(icon, size: 22, color: color),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  label,
                  style: _font(15, Pixel.muted).copyWith(height: 1.05),
                ),
                Text(
                  value,
                  style: _font(19, Pixel.cream).copyWith(height: 1.1),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Lays [children] out two to a row at equal widths.
class PixelGrid extends StatelessWidget {
  const PixelGrid({super.key, required this.children, this.gap = 8});

  final List<Widget> children;
  final double gap;

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (var i = 0; i < children.length; i += 2) ...[
          if (i > 0) SizedBox(height: gap),
          IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(child: children[i]),
                if (i + 1 < children.length) ...[
                  SizedBox(width: gap),
                  Expanded(child: children[i + 1]),
                ],
              ],
            ),
          ),
        ],
      ],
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

final _foodWord = RegExp(
  r'\b(peanut|blueberr(?:y|ie)|grape|mealworm)s?\b',
  caseSensitive: false,
);

String _foodKey(String word) {
  final w = word.toLowerCase();
  if (w.startsWith('peanut')) return 'peanuts';
  if (w.startsWith('blueberr')) return 'blueberries';
  if (w.startsWith('grape')) return 'grapes';
  return 'mealworms';
}

/// Text with a small food icon in front of every food it names.
class FoodText extends StatelessWidget {
  const FoodText(this.text, {super.key, this.style, this.iconSize});

  final String text;
  final TextStyle? style;
  final double? iconSize;

  @override
  Widget build(BuildContext context) {
    final matches = _foodWord.allMatches(text).toList();
    if (matches.isEmpty) return Text(text, style: style);
    final size =
        iconSize ??
        ((style?.fontSize ??
                DefaultTextStyle.of(context).style.fontSize ??
                18) *
            1.15);
    final spans = <InlineSpan>[];
    var at = 0;
    for (final match in matches) {
      if (match.start > at) {
        spans.add(TextSpan(text: text.substring(at, match.start)));
      }
      spans.add(
        WidgetSpan(
          alignment: PlaceholderAlignment.middle,
          child: Padding(
            padding: const EdgeInsets.only(right: 2),
            child: FoodIcon(_foodKey(match[0]!), size: size),
          ),
        ),
      );
      at = match.start;
    }
    spans.add(TextSpan(text: text.substring(at)));
    return Text.rich(TextSpan(children: spans), style: style);
  }
}

import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import 'theme.dart';

/// One choice in a [PixelDropdown].
class PixelOption<T> {
  const PixelOption(
    this.value,
    this.label, {
    this.icon = Icons.chevron_right,
    this.color = Pixel.goldLight,
    this.food,
  });

  final T value;
  final String label;
  final IconData icon;
  final Color color;

  /// Shows this food's art in place of [icon].
  final String? food;

  Widget art(double size) => food == null
      ? PixelIcon(icon, size: size, color: color)
      : FoodIcon(food!, size: size + 4);
}

/// A dropdown that opens a retro game menu.
class PixelDropdown<T> extends StatelessWidget {
  const PixelDropdown({
    super.key,
    required this.value,
    required this.options,
    required this.onChanged,
    this.label,
  });

  final T value;
  final List<PixelOption<T>> options;
  final ValueChanged<T>? onChanged;
  final String? label;

  Future<void> _open(BuildContext context) async {
    FocusManager.instance.primaryFocus?.unfocus();
    final box = context.findRenderObject() as RenderBox;
    final anchor = box.localToGlobal(Offset.zero) & box.size;
    final picked = await showGeneralDialog<PixelOption<T>>(
      context: context,
      barrierDismissible: true,
      barrierLabel: 'Close Menu',
      barrierColor: Colors.black38,
      transitionDuration: const Duration(milliseconds: 160),
      pageBuilder: (context, animation, _) => _Menu<T>(
        anchor: anchor,
        value: value,
        options: options,
        title: label,
        animation: animation,
      ),
      transitionBuilder: (context, animation, _, child) => child,
    );
    if (picked != null) onChanged?.call(picked.value);
  }

  @override
  Widget build(BuildContext context) {
    PixelOption<T>? current;
    for (final option in options) {
      if (option.value == value) current = option;
    }
    final enabled = onChanged != null && options.isNotEmpty;
    return Semantics(
      button: true,
      enabled: enabled,
      label: label,
      child: Opacity(
        opacity: enabled ? 1 : 0.6,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (label != null)
              Padding(
                padding: const EdgeInsets.only(bottom: 3),
                child: Text(
                  label!,
                  style: const TextStyle(
                    fontFamily: pixelFont,
                    fontSize: 17,
                    height: 1,
                    color: Pixel.goldLight,
                  ),
                ),
              ),
            Builder(
              builder: (context) => GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: enabled ? () => _open(context) : null,
                child: Container(
                  height: 48,
                  decoration: const PixelFill(
                    fill: Pixel.field,
                    frame: Pixel.edgeLight,
                  ),
                  child: Row(
                    children: [
                      const SizedBox(width: 8),
                      if (current != null) ...[
                        current.art(20),
                        const SizedBox(width: 8),
                      ],
                      Expanded(
                        child: Text(
                          current?.label ?? '',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontFamily: pixelFont,
                            fontSize: 19,
                            color: Pixel.cream,
                          ),
                        ),
                      ),
                      Container(
                        width: 30,
                        height: double.infinity,
                        color: Pixel.edge,
                        alignment: Alignment.center,
                        child: const PixelIcon(
                          Icons.arrow_drop_down,
                          size: 22,
                          color: Pixel.cream,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Menu<T> extends StatefulWidget {
  const _Menu({
    required this.anchor,
    required this.value,
    required this.options,
    required this.title,
    required this.animation,
  });

  final Rect anchor;
  final T value;
  final List<PixelOption<T>> options;
  final String? title;
  final Animation<double> animation;

  @override
  State<_Menu<T>> createState() => _MenuState<T>();
}

class _MenuState<T> extends State<_Menu<T>> {
  static const _row = 46.0;
  static const _head = 34.0;
  static const _frame = 4.0;
  ScrollController? _scroll;

  @override
  void dispose() {
    _scroll?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final screen = MediaQuery.sizeOf(context);
    final safe = MediaQuery.paddingOf(context);
    final head = widget.title == null ? 0.0 : _head;
    final wanted = widget.options.length * _row + head + _frame * 2;
    final top = safe.top + 12;
    final bottom = screen.height - safe.bottom - 12;
    final height = math.min(wanted, math.min(560.0, bottom - top));
    final width = math.min(
      math.max(widget.anchor.width, 250.0),
      screen.width - 24,
    );
    final left = widget.anchor.left.clamp(12.0, screen.width - width - 12);
    var y = widget.anchor.bottom + 4;
    if (y + height > bottom) {
      y = widget.anchor.top - height - 4;
      if (y < top) y = (bottom - height).clamp(top, bottom);
    }
    final index = widget.options.indexWhere((o) => o.value == widget.value);
    final view = height - head - _frame * 2;
    final maxScroll = math.max(0.0, widget.options.length * _row - view);
    _scroll ??= ScrollController(
      initialScrollOffset: (index * _row - (view - _row) / 2).clamp(
        0.0,
        maxScroll,
      ),
    );
    return Stack(
      children: [
        Positioned(
          left: left,
          top: y,
          width: width,
          height: height,
          child: AnimatedBuilder(
            animation: widget.animation,
            builder: (context, child) {
              // Four hard steps, like an old game menu opening.
              final step = (widget.animation.value * 4).ceil() / 4;
              return ClipRect(
                clipper: step >= 1 ? null : _Reveal(math.max(step, 0.25)),
                clipBehavior: step >= 1 ? Clip.none : Clip.hardEdge,
                child: child,
              );
            },
            child: Material(
              type: MaterialType.transparency,
              child: Container(
                key: const Key('pixel-menu'),
                decoration: const PixelFill(
                  fill: Pixel.panel,
                  frame: Pixel.cream,
                  width: _frame,
                  shadow: true,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (widget.title != null)
                      Container(
                        height: _head,
                        color: Pixel.bar,
                        padding: const EdgeInsets.symmetric(horizontal: 10),
                        alignment: Alignment.centerLeft,
                        child: Text(
                          widget.title!,
                          style: const TextStyle(
                            fontFamily: pixelFont,
                            fontSize: 18,
                            color: Pixel.goldLight,
                          ),
                        ),
                      ),
                    Expanded(
                      child: SingleChildScrollView(
                        controller: _scroll,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            for (final (i, option) in widget.options.indexed)
                              _option(option, i, i == index),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _option(PixelOption<T> option, int i, bool selected) {
    return Semantics(
      button: true,
      selected: selected,
      child: InkWell(
        key: Key('option-${option.label}'),
        onTap: () => Navigator.of(context).pop(option),
        highlightColor: Pixel.edgeLight.withValues(alpha: 0.5),
        child: Ink(
          height: _row,
          decoration: BoxDecoration(
            color: selected
                ? Pixel.selected
                : i.isEven
                ? Pixel.panel
                : Pixel.panelAlt,
            border: selected
                ? Border.all(color: Pixel.goldLight, width: 2)
                : null,
          ),
          child: Row(
            children: [
              SizedBox(
                width: 26,
                child: selected
                    ? const PixelIcon(
                        Icons.play_arrow,
                        size: 18,
                        color: Pixel.goldLight,
                      )
                    : null,
              ),
              Container(
                width: 32,
                height: 32,
                color: Pixel.field,
                alignment: Alignment.center,
                child: option.art(22),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  option.label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontFamily: pixelFont,
                    fontSize: 20,
                    color: selected ? Pixel.goldLight : Pixel.cream,
                    shadows: const [
                      Shadow(color: Pixel.ink, offset: Offset(1, 1)),
                    ],
                  ),
                ),
              ),
              if (selected)
                const Padding(
                  padding: EdgeInsets.only(right: 8),
                  child: PixelIcon(Icons.check, size: 18, color: Pixel.green),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Reveal extends CustomClipper<Rect> {
  const _Reveal(this.fraction);

  final double fraction;

  @override
  Rect getClip(Size size) =>
      Rect.fromLTWH(0, 0, size.width, size.height * fraction);

  @override
  bool shouldReclip(_Reveal oldClipper) => oldClipper.fraction != fraction;
}

import 'package:material_ui/material_ui.dart';

import '../theme.dart';
import 'setting_help.dart';

enum WinRule { horizontal, vertical, diagonal }

const _colors = {
  WinRule.horizontal: Pixel.gold,
  WinRule.vertical: Pixel.blue,
  WinRule.diagonal: Pixel.pink,
};

const _names = {
  WinRule.horizontal: 'Horizontal',
  WinRule.vertical: 'Vertical',
  WinRule.diagonal: 'Diagonal',
};

const _help = {
  WinRule.horizontal: SettingHelp.horizontal,
  WinRule.vertical: SettingHelp.vertical,
  WinRule.diagonal: SettingHelp.diagonal,
};

/// A 3x3 grid that draws each winning rule through its center.
class WinningRules extends StatefulWidget {
  const WinningRules({
    super.key,
    required this.enabled,
    required this.foods,
    required this.onToggle,
  });

  final Set<WinRule> enabled;
  final List<String> foods;
  final void Function(WinRule rule, bool on)? onToggle;

  @override
  State<WinningRules> createState() => _WinningRulesState();
}

class _WinningRulesState extends State<WinningRules>
    with SingleTickerProviderStateMixin {
  late final _animation = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 600),
    value: 1,
  );
  WinRule? _moving;

  @override
  void dispose() {
    _animation.dispose();
    super.dispose();
  }

  void _toggle(WinRule rule) {
    final toggle = widget.onToggle;
    if (toggle == null) return;
    _moving = rule;
    _animation.forward(from: 0);
    toggle(rule, !widget.enabled.contains(rule));
  }

  @override
  Widget build(BuildContext context) {
    final foods = widget.foods.isEmpty ? const ['peanuts'] : widget.foods;
    return Column(
      children: [
        const SettingLabel(SettingHelp.winningRules, text: 'Winning Lines'),
        const SizedBox(height: 8),
        SizedBox(
          width: 180,
          height: 180,
          child: Stack(
            fit: StackFit.expand,
            children: [
              Container(
                color: Pixel.border,
                padding: const EdgeInsets.all(2),
                child: Column(
                  children: [
                    for (var row = 0; row < 3; row++)
                      Expanded(
                        child: Row(
                          children: [
                            for (var col = 0; col < 3; col++)
                              Expanded(
                                child: Container(
                                  margin: const EdgeInsets.all(1),
                                  color: Pixel.reel,
                                  alignment: Alignment.center,
                                  child: FoodIcon(
                                    foods[(row * 2 + col) % foods.length],
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ),
                  ],
                ),
              ),
              AnimatedBuilder(
                animation: _animation,
                builder: (context, _) => CustomPaint(
                  painter: _LinesPainter(
                    enabled: widget.enabled,
                    moving: _moving,
                    progress: Curves.easeInOut.transform(_animation.value),
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            for (final rule in WinRule.values) ...[
              if (rule != WinRule.horizontal) const SizedBox(width: 6),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    PixelToggle(
                      key: Key('rule-${rule.name}'),
                      on: widget.enabled.contains(rule),
                      color: _colors[rule]!,
                      onTap: widget.onToggle == null
                          ? null
                          : () => _toggle(rule),
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(_names[rule]!),
                      ),
                    ),
                    Center(child: SettingInfo(_help[rule]!)),
                  ],
                ),
              ),
            ],
          ],
        ),
      ],
    );
  }
}

class _LinesPainter extends CustomPainter {
  _LinesPainter({
    required this.enabled,
    required this.moving,
    required this.progress,
  });

  final Set<WinRule> enabled;
  final WinRule? moving;
  final double progress;

  @override
  void paint(Canvas canvas, Size size) {
    const inset = 10.0;
    final w = size.width;
    final h = size.height;
    for (final rule in WinRule.values) {
      final on = enabled.contains(rule);
      final animating = rule == moving && progress < 1;
      if (!on && !animating) continue;
      final (start, end) = switch (rule) {
        WinRule.horizontal => (Offset(inset, h / 2), Offset(w - inset, h / 2)),
        WinRule.vertical => (Offset(w / 2, inset), Offset(w / 2, h - inset)),
        WinRule.diagonal => (
          Offset(inset, inset),
          Offset(w - inset, h - inset),
        ),
      };
      var from = start;
      var to = end;
      if (animating) {
        if (on) {
          to = Offset.lerp(start, end, progress)!;
        } else {
          from = Offset.lerp(start, end, progress)!;
        }
      }
      final outline = Paint()
        ..color = Pixel.ink
        ..strokeWidth = 10
        ..strokeCap = StrokeCap.square;
      final line = Paint()
        ..color = _colors[rule]!
        ..strokeWidth = 6
        ..strokeCap = StrokeCap.square;
      canvas.drawLine(from, to, outline);
      canvas.drawLine(from, to, line);
    }
  }

  @override
  bool shouldRepaint(_LinesPainter old) =>
      old.progress != progress ||
      old.moving != moving ||
      old.enabled != enabled;
}

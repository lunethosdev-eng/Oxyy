// OXYY — Slider estilo Centro de Control.
//
// Al presionar, la pista se estira (scaleX 1.03, scaleY 1.06 en 140 ms). El
// arrastre es relativo (delta) y no un salto absoluto al punto tocado. Si se
// sobrepasa el límite, la pista se estira a 1.07/0.95 como goma.
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart' show Colors;

import '../theme/oxyy_colors.dart';

class GlassSlider extends StatefulWidget {
  const GlassSlider({
    super.key,
    required this.value,
    required this.onChanged,
    this.min = 0.0,
    this.max = 1.0,
    this.height = 34,
    this.icon,
    this.activeGradient = OxyyColors.gradientHot,
  });

  final double value;
  final ValueChanged<double> onChanged;
  final double min;
  final double max;
  final double height;
  final IconData? icon;
  final List<Color> activeGradient;

  @override
  State<GlassSlider> createState() => _GlassSliderState();
}

class _GlassSliderState extends State<GlassSlider> {
  bool _down = false;
  double _lastX = 0;
  double _width = 1;

  double get _norm =>
      ((widget.value - widget.min) / (widget.max - widget.min)).clamp(0.0, 1.0);

  void _downAt(DragDownDetails d) {
    setState(() {
      _down = true;
      _lastX = d.localPosition.dx;
    });
  }

  void _tapDown(TapDownDetails d) {
    setState(() {
      _down = true;
      _lastX = d.localPosition.dx;
    });
  }

  void _move(DragUpdateDetails d) {
    if (_width <= 0) return;
    final delta = (d.localPosition.dx - _lastX) / _width;
    _lastX = d.localPosition.dx;
    final next = (_norm + delta).clamp(0.0, 1.0);
    widget.onChanged(widget.min + next * (widget.max - widget.min));
  }

  void _up() => setState(() => _down = false);

  @override
  Widget build(BuildContext context) {
    final n = _norm;
    final overPull = n >= 0.999 || n <= 0.001;
    final sx = _down ? (overPull ? 1.07 : 1.03) : 1.0;
    final sy = _down ? (overPull ? 0.95 : 1.06) : 1.0;

    return LayoutBuilder(builder: (context, c) {
      _width = c.maxWidth;
      return GestureDetector(
        onVerticalDragDown: _downAt,
        onVerticalDragUpdate: _move,
        onVerticalDragEnd: (_) => _up(),
        onVerticalDragCancel: _up,
        onHorizontalDragDown: _downAt,
        onHorizontalDragUpdate: _move,
        onHorizontalDragEnd: (_) => _up(),
        onHorizontalDragCancel: _up,
        onTapDown: _tapDown,
        onTapUp: (_) => _up(),
        onTapCancel: _up,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 140),
          curve: Curves.easeOut,
          transformAlignment: Alignment.center,
          transform: Matrix4.diagonal3Values(sx, sy, 1.0),
          child: Container(
            height: widget.height,
            decoration: BoxDecoration(
              color: OxyyColors.surfaceHigh,
              borderRadius: BorderRadius.circular(999),
              border: Border.all(color: Colors.white.withOpacity(0.10)),
            ),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(999),
              child: Stack(
                fit: StackFit.expand,
                children: [
                  FractionallySizedBox(
                    alignment: Alignment.centerLeft,
                    widthFactor: n,
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(colors: widget.activeGradient),
                      ),
                    ),
                  ),
                  if (widget.icon != null)
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 10),
                      child: Align(
                        alignment: Alignment.centerLeft,
                        child: AnimatedScale(
                          scale: _down ? 1.18 : 1.0,
                          duration: const Duration(milliseconds: 140),
                          child: Icon(widget.icon,
                              size: 15, color: OxyyColors.textPrimary),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      );
    });
  }
}

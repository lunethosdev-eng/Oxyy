// OXYY — Toggle iOS "líquido".
//
// Al tocar, el pulgar se ensancha 27 → 34 px en 110 ms (anticipación), luego
// se asienta con spring 340/24. Arrastrar permite "scrubbing" con rubber-band
// máximo de 3 px fuera de los límites.
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart' show Colors;
import 'package:flutter/physics.dart';

import '../theme/oxyy_colors.dart';

class GlassToggle extends StatefulWidget {
  const GlassToggle({
    super.key,
    required this.value,
    required this.onChanged,
    this.width = 52,
    this.height = 32,
    this.activeColor = OxyyColors.success,
  });

  final bool value;
  final ValueChanged<bool> onChanged;
  final double width;
  final double height;
  final Color activeColor;

  @override
  State<GlassToggle> createState() => _GlassToggleState();
}

class _GlassToggleState extends State<GlassToggle>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c; // 0 = off, 1 = on
  bool _touching = false;
  double _drag = 0;

  double get _thumbW => _touching ? 34.0 : 27.0;

  @override
  void initState() {
    super.initState();
    _c = AnimationController.unbounded(
      vsync: this,
      value: widget.value ? 1 : 0,
    );
  }

  @override
  void didUpdateWidget(covariant GlassToggle old) {
    super.didUpdateWidget(old);
    if (old.value != widget.value) _settle(widget.value);
  }

  void _settle(bool on) {
    _c.animateWith(SpringSimulation(
      const SpringDescription(mass: 1, stiffness: 340, damping: 24),
      _c.value,
      on ? 1.0 : 0.0,
      0,
    ));
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  void _onDown(TapDownDetails _) {
    setState(() {
      _touching = true;
      _drag = 0;
    });
  }

  void _onUp(TapUpDetails _) {
    setState(() {
      _touching = false;
      _drag = 0;
    });
  }

  void _toggle() {
    widget.onChanged(!widget.value);
  }

  void _onDragUpdate(DragUpdateDetails d) {
    setState(() {
      // Rubber-band de 3 px fuera de rango.
      final max = widget.width - _thumbW - 4;
      _drag = (_drag + d.delta.dx).clamp(-3.0, max + 3.0);
    });
  }

  void _onDragEnd(DragEndDetails d) {
    final max = widget.width - _thumbW - 4;
    final ratio = (max <= 0) ? 0.0 : (_drag / max).clamp(0.0, 1.0);
    final next = ratio > 0.5;
    setState(() {
      _touching = false;
      _drag = 0;
    });
    if (next != widget.value) widget.onChanged(next);
  }

  @override
  Widget build(BuildContext context) {
    final h = widget.height;
    return GestureDetector(
      onTapDown: _onDown,
      onTapUp: _onUp,
      onTapCancel: () => setState(() => _touching = false),
      onTap: _toggle,
      onHorizontalDragUpdate: _onDragUpdate,
      onHorizontalDragEnd: _onDragEnd,
      child: AnimatedBuilder(
        animation: _c,
        builder: (context, _) {
          final v = _c.value.clamp(0.0, 1.0);
          final track = Color.lerp(
            OxyyColors.surfaceHigh,
            widget.activeColor,
            v,
          )!;
          final max = widget.width - _thumbW - 4;
          final thumbLeft = 2 + max * v;
          return Container(
            width: widget.width,
            height: h,
            decoration: BoxDecoration(
              color: track,
              borderRadius: BorderRadius.circular(999),
              border: Border.all(
                color: Colors.white.withOpacity(0.12),
                width: 1,
              ),
            ),
            child: Stack(
              children: [
                Positioned(
                  left: thumbLeft,
                  top: 2,
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 110),
                    curve: Curves.easeOut,
                    width: _thumbW,
                    height: h - 4,
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(999),
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withOpacity(0.28),
                          blurRadius: 6,
                          offset: const Offset(0, 2),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}

// OXYY — Botón líquido y contenedor elástico.
//
// Física real de muelle (SpringSimulation) + mecánicas de toque por zona:
//  · toque centrado  -> compresión uniforme sin inclinación
//  · toque en borde  -> inclinación 3D hacia el dedo + desplazamiento
//  · arrastre fuera  -> cancela y vuelve con muelle (histéresis de 24 px)
import 'dart:math' as math;

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart' show Colors;
import 'package:flutter/physics.dart';
import 'package:flutter/services.dart';

import '../state/app_state.dart';
import '../theme/motion.dart';
import '../theme/oxyy_colors.dart';

class LiquidButton extends StatefulWidget {
  const LiquidButton({
    super.key,
    required this.child,
    required this.onPressed,
    this.color = OxyyColors.accent,
    this.padding = const EdgeInsets.symmetric(horizontal: 28, vertical: 16),
    this.radius = 18,
    this.expand = false,
    this.foreground = CupertinoColors.white,
  });

  final Widget child;
  final VoidCallback? onPressed;
  final Color color;
  final EdgeInsetsGeometry padding;
  final double radius;
  final bool expand;
  final Color foreground;

  @override
  State<LiquidButton> createState() => _LiquidButtonState();
}

class _LiquidButtonState extends State<LiquidButton>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c =
      AnimationController.unbounded(vsync: this, value: 0);

  Offset _touch = Offset.zero; // normalizado -1..1
  Offset _spot = Offset.zero; // normalizado 0..1
  bool _down = false;
  bool _cancelled = false;
  Size _size = Size.zero;

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  bool get _liquid => AppScope.of(context).liquidEnabled;
  bool get _reduce => AppScope.of(context).reduceMotion;

  void _tapDown(TapDownDetails d) {
    if (widget.onPressed == null) return;
    final box = context.findRenderObject() as RenderBox?;
    if (box != null && box.hasSize) {
      _size = box.size;
      final p = d.localPosition;
      _touch = Offset(
        ((p.dx / _size.width) * 2 - 1).clamp(-1.0, 1.0).toDouble(),
        ((p.dy / _size.height) * 2 - 1).clamp(-1.0, 1.0).toDouble(),
      );
      _spot = Offset(
        (p.dx / _size.width).clamp(0.0, 1.0).toDouble(),
        (p.dy / _size.height).clamp(0.0, 1.0).toDouble(),
      );
    }
    _down = true;
    _cancelled = false;
    HapticFeedback.selectionClick();
    _c.animateTo(
      1,
      duration: _reduce ? Duration.zero : const Duration(milliseconds: 160),
      curve: Curves.easeOutCubic,
    );
    setState(() {});
  }

  void _release({bool cancelled = false}) {
    _down = false;
    _cancelled = cancelled;
    _c.animateWith(SpringSimulation(OxyySpring.bouncy, _c.value, 0, 0));
    setState(() {});
  }

  void _tap() {
    final cb = widget.onPressed;
    if (cb == null || _cancelled) return;
    final delay = _liquid && !_reduce ? 110 : 0;
    Future.delayed(Duration(milliseconds: delay), () {
      if (mounted) cb();
    });
  }

  void _move(PointerMoveEvent e) {
    if (!_down) return;
    final box = context.findRenderObject() as RenderBox?;
    if (box == null || !box.hasSize) return;
    final p = e.localPosition;
    final outside = p.dx < -24 ||
        p.dy < -24 ||
        p.dx > box.size.width + 24 ||
        p.dy > box.size.height + 24;
    if (outside && !_cancelled) {
      _cancelled = true;
      _c.animateWith(SpringSimulation(OxyySpring.bouncy, _c.value, 0, 0));
    } else if (!outside && _cancelled) {
      _cancelled = false;
      _c.animateTo(1,
          duration: const Duration(milliseconds: 120), curve: Curves.easeOut);
    }
    setState(() {
      _size = box.size;
      _spot = Offset(
        (p.dx / box.size.width).clamp(0.0, 1.0).toDouble(),
        (p.dy / box.size.height).clamp(0.0, 1.0).toDouble(),
      );
    });
  }

  @override
  Widget build(BuildContext context) {
    final liquid = _liquid;
    final enabled = widget.onPressed != null;

    Widget content = Padding(
      padding: widget.padding,
      child: Center(
        widthFactor: widget.expand ? null : 1,
        heightFactor: 1,
        child: DefaultTextStyle(
          style: TextStyle(
            fontSize: 16,
            fontWeight: FontWeight.w700,
            color: widget.foreground,
            decoration: TextDecoration.none,
          ),
          child: widget.child,
        ),
      ),
    );
    if (widget.expand) {
      content = SizedBox(width: double.infinity, child: content);
    }

    return MouseRegion(
      cursor: enabled ? SystemMouseCursors.click : SystemMouseCursors.basic,
      child: Listener(
        onPointerMove: _move,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapDown: _tapDown,
          onTapUp: (_) => _release(),
          onTapCancel: () => _release(cancelled: true),
          onTap: _tap,
          child: AnimatedBuilder(
            animation: _c,
            child: content,
            builder: (context, child) {
              final p = _c.value.clamp(0.0, 1.6).toDouble();
              if (!liquid) {
                return Opacity(
                  opacity: enabled ? 1 - 0.22 * p.clamp(0.0, 1.0) : 0.4,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: widget.color,
                      borderRadius: BorderRadius.circular(widget.radius),
                    ),
                    child: child,
                  ),
                );
              }

              // Zona de toque: centro = compresión; borde = inclinación 3D.
              final centered =
                  _touch.dx.abs() < 0.2 && _touch.dy.abs() < 0.2;
              final tiltX = centered ? 0.0 : -_touch.dy * 4.0 * p;
              final tiltY = centered ? 0.0 : _touch.dx * 4.0 * p;
              final shiftX = centered ? 0.0 : _touch.dx * 2.0 * p;
              final shiftY = centered ? 0.0 : _touch.dy * 2.0 * p;

              final scale = 1 - 0.06 * p + 0.10 * p * _touch.dx.abs() * 0.0;
              final sx = 1 + 0.09 * p + 0.02 * _touch.dx.abs() * p;
              final sy = 1 - 0.07 * p;

              final m = Matrix4.identity()
                ..setEntry(3, 2, 0.0012)
                ..translate(shiftX, shiftY)
                ..rotateX(tiltX * math.pi / 180)
                ..rotateY(tiltY * math.pi / 180)
                ..scale(sx * scale, sy * scale, 1.0);

              return Opacity(
                opacity: enabled ? 1 : 0.4,
                child: Transform(
                  alignment: Alignment.center,
                  transform: m,
                  child: CustomPaint(
                    painter: _LiquidPainter(
                      p: p,
                      touch: _touch,
                      spot: _spot,
                      color: widget.color,
                      radius: widget.radius,
                    ),
                    child: child,
                  ),
                ),
              );
            },
          ),
        ),
      ),
    );
  }
}

class _LiquidPainter extends CustomPainter {
  _LiquidPainter({
    required this.p,
    required this.touch,
    required this.spot,
    required this.color,
    required this.radius,
  });

  final double p;
  final Offset touch;
  final Offset spot;
  final Color color;
  final double radius;

  /// "Bubble displacement": las esquinas cercanas al toque se hinchan y las
  /// opuestas se tensan, deformando el borde de forma fluida.
  RRect _shape(Rect r) {
    double c(double sx, double sy) {
      final near = (sx * touch.dx + sy * touch.dy) / 2;
      return (radius * (1 + 0.65 * p * near + 0.15 * p.abs()))
          .clamp(2.0, 90.0)
          .toDouble();
    }

    return RRect.fromRectAndCorners(
      r,
      topLeft: Radius.circular(c(-1, -1)),
      topRight: Radius.circular(c(1, -1)),
      bottomLeft: Radius.circular(c(-1, 1)),
      bottomRight: Radius.circular(c(1, 1)),
    );
  }

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final amt = p.abs().clamp(0.0, 1.5).toDouble();
    final shape = _shape(rect);

    if (amt > 0.03) {
      final shift = 3.2 * amt;
      canvas.drawRRect(
        shape.shift(Offset(-shift, 0)),
        Paint()
          ..color = const Color(0xFF5AC8FA)
              .withOpacity((0.30 * amt).clamp(0.0, 0.4)),
      );
      canvas.drawRRect(
        shape.shift(Offset(shift, 0)),
        Paint()
          ..color = const Color(0xFFFF453A)
              .withOpacity((0.30 * amt).clamp(0.0, 0.4)),
      );
    }

    canvas.drawRRect(shape, Paint()..color = color);

    // Brillo especular bajo el dedo.
    if (amt > 0.05) {
      final center = Offset(spot.dx * size.width, spot.dy * size.height);
      final r = math.max(size.width, size.height) * 0.9;
      canvas.save();
      canvas.clipRRect(shape);
      canvas.drawCircle(
        center,
        r,
        Paint()
          ..shader = RadialGradient(
            colors: [
              Colors.white.withOpacity(0.30 * amt),
              Colors.white.withOpacity(0.0),
            ],
          ).createShader(Rect.fromCircle(center: center, radius: r)),
      );
      canvas.restore();
    }

    // Borde especular superior (refracción de luz cenital).
    canvas.drawRRect(
      shape.deflate(0.6),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.0
        ..shader = LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            Colors.white.withOpacity(0.42),
            Colors.white.withOpacity(0.04),
            Colors.white.withOpacity(0.16),
          ],
        ).createShader(rect),
    );
  }

  @override
  bool shouldRepaint(_LiquidPainter old) =>
      old.p != p ||
      old.touch != touch ||
      old.spot != spot ||
      old.color != color ||
      old.radius != radius;
}

/// Contenedor elástico para tarjetas (resorte al presionar + long press).
class ElasticPress extends StatefulWidget {
  const ElasticPress({
    super.key,
    required this.child,
    this.onTap,
    this.onLongPress,
    this.scale = 0.965,
  });

  final Widget child;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;
  final double scale;

  @override
  State<ElasticPress> createState() => _ElasticPressState();
}

class _ElasticPressState extends State<ElasticPress>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c =
      AnimationController.unbounded(vsync: this, value: 0);

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  void _down(TapDownDetails _) => _c.animateTo(
        1,
        duration: const Duration(milliseconds: 120),
        curve: Curves.easeOut,
      );

  void _up() => _c.animateWith(
        SpringSimulation(OxyySpring.bouncy, _c.value, 0, 0),
      );

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final liquid = state.liquidEnabled;
    final reduce = state.reduceMotion;
    return GestureDetector(
      onTapDown: reduce ? null : _down,
      onTapUp: reduce ? null : (_) => _up(),
      onTapCancel: reduce ? null : _up,
      onTap: widget.onTap,
      onLongPress: () {
        HapticFeedback.mediumImpact();
        widget.onLongPress?.call();
      },
      child: AnimatedBuilder(
        animation: _c,
        child: widget.child,
        builder: (context, child) {
          final v = _c.value;
          final s = 1 - (1 - widget.scale) * v;
          final sx = liquid ? s + 0.015 * v : s;
          final sy = liquid ? s - 0.010 * v : s;
          return Transform(
            alignment: Alignment.center,
            transform: Matrix4.diagonal3Values(sx, sy, 1),
            child: child,
          );
        },
      ),
    );
  }
}

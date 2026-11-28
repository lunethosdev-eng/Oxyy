// OXYY — Apple-style Liquid Glass.
//
// La dispersión cromática vive **sólo en el perímetro interior** del cristal
// (ni en el contorno exterior ni en el área de contenido). El fringe reacciona
// a la posición del puntero y a una fase lenta continua, de modo que parece
// que la luz se curva en el borde cuando hay contenido brillante detrás.
import 'dart:math' as math;
import 'dart:ui';

import 'package:flutter/material.dart';

import '../state/app_state.dart';

class LiquidGlass extends StatefulWidget {
  const LiquidGlass({
    super.key,
    required this.child,
    this.blur = 24.0,
    this.opacity = 0.12,
    this.borderRadius,
    this.padding,
    this.margin,
    this.tintColor,
    this.borderWidth = 0.8,
    this.enableSpecular = true,
    this.enableChromatic = true,
    this.elevation = 0,
    this.saturation = 1.8,
  });

  final Widget child;
  final double blur;
  final double opacity;
  final BorderRadius? borderRadius;
  final EdgeInsetsGeometry? padding;
  final EdgeInsetsGeometry? margin;
  final Color? tintColor;
  final double borderWidth;
  final bool enableSpecular;
  final bool enableChromatic;
  final double elevation;
  final double saturation;

  @override
  State<LiquidGlass> createState() => _LiquidGlassState();
}

class _LiquidGlassState extends State<LiquidGlass>
    with SingleTickerProviderStateMixin {
  late final AnimationController _phase;
  Offset _local = Offset.zero;
  Size _size = Size.zero;

  @override
  void initState() {
    super.initState();
    _phase = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 8),
    )..repeat();
  }

  @override
  void dispose() {
    _phase.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final enabled = app.glassEnabled;
    final reduce = app.reduceMotion;
    final targetRadius = widget.borderRadius ?? BorderRadius.circular(20);

    return TweenAnimationBuilder<BorderRadius?>(
      tween: BorderRadiusTween(end: targetRadius),
      duration: reduce ? Duration.zero : const Duration(milliseconds: 420),
      curve: const Cubic(0.22, 1.0, 0.36, 1.0),
      builder: (context, radius, _) {
        final r = radius ?? targetRadius;
        return _buildGlass(context, enabled, reduce, r);
      },
    );
  }

  Widget _buildGlass(
    BuildContext context,
    bool enabled,
    bool reduce,
    BorderRadius radius,
  ) {
    final tint = widget.tintColor ?? Colors.white;
    final effectiveBlur = enabled ? widget.blur.clamp(0.0, 48.0).toDouble() : 0.0;
    final effectiveOpacity =
        enabled ? widget.opacity.clamp(0.02, 0.5).toDouble() : widget.opacity * 0.35;
    final specularOn = enabled && !reduce && widget.enableSpecular;
    final chromaticOn = enabled && !reduce && widget.enableChromatic;

    if (!enabled) {
      return Container(
        margin: widget.margin,
        padding: widget.padding,
        decoration: BoxDecoration(
          borderRadius: radius,
          color: const Color(0xFF1A1A1E).withOpacity(0.92),
          border: Border.all(color: Colors.white.withOpacity(0.08)),
        ),
        child: widget.child,
      );
    }

    final glassBody = Container(
      padding: widget.padding,
      decoration: BoxDecoration(
        borderRadius: radius,
        color: tint.withOpacity(effectiveOpacity),
        // Relleno neutro suave — sin lavado RGB en toda la superficie.
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            Colors.white.withOpacity(effectiveOpacity * 1.15),
            tint.withOpacity(effectiveOpacity * 0.55),
            Colors.white.withOpacity(effectiveOpacity * 0.85),
          ],
          stops: const [0.0, 0.5, 1.0],
        ),
        border: Border.all(
          color: Colors.white.withOpacity(0.12),
          width: widget.borderWidth,
        ),
      ),
      child: Stack(
        fit: StackFit.passthrough,
        children: [
          if (specularOn)
            Positioned(
              top: 0,
              left: 0,
              right: 0,
              height: 1.2,
              child: IgnorePointer(
                child: Container(
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.only(
                      topLeft: radius.topLeft,
                      topRight: radius.topRight,
                    ),
                    gradient: LinearGradient(
                      colors: [
                        Colors.white.withOpacity(0.0),
                        Colors.white.withOpacity(0.32),
                        Colors.white.withOpacity(0.0),
                      ],
                      stops: const [0.12, 0.5, 0.88],
                    ),
                  ),
                ),
              ),
            ),
          if (specularOn)
            Positioned.fill(
              child: IgnorePointer(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    borderRadius: radius,
                    gradient: RadialGradient(
                      center: const Alignment(-0.55, -0.7),
                      radius: 1.15,
                      colors: [
                        Colors.white.withOpacity(0.10),
                        Colors.white.withOpacity(0.0),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          // Fringe cromático sólo en el borde interior.
          if (chromaticOn)
            Positioned.fill(
              child: IgnorePointer(
                child: AnimatedBuilder(
                  animation: _phase,
                  builder: (_, __) {
                    final nx = _size.width <= 0
                        ? 0.5
                        : (_local.dx / _size.width).clamp(0.0, 1.0);
                    final ny = _size.height <= 0
                        ? 0.5
                        : (_local.dy / _size.height).clamp(0.0, 1.0);
                    return CustomPaint(
                      painter: _InnerChromaticRimPainter(
                        radius: radius,
                        phase: _phase.value,
                        pointer: Offset(nx, ny),
                      ),
                    );
                  },
                ),
              ),
            ),
          widget.child,
        ],
      ),
    );

    return Container(
      margin: widget.margin,
      decoration: BoxDecoration(
        borderRadius: radius,
        boxShadow: widget.elevation > 0
            ? [
                BoxShadow(
                  color: Colors.black.withOpacity(0.22),
                  blurRadius: widget.elevation * 2,
                  offset: Offset(0, widget.elevation / 2),
                ),
              ]
            : null,
      ),
      child: Listener(
        onPointerHover: (e) {
          final box = context.findRenderObject() as RenderBox?;
          if (box == null || !box.hasSize) return;
          setState(() {
            _local = e.localPosition;
            _size = box.size;
          });
        },
        onPointerMove: (e) {
          final box = context.findRenderObject() as RenderBox?;
          if (box == null || !box.hasSize) return;
          setState(() {
            _local = e.localPosition;
            _size = box.size;
          });
        },
        child: ClipRRect(
          borderRadius: radius,
          child: effectiveBlur <= 0
              ? glassBody
              : BackdropFilter(
                  filter: ImageFilter.blur(
                    sigmaX: effectiveBlur,
                    sigmaY: effectiveBlur,
                  ),
                  child: glassBody,
                ),
        ),
      ),
    );
  }
}

/// Pinta un fringe de prisma fino **hacia dentro** del borde para que sólo el
/// perímetro interior muestre la separación cian / magenta / amarillo.
class _InnerChromaticRimPainter extends CustomPainter {
  _InnerChromaticRimPainter({
    required this.radius,
    required this.phase,
    required this.pointer,
  });

  final BorderRadius radius;
  final double phase;
  final Offset pointer; // 0..1 normalizado

  @override
  void paint(Canvas canvas, Size size) {
    if (size.width < 8 || size.height < 8) return;

    final outer = radius.toRRect(Offset.zero & size);
    const inset = 1.8;
    final rim = outer.deflate(inset);

    final angle = phase * math.pi * 2 +
        (pointer.dx - 0.5) * 1.2 +
        (pointer.dy - 0.5) * 0.8;

    void strokeRim(Color color, double dx, double dy, double width, double a) {
      final paint = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = width
        ..color = color.withOpacity(a)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 0.55)
        ..blendMode = BlendMode.plus;
      canvas.save();
      canvas.translate(dx, dy);
      canvas.drawRRect(rim, paint);
      canvas.restore();
    }

    const strength = 0.22;
    final c = math.cos(angle);
    final s = math.sin(angle);

    strokeRim(const Color(0xFF40E8FF), c * 0.55, s * 0.35, 1.15, strength);
    strokeRim(const Color(0xFFFF4D9A), -c * 0.55, -s * 0.35, 1.05, strength * 0.95);
    strokeRim(const Color(0xFFFFE066), s * 0.4, -c * 0.3, 0.9, strength * 0.55);

    final gloss = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 0.9
      ..shader = SweepGradient(
        center: Alignment(
          (pointer.dx - 0.5) * 1.4,
          (pointer.dy - 0.5) * 1.4,
        ),
        colors: [
          Colors.white.withOpacity(0.0),
          Colors.white.withOpacity(0.28),
          Colors.white.withOpacity(0.0),
          Colors.white.withOpacity(0.12),
          Colors.white.withOpacity(0.0),
        ],
        stops: const [0.0, 0.18, 0.42, 0.7, 1.0],
        transform: GradientRotation(angle * 0.5),
      ).createShader(Offset.zero & size);
    canvas.drawRRect(rim, gloss);
  }

  @override
  bool shouldRepaint(covariant _InnerChromaticRimPainter old) =>
      old.phase != phase || old.pointer != pointer || old.radius != radius;
}

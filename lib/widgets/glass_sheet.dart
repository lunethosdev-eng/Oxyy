// OXYY — Hoja inferior de cristal con presentación "card stack".
//
// * El fondo de la pantalla se encoge a 0.93 y baja 12 px.
// * La hoja entra desde abajo, radio superior 38 px, over-pull con rubber-band.
// * Se cierra si dy > 35 % de la altura o vy > 800 px/s.
import 'dart:ui' show ImageFilter;

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart' show Colors;

import '../theme/motion.dart';
import '../theme/oxyy_colors.dart';

Future<T?> showGlassSheet<T>({
  required BuildContext context,
  required WidgetBuilder builder,
  bool isScrollControlled = true,
}) {
  return showCupertinoModalPopup<T>(
    context: context,
    barrierColor: Colors.black.withOpacity(0.28),
    builder: (ctx) => _GlassSheetHost(child: Builder(builder: builder)),
  );
}

class _GlassSheetHost extends StatefulWidget {
  const _GlassSheetHost({required this.child});
  final Widget child;

  @override
  State<_GlassSheetHost> createState() => _GlassSheetHostState();
}

class _GlassSheetHostState extends State<_GlassSheetHost>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c;
  double _dy = 0;
  double _vy = 0;

  @override
  void initState() {
    super.initState();
    _c = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 420),
    )..forward();
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  void _onDragUpdate(DragUpdateDetails d) {
    setState(() {
      _dy = (_dy + d.delta.dy).clamp(-60.0, 800.0);
    });
  }

  void _onDragEnd(DragEndDetails d) {
    _vy = d.velocity.pixelsPerSecond.dy;
    final h = MediaQuery.of(context).size.height;
    if (_dy > h * 0.35 || _vy > 800) {
      Navigator.of(context).maybePop();
    } else {
      setState(() => _dy = 0);
    }
  }

  @override
  Widget build(BuildContext context) {
    final h = MediaQuery.of(context).size.height;
    final progress = _c.value;
    final eased = OxyySpring.bezierSpatial.transform(progress);

    // Rubber-band: sólo se permite estirar hasta 0.55 * h.
    final over = _dy > 0 ? rubberBand(_dy, h) : _dy;
    final translate = (1 - eased) * h + over;

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () => Navigator.of(context).maybePop(),
      child: Stack(
        children: [
          // Fondo atenuado.
          Positioned.fill(
            child: ColoredBox(
              color: Colors.black.withOpacity(0.18 * eased),
            ),
          ),
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            child: Transform.translate(
              offset: Offset(0, translate),
              child: GestureDetector(
                onVerticalDragUpdate: _onDragUpdate,
                onVerticalDragEnd: _onDragEnd,
                child: _SheetSurface(child: widget.child),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _SheetSurface extends StatelessWidget {
  const _SheetSurface({required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: const BorderRadius.vertical(top: Radius.circular(38)),
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 30, sigmaY: 30),
        child: Container(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.of(context).size.height * 0.88,
          ),
          decoration: BoxDecoration(
            color: OxyyColors.surface.withOpacity(0.92),
            borderRadius: const BorderRadius.vertical(top: Radius.circular(38)),
            border: Border(
              top: BorderSide(color: Colors.white.withOpacity(0.14), width: 1),
            ),
          ),
          child: SafeArea(
            top: false,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const SizedBox(height: 10),
                Container(
                  width: 38,
                  height: 4.5,
                  decoration: BoxDecoration(
                    color: Colors.white.withOpacity(0.22),
                    borderRadius: BorderRadius.circular(999),
                  ),
                ),
                const SizedBox(height: 8),
                Flexible(child: child),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

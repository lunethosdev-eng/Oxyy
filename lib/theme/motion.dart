// OXYY — Física de movimiento (springs) y curvas.
//
// Todas las animaciones de la app usan muelles masa-resorte-amortiguador en
// lugar de curvas lineales, siguiendo los valores de Apple Core Animation.
import 'package:flutter/animation.dart';

class OxyySpring {
  const OxyySpring._();

  /// Botones, toggles, morphs de pills. ~280 ms, sin rebote.
  static const interactive = SpringDescription(mass: 1, stiffness: 380, damping: 28);

  /// Toolbars flotantes, menús contextuales, isla dinámica. ~4 % overshoot.
  static const bouncy = SpringDescription(mass: 1, stiffness: 320, damping: 22);

  /// Modales a pantalla completa, pushes de página, bottom sheets.
  static const spatial = SpringDescription(mass: 1.2, stiffness: 260, damping: 30);

  /// Nav flotante: rápido pero con un pelín de vida.
  static const nav = SpringDescription(mass: 1, stiffness: 340, damping: 26);

  /// Fallbacks bezier equivalentes (para AnimatedContainer/Tween).
  static const bezierInteractive = Cubic(0.22, 1.0, 0.36, 1.0);
  static const bezierBouncy = Cubic(0.34, 1.56, 0.64, 1.0);
  static const bezierSpatial = Cubic(0.32, 0.72, 0.0, 1.0);

  static const fast = Duration(milliseconds: 120);
  static const normal = Duration(milliseconds: 280);
  static const slow = Duration(milliseconds: 450);
}

/// Deformación elástica al arrastrar más allá de un límite.
///
/// `offset = (0.55 * x * d) / (d + 0.55 * x)` — se aproxima asintóticamente a
/// `0.55 * d` en lugar de seguir 1:1 al dedo.
double rubberBand(double x, double d, {double c = 0.55}) {
  if (d <= 0) return 0;
  final ax = x.abs();
  final v = (c * ax * d) / (d + c * ax);
  return x.isNegative ? -v : v;
}

/// Elongación del eje arrastrado (máx. +8 %).
double stretchPulled(double offset, double d) {
  if (d <= 0) return 1.0;
  return 1.0 + (offset.abs() / d * 0.18).clamp(0.0, 0.08);
}

/// Compresión del eje perpendicular (máx. −4 %, efecto Poisson).
double stretchPerpendicular(double offset, double d) {
  if (d <= 0) return 1.0;
  return 1.0 - (offset.abs() / d * 0.09).clamp(0.0, 0.04);
}

// OXYY — Paleta y tipografía base.
import 'package:flutter/cupertino.dart';

class OxyyColors {
  static const bg = Color(0xFF0A0A0C);
  static const surface = Color(0xFF141417);
  static const surfaceHigh = Color(0xFF1C1C21);
  static const accent = Color(0xFFF47521);
  static const accentSoft = Color(0xFFFFA45C);
  static const textPrimary = Color(0xFFF5F5F7);
  static const textSecondary = Color(0xFF8E8E93);
  static const separator = Color(0xFF26262B);
  static const danger = Color(0xFFFF453A);
  static const success = Color(0xFF32D74B);

  // Gradientes de acento usados en estadísticas / wrapped.
  static const gradientHot = [Color(0xFFF47521), Color(0xFFFF3D71)];
  static const gradientCool = [Color(0xFF5AC8FA), Color(0xFF7A5CFF)];
  static const gradientLime = [Color(0xFF32D74B), Color(0xFF00C7BE)];
  static const gradientNight = [Color(0xFF1C1C21), Color(0xFF0A0A0C)];
}

/// Texto con la tipografía y el color por defecto de la app.
Text oxText(
  String s, {
  double size = 15,
  FontWeight weight = FontWeight.w400,
  Color color = OxyyColors.textPrimary,
  TextAlign? align,
  int? maxLines,
  double? height,
  double? letterSpacing,
}) =>
    Text(
      s,
      textAlign: align,
      maxLines: maxLines,
      overflow: maxLines == null ? null : TextOverflow.ellipsis,
      style: TextStyle(
        fontSize: size,
        fontWeight: weight,
        color: color,
        height: height,
        letterSpacing: letterSpacing,
        decoration: TextDecoration.none,
      ),
    );

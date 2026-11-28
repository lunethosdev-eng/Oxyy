// OXYY — Una única superficie Liquid Glass, sobria y consistente.
import 'dart:ui';

import 'package:flutter/material.dart';

import '../state/app_state.dart';

class LiquidGlass extends StatelessWidget {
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
    this.enableSpecular = false,
    this.enableChromatic = false,
    this.elevation = 0,
    this.saturation = 1.0,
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
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final radius = borderRadius ?? BorderRadius.circular(20);
    final enabled = app.glassEnabled;
    final surface = Container(
      padding: padding,
      decoration: BoxDecoration(
        color: (tintColor ?? Colors.white).withOpacity(
          enabled ? opacity.clamp(0.02, 0.24).toDouble() : 0.055,
        ),
        borderRadius: radius,
        border: Border.all(
          color: Colors.white.withOpacity(enabled ? 0.13 : 0.07),
          width: borderWidth,
        ),
      ),
      child: child,
    );

    return TweenAnimationBuilder<BorderRadius?>(
      tween: BorderRadiusTween(end: radius),
      duration: app.reduceMotion ? Duration.zero : const Duration(milliseconds: 300),
      curve: Curves.easeOutCubic,
      builder: (context, animatedRadius, _) {
        final currentRadius = animatedRadius ?? radius;
        final body = ClipRRect(
          borderRadius: currentRadius,
          child: enabled && blur > 0
              ? BackdropFilter(
                  filter: ImageFilter.blur(
                    sigmaX: blur.clamp(0, 24).toDouble(),
                    sigmaY: blur.clamp(0, 24).toDouble(),
                  ),
                  child: surface,
                )
              : surface,
        );
        return Container(
          margin: margin,
          decoration: BoxDecoration(
            borderRadius: currentRadius,
            boxShadow: elevation > 0
                ? [
                    BoxShadow(
                      color: Colors.black.withOpacity(0.18),
                      blurRadius: elevation * 1.5,
                      offset: Offset(0, elevation / 3),
                    ),
                  ]
                : null,
          ),
          child: body,
        );
      },
    );
  }
}

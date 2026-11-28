// OXYY — Nav flotante tipo píldora de cristal líquido.
//
// Estados:
//  * expandido  → cuatro destinos con etiqueta.
//  * compacto   → sección activa + avatar separado como gota de cristal.
//
// La transición NO cambia de widget: se interpolan los anchos dentro del mismo
// `LiquidGlass`, de modo que la píldora se estira/encoge como una gota.
import 'dart:ui' show lerpDouble;

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart' show Colors;
import 'package:flutter/physics.dart';

import '../state/app_state.dart';
import '../theme/motion.dart';
import '../theme/oxyy_colors.dart';
import 'liquid_glass.dart';

class NavDestination {
  const NavDestination(this.icon, this.activeIcon, this.label);
  final IconData icon;
  final IconData activeIcon;
  final String label;
}

const kNavDestinations = <NavDestination>[
  NavDestination(CupertinoIcons.house, CupertinoIcons.house_fill, 'Inicio'),
  NavDestination(CupertinoIcons.square_grid_2x2, CupertinoIcons.square_grid_2x2, 'Browse'),
  NavDestination(CupertinoIcons.search, CupertinoIcons.search, 'Buscar'),
  NavDestination(CupertinoIcons.person_crop_circle,
      CupertinoIcons.person_crop_circle_fill, 'Perfil'),
];

class GlassNavBar extends StatefulWidget {
  const GlassNavBar({
    super.key,
    required this.index,
    required this.collapsed,
    required this.onSelect,
  });

  final int index;
  final bool collapsed;
  final ValueChanged<int> onSelect;

  @override
  State<GlassNavBar> createState() => _GlassNavBarState();
}

class _GlassNavBarState extends State<GlassNavBar>
    with SingleTickerProviderStateMixin {
  late final AnimationController _t; // 0 = expandido, 1 = compacto
  bool? _lastCollapsed;

  @override
  void initState() {
    super.initState();
    _t = AnimationController.unbounded(vsync: this, value: widget.collapsed ? 1 : 0);
    _lastCollapsed = widget.collapsed;
  }

  @override
  void didUpdateWidget(covariant GlassNavBar old) {
    super.didUpdateWidget(old);
    if (_lastCollapsed != widget.collapsed) {
      _lastCollapsed = widget.collapsed;
      _sync(widget.collapsed);
    }
  }

  void _sync(bool collapsed) {
    _t.animateWith(SpringSimulation(
      OxyySpring.nav,
      _t.value,
      collapsed ? 1.0 : 0.0,
      0,
    ));
  }

  @override
  void dispose() {
    _t.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    return LayoutBuilder(builder: (context, constraints) {
      final width = constraints.maxWidth;
      const padH = 8.0;
      const gap = 4.0;
      const count = 4;
      final expandedItemW = (width - padH * 2 - gap * (count - 1)) / count;

      return AnimatedBuilder(
        animation: _t,
        builder: (context, _) {
          final t = _t.value.clamp(0.0, 1.0);
          final itemW = lerpDouble(expandedItemW, 0, t)!;
          final avatarW = lerpDouble(0, 44, t)!;
          final showLabels = t < 0.45;
          final gapNow = gap * (1 - t);

          final children = <Widget>[];
          for (var i = 0; i < kNavDestinations.length; i++) {
            final d = kNavDestinations[i];
            final pinned = i == 0 || i == 2; // Home + Search remain visible when compact.
            if (pinned) {
              children.add(_NavItem(
                destination: d,
                active: widget.index == i,
                width: lerpDouble(expandedItemW, 58, t)!,
                showLabel: showLabels,
                onTap: () => widget.onSelect(i),
              ));
            } else {
              children.add(SizedBox(
                width: itemW,
                child: ClipRect(
                  child: OverflowBox(
                    minWidth: expandedItemW,
                    maxWidth: expandedItemW,
                    alignment: Alignment.center,
                    child: Opacity(
                      opacity: (1 - t).clamp(0.0, 1.0),
                      child: IgnorePointer(
                        ignoring: t > 0.5,
                        child: _NavItem(
                          destination: d,
                          active: widget.index == i,
                          width: expandedItemW,
                          showLabel: true,
                          onTap: () => widget.onSelect(i),
                        ),
                      ),
                    ),
                  ),
                ),
              ));
            }
            if (i != kNavDestinations.length - 1) {
              children.add(SizedBox(width: gapNow));
            }
          }

          // Perfil se desprende como una gota de cristal al compactar la barra.
          children.add(
            SizedBox(
              width: avatarW,
              child: ClipRect(
                child: OverflowBox(
                  minWidth: 44,
                  maxWidth: 44,
                  alignment: Alignment.center,
                  child: Opacity(
                    opacity: t.clamp(0.0, 1.0),
                    child: IgnorePointer(
                      ignoring: t < 0.5,
                      child: GestureDetector(
                        onTap: () => widget.onSelect(3),
                        child: _NavAvatar(asset: app.avatarAsset, remoteUrl: app.avatarUrl, selected: widget.index == 3),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          );

          return LiquidGlass(
            borderRadius: BorderRadius.circular(999),
            blur: 28,
            opacity: 0.14,
            borderWidth: 0.9,
            elevation: 18,
            padding: const EdgeInsets.symmetric(horizontal: padH, vertical: 7),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: children,
            ),
          );
        },
      );
    });
  }
}

class _NavItem extends StatefulWidget {
  const _NavItem({
    required this.destination,
    required this.active,
    required this.width,
    required this.showLabel,
    required this.onTap,
  });

  final NavDestination destination;
  final bool active;
  final double width;
  final bool showLabel;
  final VoidCallback onTap;

  @override
  State<_NavItem> createState() => _NavItemState();
}

class _NavItemState extends State<_NavItem> with SingleTickerProviderStateMixin {
  late final AnimationController _bounce;

  @override
  void initState() {
    super.initState();
    _bounce = AnimationController.unbounded(vsync: this, value: 0);
  }

  @override
  void didUpdateWidget(covariant _NavItem old) {
    super.didUpdateWidget(old);
    if (widget.active && !old.active) {
      _bounce.value = 1;
      _bounce.animateWith(
        SpringSimulation(OxyySpring.bouncy, 1, 0, 0),
      );
    }
  }

  @override
  void dispose() {
    _bounce.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final d = widget.destination;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: widget.onTap,
      child: AnimatedBuilder(
        animation: _bounce,
        builder: (context, _) {
          final b = _bounce.value.clamp(0.0, 1.3);
          return AnimatedContainer(
            duration: const Duration(milliseconds: 220),
            curve: OxyySpring.bezierInteractive,
            width: widget.width,
            height: 46,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(999),
              color: widget.active
                  ? OxyyColors.accent.withOpacity(0.20)
                  : const Color(0x00000000),
              border: Border.all(
                color: widget.active
                    ? OxyyColors.accent.withOpacity(0.42)
                    : const Color(0x00000000),
                width: 1,
              ),
            ),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Transform.translate(
                  offset: Offset(0, -3 * b),
                  child: Transform.scale(
                    scale: 1 + 0.12 * b,
                    child: Icon(
                      widget.active ? d.activeIcon : d.icon,
                      size: 20,
                      color: widget.active
                          ? OxyyColors.accentSoft
                          : OxyyColors.textSecondary,
                    ),
                  ),
                ),
                if (widget.showLabel) ...[
                  const SizedBox(height: 2),
                  Text(
                    d.label,
                    maxLines: 1,
                    overflow: TextOverflow.clip,
                    style: TextStyle(
                      fontSize: 9.5,
                      height: 1.0,
                      fontWeight:
                          widget.active ? FontWeight.w700 : FontWeight.w500,
                      color: widget.active
                          ? OxyyColors.accentSoft
                          : OxyyColors.textSecondary,
                    ),
                  ),
                ],
              ],
            ),
          );
        },
      ),
    );
  }
}

class _NavAvatar extends StatelessWidget {
  const _NavAvatar({required this.asset, this.remoteUrl, this.selected = false});
  final String asset;
  final String? remoteUrl;
  final bool selected;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 38,
      height: 38,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        border: Border.all(color: selected ? OxyyColors.accentSoft : Colors.white.withOpacity(0.22), width: selected ? 2 : 1.4),
        boxShadow: [
          BoxShadow(
            color: OxyyColors.accent.withOpacity(0.28),
            blurRadius: 12,
            spreadRadius: -2,
          ),
        ],
      ),
      child: ClipOval(
        child: remoteUrl != null && remoteUrl!.startsWith('http')
            ? Image.network(remoteUrl!, fit: BoxFit.cover, errorBuilder: (_, __, ___) => Image.asset(asset, fit: BoxFit.cover))
            : Image.asset(
          remoteUrl != null && remoteUrl!.isNotEmpty ? remoteUrl! : asset,
          fit: BoxFit.cover,
          errorBuilder: (_, __, ___) => const ColoredBox(
            color: OxyyColors.surfaceHigh,
            child: Icon(CupertinoIcons.person_fill,
                color: OxyyColors.textSecondary, size: 18),
          ),
        ),
      ),
    );
  }
}

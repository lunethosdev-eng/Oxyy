// OXYY — Perfil: banner, avatar, insignias, ajustes de cristal y accesos a
// Match y Estadísticas.
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart' show Colors;

import '../data/catalog.dart';
import '../data/models.dart';
import '../state/app_state.dart';
import '../state/shell_state.dart';
import '../theme/oxyy_colors.dart';
import '../widgets/liquid_button.dart';
import 'match_screen.dart';
import 'stats_screen.dart';
import 'friends_screen.dart';
import 'settings_screen.dart';
import '../ui/downloads_screen.dart';
import 'party_screen.dart';

class ProfileScreen extends StatelessWidget {
  const ProfileScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final stats = computeStats(s.history);
    final unlocked = kBadges.where((b) => s.watched >= b.goal).length;

    return NotificationListener<ScrollNotification>(
      onNotification: (notification) {
        if (notification.metrics.axis == Axis.vertical && notification is ScrollUpdateNotification) {
          ShellScope.maybeOf(context)?.onScrollDelta(notification.scrollDelta ?? 0);
        }
        return false;
      },
      child: CustomScrollView(
      physics: const BouncingScrollPhysics(
          parent: AlwaysScrollableScrollPhysics()),
      slivers: [
        // ── Banner + avatar ────────────────────────────────────────────
        SliverToBoxAdapter(
          child: SizedBox(
            height: 232,
            child: Stack(
              clipBehavior: Clip.none,
              children: [
                Positioned(
                  top: 0,
                  left: 0,
                  right: 0,
                  height: 186,
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      s.bannerUrl != null && s.bannerUrl!.startsWith('http')
                          ? Image.network(s.bannerUrl!, fit: BoxFit.cover, errorBuilder: (_, __, ___) => Image.asset(s.bannerAsset, fit: BoxFit.cover))
                          : Image.asset(s.bannerUrl != null && s.bannerUrl!.isNotEmpty ? s.bannerUrl! : s.bannerAsset, fit: BoxFit.cover, errorBuilder: (_, __, ___) => const ColoredBox(color: OxyyColors.surfaceHigh)),
                      const DecoratedBox(
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            begin: Alignment.topCenter,
                            end: Alignment.bottomCenter,
                            colors: [Color(0x44000000), Color(0xFF0A0A0C)],
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                Positioned(
                  top: MediaQuery.paddingOf(context).top + 8,
                  right: 16,
                  child: LiquidButton(
                    radius: 14,
                    color: const Color(0x99000000),
                    padding:
                        const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
                    onPressed: () => _pickBanner(context, s),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(CupertinoIcons.photo, size: 13, color: Colors.white),
                        const SizedBox(width: 6),
                        Text('Cambiar', style: const TextStyle(fontSize: 12.5)),
                      ],
                    ),
                  ),
                ),
                Positioned(
                  left: 20,
                  bottom: 0,
                  child: GestureDetector(
                    onTap: () => _pickAvatar(context, s),
                    child: Container(
                      width: 92,
                      height: 92,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        border: Border.all(color: OxyyColors.bg, width: 5),
                        boxShadow: [
                          BoxShadow(
                            color: OxyyColors.accent.withOpacity(0.35),
                            blurRadius: 20,
                            spreadRadius: -4,
                          ),
                        ],
                      ),
                      child: ClipOval(
                        child: s.avatarUrl != null && s.avatarUrl!.startsWith('http')
                            ? Image.network(s.avatarUrl!, fit: BoxFit.cover, errorBuilder: (_, __, ___) => Image.asset(s.avatarAsset, fit: BoxFit.cover))
                            : Image.asset(s.avatarUrl != null && s.avatarUrl!.isNotEmpty ? s.avatarUrl! : s.avatarAsset, fit: BoxFit.cover),
                      ),
                    ),
                  ),
                ),
                Positioned(
                  left: 124,
                  bottom: 26,
                  child: Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                    decoration: BoxDecoration(
                      color: OxyyColors.accent.withOpacity(0.20),
                      borderRadius: BorderRadius.circular(999),
                      border:
                          Border.all(color: OxyyColors.accent.withOpacity(0.45)),
                    ),
                    child: const Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(CupertinoIcons.camera_fill, size: 10, color: OxyyColors.accentSoft),
                        SizedBox(width: 4),
                        Text('Cambiar', style: TextStyle(fontSize: 9.5, fontWeight: FontWeight.w700, color: OxyyColors.accentSoft)),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),

        SliverPadding(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 140),
          sliver: SliverList(
            delegate: SliverChildListDelegate([
              oxText(s.username.isEmpty ? 'Invitado' : s.username,
                  size: 26, weight: FontWeight.w800, letterSpacing: -0.5),
              const SizedBox(height: 2),
              oxText(s.nickname.isEmpty ? (s.registered ? 'Cuenta conectada' : 'Sin sesión') : s.nickname,
                  size: 14, color: OxyyColors.textSecondary),
              const SizedBox(height: 16),
              if (s.syncing) const Padding(padding: EdgeInsets.only(bottom: 10), child: CupertinoActivityIndicator()),
              if (s.backendError != null) Padding(padding: const EdgeInsets.only(bottom: 10), child: Text(s.backendError!, style: const TextStyle(color: OxyyColors.danger, fontSize: 11))),
              if (s.passwordRecoveryRequired) Padding(padding: const EdgeInsets.only(bottom: 14), child: LiquidButton(expand: true, onPressed: () => _changePassword(context, s), child: const Center(child: Text('Establecer nueva contraseña', style: TextStyle(color: Colors.white, fontWeight: FontWeight.w700))))),

              // Mini métricas
              Row(
                children: [
                  _mini('${stats.hoursLabel}h', 'vistas'),
                  const SizedBox(width: 10),
                  _mini('${s.watched}', 'episodios'),
                  const SizedBox(width: 10),
                  _mini('${s.watchlist.length}', 'pendientes'),
                ],
              ),
              const SizedBox(height: 18),

              // Accesos rápidos
              Row(
                children: [
                  Expanded(
                    child: _Shortcut(
                      icon: CupertinoIcons.chart_bar_alt_fill,
                      label: 'Estadísticas',
                      colors: OxyyColors.gradientHot,
                      onTap: () => Navigator.of(context).push(
                        CupertinoPageRoute<void>(
                            builder: (_) => const StatsScreen()),
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: _Shortcut(
                      icon: CupertinoIcons.person_2_fill,
                      label: 'Match',
                      colors: OxyyColors.gradientCool,
                      onTap: () => Navigator.of(context).push(
                        CupertinoPageRoute<void>(
                            builder: (_) => const MatchScreen()),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              LiquidButton(expand: true, color: OxyyColors.surfaceHigh, onPressed: () => Navigator.of(context).push(CupertinoPageRoute<void>(builder: (_) => const FriendsScreen())), child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [const Icon(CupertinoIcons.person_2_fill, color: OxyyColors.accentSoft, size: 16), const SizedBox(width: 8), Text('Amigos · ${s.friends.length}', style: const TextStyle(color: OxyyColors.textPrimary, fontWeight: FontWeight.w700))])),
              const SizedBox(height: 24),

              // Datos
              const _Label('Mis datos'),
              const SizedBox(height: 8),
              _card([
                _row('Usuario', s.username),
                _row('Nickname', s.nickname),
                _row('Correo', s.email, last: true),
              ]),
              const SizedBox(height: 24),

              // Insignias
              Row(
                children: [
                  const _Label('Insignias y premios'),
                  const Spacer(),
                  Text('$unlocked/${kBadges.length}',
                      style: const TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                          color: OxyyColors.accent)),
                ],
              ),
              const SizedBox(height: 4),
              oxText('Episodios vistos: ${s.watched}',
                  size: 12, color: OxyyColors.textSecondary),
              const SizedBox(height: 12),
              Wrap(
                spacing: 12,
                runSpacing: 12,
                children: [
                  for (final b in kBadges)
                    _BadgeTile(badge: b, unlocked: s.watched >= b.goal),
                ],
              ),
              const SizedBox(height: 24),

              // Ajustes viven en una pantalla independiente.
              LiquidButton(
                expand: true,
                color: OxyyColors.surfaceHigh,
                onPressed: () => Navigator.of(context).push(CupertinoPageRoute<void>(builder: (_) => const SettingsScreen())),
                child: const Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                  Icon(CupertinoIcons.gearshape, size: 17, color: OxyyColors.textPrimary),
                  SizedBox(width: 9),
                  Text('Ajustes', style: TextStyle(color: OxyyColors.textPrimary, fontWeight: FontWeight.w700)),
                  Spacer(),
                  Icon(CupertinoIcons.chevron_right, size: 14, color: OxyyColors.textSecondary),
                ]),
              ),
              const SizedBox(height: 10),
              Row(children: [
                Expanded(child: _Shortcut(icon: CupertinoIcons.play_rectangle, label: 'Watch Party', colors: const [Color(0xFF25252A), Color(0xFF25252A)], onTap: () => Navigator.of(context).push(CupertinoPageRoute<void>(builder: (_) => const PartyScreen())))),
                const SizedBox(width: 10),
                Expanded(child: _Shortcut(icon: CupertinoIcons.arrow_down_to_line, label: 'Descargas', colors: const [Color(0xFF25252A), Color(0xFF25252A)], onTap: () => Navigator.of(context).push(CupertinoPageRoute<void>(builder: (_) => const DownloadsScreen())))),
              ]),
              const SizedBox(height: 18),

              LiquidButton(
                expand: true,
                color: OxyyColors.surfaceHigh,
                onPressed: () => showCupertinoDialog<void>(
                  context: context,
                  builder: (c) => CupertinoAlertDialog(
                    title: const Text('Borrar historial'),
                    content: const Text(
                        'Se eliminarán tus estadísticas de visualización. Esta acción no se puede deshacer.'),
                    actions: [
                      CupertinoDialogAction(
                        onPressed: () => Navigator.pop(c),
                        child: const Text('Cancelar'),
                      ),
                      CupertinoDialogAction(
                        isDestructiveAction: true,
                        onPressed: () {
                          Navigator.pop(c);
                          s.clearHistory();
                        },
                        child: const Text('Borrar'),
                      ),
                    ],
                  ),
                ),
                child: const Center(
                  child: Text('Borrar historial',
                      style: TextStyle(
                          fontSize: 14, color: OxyyColors.textSecondary)),
                ),
              ),
              const SizedBox(height: 12),
              LiquidButton(
                expand: true,
                color: OxyyColors.surfaceHigh,
                onPressed: () => showCupertinoDialog<void>(
                  context: context,
                  builder: (c) => CupertinoAlertDialog(
                    title: const Text('Cerrar sesión'),
                    content: const Text(
                        'Se cerrará la sesión de Supabase en este dispositivo.'),
                    actions: [
                      CupertinoDialogAction(
                        onPressed: () => Navigator.pop(c),
                        child: const Text('Cancelar'),
                      ),
                      CupertinoDialogAction(
                        isDestructiveAction: true,
                        onPressed: () {
                          Navigator.pop(c);
                          s.logout();
                        },
                        child: const Text('Cerrar sesión'),
                      ),
                    ],
                  ),
                ),
                child: const Center(
                  child: Text('Cerrar sesión',
                      style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                          color: OxyyColors.danger)),
                ),
              ),
            ]),
          ),
        ),
      ],
    ));
  }

  Future<void> _changePassword(BuildContext context, AppState s) async {
    final controller = TextEditingController();
    await showCupertinoDialog<void>(context: context, builder: (dialogContext) => CupertinoAlertDialog(
      title: const Text('Nueva contraseña'),
      content: Padding(padding: const EdgeInsets.only(top: 12), child: CupertinoTextField(controller: controller, obscureText: true, placeholder: 'Mínimo 8 caracteres')),
      actions: [
        CupertinoDialogAction(onPressed: () => Navigator.pop(dialogContext), child: const Text('Cancelar')),
        CupertinoDialogAction(onPressed: () async {
          try { await s.updatePassword(controller.text); if (dialogContext.mounted) Navigator.pop(dialogContext); }
          catch (e) { if (dialogContext.mounted) showCupertinoDialog<void>(context: dialogContext, builder: (errorContext) => CupertinoAlertDialog(content: Text(e.toString()), actions: [CupertinoDialogAction(onPressed: () => Navigator.pop(errorContext), child: const Text('OK'))])); }
        }, child: const Text('Guardar')),
      ],
    ));
    controller.dispose();
  }


  Future<void> _pickBanner(BuildContext context, AppState s) {
    return showCupertinoModalPopup<void>(
      context: context,
      builder: (ctx) => CupertinoPopupSurface(child: SafeArea(top: false, child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 18, 20, 24),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Text('Elige un banner', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: OxyyColors.textPrimary)),
          const SizedBox(height: 14),
          for (final pack in kAssetPacks) ...[
            Padding(padding: const EdgeInsets.only(bottom: 8), child: Text(pack.anime, style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: OxyyColors.accentSoft))),
            SizedBox(height: 92, child: ListView(scrollDirection: Axis.horizontal, children: [
              for (final asset in pack.banners) GestureDetector(onTap: () { s.setBanner(kBanners.indexOf(asset)); Navigator.pop(ctx); }, child: Container(width: 150, height: 84, margin: const EdgeInsets.only(right: 10), decoration: BoxDecoration(borderRadius: BorderRadius.circular(12), border: Border.all(color: kBanners.indexOf(asset) == s.bannerIndex ? OxyyColors.accent : OxyyColors.separator)), child: ClipRRect(borderRadius: BorderRadius.circular(11), child: Image.asset(asset, fit: BoxFit.cover)))),
            ])),
          ],
        ]),
      ))),
    );
  }

  Future<void> _pickAvatar(BuildContext context, AppState s) {
    return showCupertinoModalPopup<void>(
      context: context,
      builder: (ctx) => CupertinoPopupSurface(
        child: SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 18, 20, 24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('Elige tu avatar',
                    style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                        color: OxyyColors.textPrimary)),
                const SizedBox(height: 4),
                const Text(
                    'Los packs se agrupan por anime. Agrega más en '
                    'lib/data/asset_packs.dart.',
                    style: TextStyle(
                        fontSize: 11, color: OxyyColors.textSecondary)),
                const SizedBox(height: 16),
                // Un bloque por anime: así, cuando agregues más packs, el
                // selector se ordena solo y no hay que tocar esta pantalla.
                for (final pack in kAssetPacks) ...[
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Text(pack.anime,
                        style: const TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                            letterSpacing: 0.6,
                            color: OxyyColors.accentSoft)),
                  ),
                  Wrap(
                    spacing: 14,
                    runSpacing: 14,
                    children: [
                      for (final asset in pack.avatars)
                        Builder(builder: (context) {
                          final i = kAvatars.indexOf(asset);
                          return GestureDetector(
                            onTap: () {
                              s.setAvatar(i);
                              Navigator.pop(ctx);
                            },
                            child: Container(
                              width: 62,
                              height: 62,
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                border: Border.all(
                                  color: i == s.avatarIndex
                                      ? OxyyColors.accent
                                      : Colors.transparent,
                                  width: 2.4,
                                ),
                              ),
                              child: ClipOval(
                                child:
                                    Image.asset(asset, fit: BoxFit.cover),
                              ),
                            ),
                          );
                        }),
                    ],
                  ),
                  const SizedBox(height: 18),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _mini(String value, String label) => Expanded(
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 12),
          decoration: BoxDecoration(
            color: Colors.white.withOpacity(0.05),
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: Colors.white.withOpacity(0.08)),
          ),
          child: Column(
            children: [
              Text(value,
                  style: const TextStyle(
                      fontSize: 17,
                      fontWeight: FontWeight.w800,
                      color: OxyyColors.textPrimary)),
              Text(label,
                  style: const TextStyle(
                      fontSize: 10, color: OxyyColors.textSecondary)),
            ],
          ),
        ),
      );

  Widget _row(String label, String value, {bool last = false}) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 13),
        decoration: BoxDecoration(
          border: last
              ? null
              : Border(
                  bottom:
                      BorderSide(color: Colors.white.withOpacity(0.06))),
        ),
        child: Row(
          children: [
            oxText(label, size: 14, color: OxyyColors.textSecondary),
            const SizedBox(width: 16),
            Expanded(
                child: oxText(value.isEmpty ? '—' : value,
                    size: 14, align: TextAlign.right, maxLines: 1)),
          ],
        ),
      );

  Widget _card(List<Widget> children) => Container(
        decoration: BoxDecoration(
          color: OxyyColors.surface.withOpacity(0.72),
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: Colors.white.withOpacity(0.08)),
        ),
        child: Column(children: children),
      );
}

class _Label extends StatelessWidget {
  const _Label(this.text);
  final String text;

  @override
  Widget build(BuildContext context) => Text(text,
      style: const TextStyle(
          fontSize: 16,
          fontWeight: FontWeight.w800,
          color: OxyyColors.textPrimary));
}

class _Shortcut extends StatelessWidget {
  const _Shortcut({
    required this.icon,
    required this.label,
    required this.colors,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final List<Color> colors;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(20),
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [
              colors.first.withOpacity(0.24),
              colors.last.withOpacity(0.16),
            ],
          ),
          border: Border.all(color: Colors.white.withOpacity(0.10)),
        ),
        child: Row(
          children: [
            Container(
              width: 34,
              height: 34,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(11),
                gradient: LinearGradient(colors: colors),
              ),
              child: Icon(icon, size: 17, color: Colors.white),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Text(label,
                  style: const TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                      color: OxyyColors.textPrimary)),
            ),
          ],
        ),
      ),
    );
  }
}

class _BadgeTile extends StatelessWidget {
  const _BadgeTile({required this.badge, required this.unlocked});
  final AchievementBadge badge;
  final bool unlocked;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 104,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: unlocked
            ? OxyyColors.accent.withOpacity(0.14)
            : Colors.white.withOpacity(0.04),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(
          color: unlocked
              ? OxyyColors.accent.withOpacity(0.40)
              : Colors.white.withOpacity(0.07),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(
            badge.icon,
            size: 22,
            color: unlocked ? OxyyColors.accentSoft : OxyyColors.textSecondary,
          ),
          const SizedBox(height: 8),
          Text(
            badge.title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w700,
              color: unlocked
                  ? OxyyColors.textPrimary
                  : OxyyColors.textSecondary,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            unlocked ? badge.desc : '${badge.goal} eps',
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
                fontSize: 9.5, height: 1.25, color: OxyyColors.textSecondary),
          ),
        ],
      ),
    );
  }
}

// OXYY — Estadísticas calculadas exclusivamente desde el historial real.
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart' show Colors;
import 'package:flutter/services.dart';

import '../data/catalog.dart';
import '../data/models.dart';
import '../state/app_state.dart';
import '../theme/oxyy_colors.dart';
import '../widgets/liquid_button.dart';
import '../widgets/liquid_glass.dart';
import '../widgets/oxyy_bits.dart';

class StatsScreen extends StatelessWidget {
  const StatsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final s = computeStats(app.history);

    return CupertinoPageScaffold(
      backgroundColor: OxyyColors.bg,
      child: CustomScrollView(
        physics: const BouncingScrollPhysics(),
        slivers: [
          CupertinoSliverNavigationBar(
            backgroundColor: OxyyColors.bg.withOpacity(0.86),
            border: null,
            largeTitle: const Text('Tu resumen'),
            previousPageTitle: 'Inicio',
          ),
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 40),
            sliver: SliverList(
              delegate: SliverChildListDelegate([
                if (app.history.isEmpty)
                  const _EmptyStatsCard()
                else
                  _WrappedCard(stats: s, name: app.displayName),
                const SizedBox(height: 16),
                Row(
                  children: [
                    Expanded(
                      child: _Metric(
                        label: 'Horas vistas',
                        value: s.hoursLabel,
                        icon: CupertinoIcons.time,
                        colors: OxyyColors.gradientHot,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: _Metric(
                        label: 'Episodios',
                        value: '${s.episodes}',
                        icon: CupertinoIcons.play_rectangle,
                        colors: OxyyColors.gradientCool,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      child: _Metric(
                        label: 'Títulos',
                        value: '${s.uniqueTitles}',
                        icon: CupertinoIcons.square_stack,
                        colors: OxyyColors.gradientLime,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: _Metric(
                        label: 'Racha actual',
                        value: '${s.streak} d',
                        icon: CupertinoIcons.flame,
                        colors: OxyyColors.gradientHot,
                      ),
                    ),
                  ],
                ),
                if (app.history.isNotEmpty) ...[
                const SizedBox(height: 20),
                _Section(
                  title: 'Últimos 7 días',
                  child: MiniBarChart(values: s.byDay),
                ),
                const SizedBox(height: 16),
                _Section(
                  title: 'Géneros favoritos',
                  child: Column(
                    children: [
                      for (final e in s.byGenre.take(5))
                        _RankRow(
                          rank: s.byGenre.indexOf(e) + 1,
                          label: e.key,
                          value: e.value,
                          max: s.byGenre.first.value,
                          colors: OxyyColors.gradientHot,
                        ),
                    ],
                  ),
                ),
                const SizedBox(height: 16),
                _Section(
                  title: 'Estudios más vistos',
                  child: Column(
                    children: [
                      for (final e in s.byStudio.take(5))
                        _RankRow(
                          rank: s.byStudio.indexOf(e) + 1,
                          label: e.key,
                          value: e.value,
                          max: s.byStudio.first.value,
                          colors: OxyyColors.gradientCool,
                          suffix: 'min',
                        ),
                    ],
                  ),
                ),
                const SizedBox(height: 16),
                _Section(
                  title: 'Rachas',
                  child: Row(
                    children: [
                      Expanded(
                        child: _StreakBox(
                          label: 'Actual',
                          days: s.streak,
                          active: true,
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: _StreakBox(
                          label: 'Récord',
                          days: s.longestStreak,
                          active: false,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 22),
                LiquidButton(
                  expand: true,
                  onPressed: () async {
                    final text = 'Mi resumen en Oxyy: ${s.hoursLabel}h vistas, '
                        '${s.episodes} episodios, racha de ${s.streak} días. '
                        'Género favorito: ${s.favoriteGenre}.';
                    await Clipboard.setData(ClipboardData(text: text));
                    if (!context.mounted) return;
                    showCupertinoDialog<void>(
                      context: context,
                      builder: (c) => CupertinoAlertDialog(
                        title: const Text('Resumen copiado'),
                        content: Text(text),
                        actions: [
                          CupertinoDialogAction(
                            isDefaultAction: true,
                            onPressed: () => Navigator.pop(c),
                            child: const Text('OK'),
                          ),
                        ],
                      ),
                    );
                  },
                  child: const Center(
                    child: Text('Compartir resumen',
                        style: TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w700,
                            color: Colors.white)),
                  ),
                ),
                ],
              ]),
            ),
          ),
        ],
      ),
    );
  }
}

class _EmptyStatsCard extends StatelessWidget {
  const _EmptyStatsCard();

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(22),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(28),
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            OxyyColors.accent.withOpacity(0.20),
            const Color(0xFF7A5CFF).withOpacity(0.16),
          ],
        ),
        border: Border.all(color: Colors.white.withOpacity(0.12)),
      ),
      child: const Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('TU RESUMEN EN OXYY',
              style: TextStyle(
                  fontSize: 10.5, letterSpacing: 2,
                  fontWeight: FontWeight.w800,
                  color: OxyyColors.textSecondary)),
          SizedBox(height: 10),
          Text('Tu historia comienza aquí',
              style: TextStyle(
                  fontSize: 22, fontWeight: FontWeight.w900,
                  color: OxyyColors.textPrimary)),
          SizedBox(height: 6),
          Text(
            'Todavía no hay episodios completados. Cuando termines de ver contenido, tus estadísticas reales aparecerán aquí.',
            style: TextStyle(
                fontSize: 12.5, height: 1.45,
                color: OxyyColors.textSecondary),
          ),
        ],
      ),
    );
  }
}

class _WrappedCard extends StatelessWidget {
  const _WrappedCard({required this.stats, required this.name});
  final WatchStats stats;
  final String name;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(22),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(28),
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFFF47521), Color(0xFFFF3D71), Color(0xFF7A5CFF)],
        ),
        boxShadow: [
          BoxShadow(
            color: OxyyColors.accent.withOpacity(0.30),
            blurRadius: 28,
            spreadRadius: -8,
            offset: const Offset(0, 12),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'TU RESUMEN EN OXYY',
            style: TextStyle(
              fontSize: 10.5,
              letterSpacing: 2,
              fontWeight: FontWeight.w800,
              color: Colors.white.withOpacity(0.80),
            ),
          ),
          const SizedBox(height: 10),
          Text(
            name.isEmpty ? 'Tu resumen' : name,
            style: const TextStyle(
              fontSize: 26,
              fontWeight: FontWeight.w900,
              letterSpacing: -0.8,
              color: Colors.white,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            'Has visto ${stats.hoursLabel} horas de anime en ${stats.uniqueTitles} títulos.',
            style: TextStyle(
              fontSize: 13,
              height: 1.4,
              color: Colors.white.withOpacity(0.92),
            ),
          ),
          const SizedBox(height: 18),
          Row(
            children: [
              _pill('${stats.episodes} eps'),
              const SizedBox(width: 8),
              _pill(stats.favoriteGenre),
              const SizedBox(width: 8),
              _pill('${stats.streak} días'),
            ],
          ),
        ],
      ),
    );
  }

  Widget _pill(String t) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 5),
        decoration: BoxDecoration(
          color: Colors.white.withOpacity(0.22),
          borderRadius: BorderRadius.circular(999),
          border: Border.all(color: Colors.white.withOpacity(0.30)),
        ),
        child: Text(t,
            style: const TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w700,
                color: Colors.white)),
      );
}

class _Metric extends StatelessWidget {
  const _Metric({
    required this.label,
    required this.value,
    required this.icon,
    required this.colors,
  });

  final String label;
  final String value;
  final IconData icon;
  final List<Color> colors;

  @override
  Widget build(BuildContext context) {
    return LiquidGlass(
      borderRadius: BorderRadius.circular(22),
      blur: 18,
      opacity: 0.10,
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 32,
            height: 32,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(10),
              gradient: LinearGradient(colors: colors),
            ),
            child: Icon(icon, size: 16, color: Colors.white),
          ),
          const SizedBox(height: 12),
          Text(value,
              style: const TextStyle(
                  fontSize: 24,
                  fontWeight: FontWeight.w800,
                  color: OxyyColors.textPrimary)),
          Text(label,
              style: const TextStyle(
                  fontSize: 11, color: OxyyColors.textSecondary)),
        ],
      ),
    );
  }
}

class _Section extends StatelessWidget {
  const _Section({required this.title, required this.child});
  final String title;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return LiquidGlass(
      borderRadius: BorderRadius.circular(24),
      blur: 18,
      opacity: 0.08,
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title,
              style: const TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                  color: OxyyColors.textPrimary)),
          const SizedBox(height: 14),
          child,
        ],
      ),
    );
  }
}

class _RankRow extends StatelessWidget {
  const _RankRow({
    required this.rank,
    required this.label,
    required this.value,
    required this.max,
    required this.colors,
    this.suffix = '',
  });

  final int rank;
  final String label;
  final int value;
  final int max;
  final List<Color> colors;
  final String suffix;

  @override
  Widget build(BuildContext context) {
    final ratio = max <= 0 ? 0.0 : (value / max).clamp(0.0, 1.0);
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              SizedBox(
                width: 18,
                child: Text('$rank',
                    style: const TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w800,
                        color: OxyyColors.accentSoft)),
              ),
              Expanded(
                child: Text(label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                        fontSize: 12.5, color: OxyyColors.textPrimary)),
              ),
              Text('$value$suffix',
                  style: const TextStyle(
                      fontSize: 11, color: OxyyColors.textSecondary)),
            ],
          ),
          const SizedBox(height: 6),
          ClipRRect(
            borderRadius: BorderRadius.circular(999),
            child: SizedBox(
              height: 5,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  const ColoredBox(color: OxyyColors.surfaceHigh),
                  FractionallySizedBox(
                    alignment: Alignment.centerLeft,
                    widthFactor: ratio,
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(colors: colors),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _StreakBox extends StatelessWidget {
  const _StreakBox({
    required this.label,
    required this.days,
    required this.active,
  });
  final String label;
  final int days;
  final bool active;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(18),
        color: active
            ? OxyyColors.accent.withOpacity(0.16)
            : Colors.white.withOpacity(0.05),
        border: Border.all(
          color: active
              ? OxyyColors.accent.withOpacity(0.40)
              : Colors.white.withOpacity(0.08),
        ),
      ),
      child: Column(
        children: [
          Icon(CupertinoIcons.flame,
              size: 20,
              color: active ? OxyyColors.accentSoft : OxyyColors.textSecondary),
          const SizedBox(height: 6),
          Text('$days',
              style: const TextStyle(
                  fontSize: 22,
                  fontWeight: FontWeight.w800,
                  color: OxyyColors.textPrimary)),
          Text('$label · días',
              style: const TextStyle(
                  fontSize: 10.5, color: OxyyColors.textSecondary)),
        ],
      ),
    );
  }
}

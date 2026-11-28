// OXYY — Inicio: hero con banner, fila "Match" automática, stats teaser,
// tendencias y continuar viendo. El scroll alimenta el colapso de la nav.
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart' show Colors;

import '../data/catalog.dart';
import '../data/models.dart';
import '../state/app_state.dart';
import '../state/shell_state.dart';
import '../theme/oxyy_colors.dart';
import '../widgets/anime_card.dart';
import '../widgets/liquid_button.dart';
import '../widgets/liquid_glass.dart';
import '../widgets/oxyy_bits.dart';
import 'match_screen.dart';
import 'stats_screen.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key, required this.onOpenAnime});

  final ValueChanged<Anime> onOpenAnime;

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  final _scroll = ScrollController();
  double _lastOffset = 0;

  @override
  void initState() {
    super.initState();
    _scroll.addListener(_onScroll);
  }

  void _onScroll() {
    final shell = ShellScope.maybeOf(context);
    if (shell == null) return;
    final d = _scroll.offset - _lastOffset;
    _lastOffset = _scroll.offset;
    shell.onScrollDelta(d);
  }

  @override
  void dispose() {
    _scroll.removeListener(_onScroll);
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final shell = ShellScope.of(context);
    final stats = computeStats(app.history);
    final match = app.bestMatch;

    return CustomScrollView(
      controller: _scroll,
      physics: const BouncingScrollPhysics(),
      slivers: [
        // ── Header / hero ───────────────────────────────────────────────
        SliverToBoxAdapter(
          child: _Hero(
            app: app,
            collapsed: shell.collapsed,
            onAvatar: () => shell.select(4),
          ),
        ),

        // ── Match automático ───────────────────────────────────────────
        if (match != null)
          SliverToBoxAdapter(
            child: StaggeredEntrance(
              index: 0,
              enabled: !app.reduceMotion,
              child: _MatchTeaser(
                match: match,
                onTap: () => Navigator.of(context).push(
                  CupertinoPageRoute<void>(
                    builder: (_) => const MatchScreen(),
                  ),
                ),
              ),
            ),
          ),

        // ── Stats teaser ───────────────────────────────────────────────
        SliverToBoxAdapter(
          child: StaggeredEntrance(
            index: 1,
            enabled: !app.reduceMotion,
            child: _StatsTeaser(
              stats: stats,
              onTap: () => Navigator.of(context).push(
                CupertinoPageRoute<void>(builder: (_) => const StatsScreen()),
              ),
            ),
          ),
        ),

        // ── Continuar viendo ───────────────────────────────────────────
        if (kContinue.isNotEmpty) ...[
          const SliverToBoxAdapter(
            child: SectionHeader(title: 'Continuar viendo'),
          ),
          SliverToBoxAdapter(
            child: SizedBox(
              height: 232,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                physics: const BouncingScrollPhysics(),
                padding: const EdgeInsets.symmetric(horizontal: 20),
                itemCount: kContinue.length,
                separatorBuilder: (_, __) => const SizedBox(width: 12),
                itemBuilder: (context, i) => AnimeCard(
                  anime: kContinue[i],
                  width: 138,
                  showProgress: true,
                  onTap: () => widget.onOpenAnime(kContinue[i]),
                ),
              ),
            ),
          ),
        ],

        // ── Tendencias ─────────────────────────────────────────────────
        const SliverToBoxAdapter(
          child: SectionHeader(title: 'Tendencias', subtitle: 'Esta semana'),
        ),
        SliverToBoxAdapter(
          child: SizedBox(
            height: 232,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              physics: const BouncingScrollPhysics(),
              padding: const EdgeInsets.symmetric(horizontal: 20),
              itemCount: kTrending.length,
              separatorBuilder: (_, __) => const SizedBox(width: 12),
              itemBuilder: (context, i) => AnimeCard(
                anime: kTrending[i],
                width: 138,
                onTap: () => widget.onOpenAnime(kTrending[i]),
              ),
            ),
          ),
        ),

        // ── Géneros ────────────────────────────────────────────────────
        const SliverToBoxAdapter(
          child: SectionHeader(title: 'Explora por género'),
        ),
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20),
            child: Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final g in kGenres)
                  GlassChip(
                    label: g,
                    onTap: () => ShellScope.of(context).select(1),
                  ),
              ],
            ),
          ),
        ),

        // ── Espacio para la nav flotante ───────────────────────────────
        const SliverToBoxAdapter(child: SizedBox(height: 130)),
      ],
    );
  }
}

class _Hero extends StatelessWidget {
  const _Hero({
    required this.app,
    required this.collapsed,
    required this.onAvatar,
  });

  final AppState app;
  final bool collapsed;
  final VoidCallback onAvatar;

  @override
  Widget build(BuildContext context) {
    final featured = kTrending.first;
    return SizedBox(
      height: 430,
      child: Stack(
        fit: StackFit.expand,
        children: [
          Image.asset(
            app.bannerAsset,
            fit: BoxFit.cover,
            errorBuilder: (_, __, ___) => const ColoredBox(
              color: OxyyColors.surfaceHigh,
            ),
          ),
          const DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [
                  Color(0xCC000000),
                  Color(0x22000000),
                  Color(0xFF0A0A0C),
                ],
                stops: [0.0, 0.45, 1.0],
              ),
            ),
          ),
          SafeArea(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          oxText('oxyy',
                              size: 26,
                              weight: FontWeight.w900,
                              letterSpacing: -1),
                          oxText('.',
                              size: 26,
                              weight: FontWeight.w900,
                              color: OxyyColors.accent),
                        ],
                      ),
                      const Spacer(),
                      // El avatar del header se desvanece cuando la nav
                      // compacta: la foto "viaja" hacia la píldora inferior.
                      AnimatedOpacity(
                        duration: const Duration(milliseconds: 220),
                        opacity: collapsed ? 0 : 1,
                        child: IgnorePointer(
                          ignoring: collapsed,
                          child: GestureDetector(
                            onTap: onAvatar,
                            child: Container(
                              width: 40,
                              height: 40,
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                border: Border.all(
                                  color: Colors.white.withOpacity(0.30),
                                  width: 1.5,
                                ),
                              ),
                              child: ClipOval(
                                child: Image.asset(app.avatarAsset,
                                    fit: BoxFit.cover),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const Spacer(),
                  LiquidGlass(
                    borderRadius: BorderRadius.circular(22),
                    blur: 18,
                    opacity: 0.10,
                    padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Hola, ${app.displayName.isEmpty ? 'otaku' : app.displayName}',
                          style: const TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w600,
                            color: OxyyColors.accentSoft,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          featured.title,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 24,
                            height: 1.1,
                            fontWeight: FontWeight.w800,
                            letterSpacing: -0.6,
                            color: OxyyColors.textPrimary,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          '${featured.genre} · ${featured.year} · ${featured.episodes} eps',
                          style: const TextStyle(
                            fontSize: 11.5,
                            color: OxyyColors.textSecondary,
                          ),
                        ),
                        const SizedBox(height: 14),
                        Row(
                          children: [
                            LiquidButton(
                              onPressed: () {},
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 20, vertical: 11),
                              child: const Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(CupertinoIcons.play_fill,
                                      size: 13, color: Colors.white),
                                  SizedBox(width: 7),
                                  Text('Ver ahora',
                                      style: TextStyle(
                                          fontSize: 13.5,
                                          fontWeight: FontWeight.w700,
                                          color: Colors.white)),
                                ],
                              ),
                            ),
                            const SizedBox(width: 10),
                            GestureDetector(
                              onTap: () => app.toggleWatchlist(featured.title),
                              child: Container(
                                width: 42,
                                height: 42,
                                decoration: BoxDecoration(
                                  shape: BoxShape.circle,
                                  color: Colors.white.withOpacity(0.10),
                                  border: Border.all(
                                      color: Colors.white.withOpacity(0.18)),
                                ),
                                child: Icon(
                                  app.isPending(featured.title)
                                      ? CupertinoIcons.checkmark
                                      : CupertinoIcons.add,
                                  size: 18,
                                  color: OxyyColors.textPrimary,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 18),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _MatchTeaser extends StatelessWidget {
  const _MatchTeaser({required this.match, required this.onTap});
  final CatalogMatch match;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 0),
      child: GestureDetector(
        onTap: onTap,
        child: LiquidGlass(
          borderRadius: BorderRadius.circular(24),
          blur: 22,
          opacity: 0.12,
          padding: const EdgeInsets.all(16),
          child: Row(
            children: [
              StatRing(
                value: match.score,
                size: 62,
                stroke: 7,
                colors: OxyyColors.gradientCool,
                center: Text(
                  '${match.percent}%',
                  style: const TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w800,
                    color: OxyyColors.textPrimary,
                  ),
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        const Icon(CupertinoIcons.person_2_fill,
                            size: 13, color: OxyyColors.accentSoft),
                        const SizedBox(width: 5),
                        Text(
                          'Match con ${match.friend.name}',
                          style: const TextStyle(
                            fontSize: 13.5,
                            fontWeight: FontWeight.w700,
                            color: OxyyColors.textPrimary,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 3),
                    Text(
                      match.shared.isEmpty
                          ? 'Todavía no coinciden. Añade más a pendientes.'
                          : '${match.shared.length} series que ambos quieren ver',
                      style: const TextStyle(
                        fontSize: 11.5,
                        color: OxyyColors.textSecondary,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: [
                        for (final t in match.shared.take(2))
                          Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 8, vertical: 3),
                            decoration: BoxDecoration(
                              color: Colors.white.withOpacity(0.08),
                              borderRadius: BorderRadius.circular(999),
                            ),
                            child: Text(
                              t,
                              style: const TextStyle(
                                fontSize: 10,
                                color: OxyyColors.textPrimary,
                              ),
                            ),
                          ),
                      ],
                    ),
                  ],
                ),
              ),
              const Icon(CupertinoIcons.chevron_right,
                  size: 15, color: OxyyColors.textSecondary),
            ],
          ),
        ),
      ),
    );
  }
}

class _StatsTeaser extends StatelessWidget {
  const _StatsTeaser({required this.stats, required this.onTap});
  final WatchStats stats;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 12, 20, 0),
      child: GestureDetector(
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(24),
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [
                OxyyColors.accent.withOpacity(0.22),
                const Color(0xFF7A5CFF).withOpacity(0.18),
              ],
            ),
            border: Border.all(color: Colors.white.withOpacity(0.12)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Row(
                children: <Widget>[
                  Icon(CupertinoIcons.chart_bar_alt_fill,
                      size: 15, color: OxyyColors.accentSoft),
                  SizedBox(width: 6),
                  Text('Tu resumen',
                      style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                          color: OxyyColors.textPrimary)),
                  Spacer(),
                  Icon(CupertinoIcons.chevron_right,
                      size: 14, color: OxyyColors.textSecondary),
                ],
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  _stat('${stats.hoursLabel}h', 'vistas'),
                  _divider(),
                  _stat('${stats.episodes}', 'episodios'),
                  _divider(),
                  _stat('${stats.streak}', 'racha'),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _stat(String value, String label) => Expanded(
        child: Column(
          children: [
            Text(value,
                style: const TextStyle(
                    fontSize: 20,
                    fontWeight: FontWeight.w800,
                    color: OxyyColors.textPrimary)),
            Text(label,
                style: const TextStyle(
                    fontSize: 10.5, color: OxyyColors.textSecondary)),
          ],
        ),
      );

  Widget _divider() => Container(
        width: 1,
        height: 26,
        color: Colors.white.withOpacity(0.12),
      );
}

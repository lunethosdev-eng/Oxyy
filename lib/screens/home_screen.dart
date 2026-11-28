// OXYY — Inicio: hero, resumen real y acceso al catálogo.
// No presenta tendencias ni progreso sin datos de una fuente real.
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart' show Colors;

import '../data/catalog.dart';
import '../data/models.dart';
import '../engine/catalog_search.dart';
import '../widgets/anime_card.dart';
import '../state/app_state.dart';
import '../state/shell_state.dart';
import '../theme/oxyy_colors.dart';
import '../widgets/liquid_button.dart';
import '../widgets/liquid_glass.dart';
import '../widgets/oxyy_bits.dart';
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
  final _catalog = CatalogSearchService();
  List<Anime> _featured = [];
  bool _featuredLoading = true;
  String? _featuredError;

  @override
  void initState() {
    super.initState();
    _scroll.addListener(_onScroll);
    _loadFeatured();
  }

  Future<void> _loadFeatured() async {
    try {
      final items = await _catalog.popular(limit: 12);
      if (mounted) setState(() { _featured = items; _featuredLoading = false; });
    } catch (e) {
      if (mounted) setState(() { _featuredError = e.toString().replaceFirst('Exception: ', ''); _featuredLoading = false; });
    }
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
    _catalog.close();
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final shell = ShellScope.of(context);
    final stats = computeStats(app.history);

    return CustomScrollView(
      controller: _scroll,
      physics: const BouncingScrollPhysics(),
      slivers: [
        // ── Header / hero ───────────────────────────────────────────────
        SliverToBoxAdapter(
          child: _Hero(
            app: app,
            collapsed: shell.collapsed,
            onAvatar: () => shell.select(3),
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

        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 26, 20, 10),
            child: Row(children: [
              const Expanded(child: Text('Populares ahora', style: TextStyle(color: OxyyColors.textPrimary, fontSize: 19, fontWeight: FontWeight.w800))),
              CupertinoButton(padding: EdgeInsets.zero, onPressed: () => ShellScope.of(context).select(1), child: const Text('Ver todo', style: TextStyle(color: OxyyColors.accentSoft, fontSize: 12))),
            ]),
          ),
        ),
        SliverToBoxAdapter(
          child: SizedBox(
            height: 245,
            child: _featuredLoading
                ? const Center(child: CupertinoActivityIndicator())
                : _featured.isEmpty
                    ? Padding(padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text(_featuredError ?? 'No se pudo cargar el catálogo. Intenta de nuevo en Browse.', style: const TextStyle(color: OxyyColors.textSecondary, fontSize: 12)), CupertinoButton(padding: EdgeInsets.zero, onPressed: () { setState(() { _featuredLoading = true; _featuredError = null; }); _loadFeatured(); }, child: const Text('Reintentar', style: TextStyle(color: OxyyColors.accentSoft, fontSize: 12))) ]))
                    : ListView.separated(
                        padding: const EdgeInsets.symmetric(horizontal: 20),
                        scrollDirection: Axis.horizontal,
                        itemCount: _featured.length,
                        separatorBuilder: (_, __) => const SizedBox(width: 12),
                        itemBuilder: (_, i) => AnimeCard(anime: _featured[i], width: 132, onTap: () => widget.onOpenAnime(_featured[i])),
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
                    onTap: () => ShellScope.of(context).select(2),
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
    return SizedBox(
      height: 430,
      child: Stack(
        fit: StackFit.expand,
        children: [
          app.bannerUrl != null && app.bannerUrl!.startsWith('http')
              ? Image.network(app.bannerUrl!, fit: BoxFit.cover, errorBuilder: (_, __, ___) => Image.asset(app.bannerAsset, fit: BoxFit.cover))
              : Image.asset(
            app.bannerUrl ?? app.bannerAsset,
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
                  Color(0x99000000),
                  Color(0x33000000),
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
                                child: app.avatarUrl != null && app.avatarUrl!.startsWith('http')
                                    ? Image.network(app.avatarUrl!, fit: BoxFit.cover, errorBuilder: (_, __, ___) => Image.asset(app.avatarAsset, fit: BoxFit.cover))
                                    : Image.asset(app.avatarUrl != null && app.avatarUrl!.isNotEmpty ? app.avatarUrl! : app.avatarAsset, fit: BoxFit.cover),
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
                    blur: 10,
                    opacity: 0.06,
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
                        const Text(
                          'Tu próximo anime empieza aquí',
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 24,
                            height: 1.1,
                            fontWeight: FontWeight.w800,
                            letterSpacing: -0.6,
                            color: OxyyColors.textPrimary,
                          ),
                        ),
                        const SizedBox(height: 4),
                        const Text(
                          'Explora el catálogo y encuentra algo para ver.',
                          style: TextStyle(
                            fontSize: 11.5,
                            color: OxyyColors.textSecondary,
                          ),
                        ),
                        const SizedBox(height: 14),
                        Row(
                          children: [
                            LiquidButton(
                              onPressed: () => ShellScope.of(context).select(1),
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 20, vertical: 11),
                              child: const Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(CupertinoIcons.search,
                                      size: 13, color: Colors.white),
                                  SizedBox(width: 7),
                                  Text('Explorar catálogo',
                                      style: TextStyle(
                                          fontSize: 13.5,
                                          fontWeight: FontWeight.w700,
                                          color: Colors.white)),
                                ],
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
              if (stats.episodes == 0)
                const Text(
                  'Aún no hay actividad. Tus estadísticas aparecerán aquí después de ver episodios.',
                  style: TextStyle(
                      fontSize: 12, height: 1.4,
                      color: OxyyColors.textSecondary),
                )
              else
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

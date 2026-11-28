// OXYY — Shell principal.
// ----------------------------------------------------------------------------
//  · Mantiene el índice de pestaña y el colapso de la nav (ShellState).
//  · Apila las 5 secciones con un cross-fade corto + un leve desplazamiento
//    vertical (nunca cambia el árbol, así se conserva el scroll de cada una).
//  · La nav flotante es una píldora de Liquid Glass a 18 px sobre el safe area.
// ----------------------------------------------------------------------------
import 'package:flutter/cupertino.dart';

import '../data/models.dart';
import '../state/app_state.dart';
import '../state/shell_state.dart';
import '../theme/oxyy_colors.dart';
import '../ui/downloads_screen.dart';
import '../ui/source_picker.dart';
import '../widgets/glass_nav_bar.dart';
import 'anime_detail_screen.dart';
import 'home_screen.dart';
import 'party_screen.dart';
import 'profile_screen.dart';
import 'search_screen.dart';

class MainShell extends StatefulWidget {
  const MainShell({super.key});

  @override
  State<MainShell> createState() => _MainShellState();
}

class _MainShellState extends State<MainShell>
    with SingleTickerProviderStateMixin {
  final _shell = ShellState();
  late final AnimationController _fade;

  @override
  void initState() {
    super.initState();
    _fade = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 260),
      value: 1,
    );
  }

  @override
  void dispose() {
    _fade.dispose();
    _shell.dispose();
    super.dispose();
  }

  void _open(Anime anime) {
    Navigator.of(context).push(CupertinoPageRoute<void>(
      builder: (_) => AnimeDetailScreen(
        anime: anime,
        onOpenRelated: _open,
        onPlayEpisode: (episode) {
          final app = AppScope.of(context);
          final resumeAt = app.resumePosition(anime.id, episode.number);
          showSourcePicker(
            context,
            title: anime.title,
            posterUrl: anime.cover,
            episodeLabel: 'Episodio ${episode.number} · ${episode.title}',
            searchQuery: '${anime.title} episodio ${episode.number}',
            animeId: anime.id,
            episodeNumber: episode.number,
            resumeAt: resumeAt,
            initialWatched: app.watchedDuration(anime.id, episode.number),
            onProgress: (sessionId, position, duration, watchedDelta, completed) => app.savePlayback(
              sessionId: sessionId, anime: anime, episode: episode.number,
              position: position, duration: duration, watchedDelta: watchedDelta, completed: completed,
            ),
          );
        },
      ),
    ));
  }

  void _select(int i) {
    if (i == _shell.index) {
      _shell.expand();
      return;
    }
    _shell.select(i);
    _shell.expand();
    _fade
      ..value = 0
      ..forward();
  }

  @override
  Widget build(BuildContext context) {
    final bottomInset = MediaQuery.paddingOf(context).bottom;

    return ShellScope(
      state: _shell,
      child: AnimatedBuilder(
        animation: _shell,
        builder: (context, _) {
          return CupertinoPageScaffold(
            backgroundColor: OxyyColors.bg,
            child: Stack(
              children: <Widget>[
                // ── Contenido de la pestaña activa ──────────────────────────
                Positioned.fill(
                  child: FadeTransition(
                    opacity: CurvedAnimation(
                      parent: _fade,
                      curve: Curves.easeOutCubic,
                    ),
                    child: SlideTransition(
                      position: Tween<Offset>(
                        begin: const Offset(0, 0.012),
                        end: Offset.zero,
                      ).animate(CurvedAnimation(
                        parent: _fade,
                        curve: Curves.easeOutCubic,
                      )),
                      child: _body(),
                    ),
                  ),
                ),

                // ── Nav flotante ────────────────────────────────────────────
                Positioned(
                  left: 16,
                  right: 16,
                  bottom: bottomInset + 18,
                  child: GlassNavBar(
                    index: _shell.index,
                    collapsed: _shell.collapsed,
                    onSelect: _select,
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  Widget _body() {
    // IndexedStack conserva el estado (scroll, controladores) de cada sección
    // sin reconstruirla al volver.
    return IndexedStack(
      index: _shell.index,
      children: <Widget>[
        HomeScreen(onOpenAnime: _open),
        SearchScreen(onOpenAnime: _open),
        const PartyScreen(),
        const DownloadsScreen(),
        const ProfileScreen(),
      ],
    );
  }
}

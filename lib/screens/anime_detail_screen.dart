// OXYY — Ficha de catálogo y episodios reales. Los streams se resuelven aparte.
import 'package:flutter/cupertino.dart';

import '../data/models.dart';
import '../engine/catalog_search.dart';
import '../state/app_state.dart';
import '../theme/oxyy_colors.dart';

class AnimeDetailScreen extends StatefulWidget {
  const AnimeDetailScreen({super.key, required this.anime, required this.onPlayEpisode, required this.onOpenRelated});
  final Anime anime;
  final ValueChanged<CatalogEpisode> onPlayEpisode;
  final ValueChanged<Anime> onOpenRelated;
  @override
  State<AnimeDetailScreen> createState() => _AnimeDetailScreenState();
}

class _AnimeDetailScreenState extends State<AnimeDetailScreen> {
  final _catalog = CatalogSearchService();
  AnimeCatalogDetail? _detail;
  List<CatalogEpisode> _episodes = [];
  bool _loading = true;
  bool _loadingEpisodes = false;
  bool _hasMore = true;
  String? _error;
  int _page = 1;

  @override
  void initState() { super.initState(); _load(); }
  @override
  void dispose() { _catalog.close(); super.dispose(); }

  Future<void> _load() async {
    try {
      final detail = await _catalog.details(widget.anime);
      if (!mounted) return;
      setState(() { _detail = detail; _loading = false; });
      await _loadEpisodes();
    } catch (e) {
      if (mounted) setState(() { _error = e.toString(); _loading = false; });
    }
  }

  Future<void> _loadEpisodes() async {
    final id = widget.anime.malId;
    if (id == null || _loadingEpisodes || !_hasMore) return;
    setState(() => _loadingEpisodes = true);
    try {
      final page = await _catalog.episodes(id, page: _page);
      if (!mounted) return;
      setState(() {
        _episodes.addAll(page);
        _hasMore = page.length >= 100;
        _page++;
        _loadingEpisodes = false;
      });
    } catch (e) {
      if (mounted) setState(() { _loadingEpisodes = false; _error = e.toString(); });
    }
  }

  @override
  Widget build(BuildContext context) {
    final anime = _detail?.anime ?? widget.anime;
    final detail = _detail;
    final app = AppScope.of(context);
    return CupertinoPageScaffold(
      backgroundColor: OxyyColors.bg,
      child: SafeArea(
        bottom: false,
        child: CustomScrollView(slivers: [
          SliverToBoxAdapter(child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 18),
            child: Row(children: [
              CupertinoButton(padding: EdgeInsets.zero, onPressed: () => Navigator.of(context).pop(), child: const Icon(CupertinoIcons.back, color: OxyyColors.textPrimary)),
              const SizedBox(width: 8), Expanded(child: Text(anime.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700, color: OxyyColors.textPrimary))),
            ]),
          )),
          SliverToBoxAdapter(child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20),
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              ClipRRect(borderRadius: BorderRadius.circular(16), child: SizedBox(width: 124, height: 178, child: anime.cover == null ? Container(color: OxyyColors.surfaceHigh, child: const Icon(CupertinoIcons.film, color: OxyyColors.textSecondary)) : Image.network(anime.cover!, fit: BoxFit.cover, errorBuilder: (_, __, ___) => Container(color: OxyyColors.surfaceHigh, child: const Icon(CupertinoIcons.film, color: OxyyColors.textSecondary))))),
              const SizedBox(width: 16),
              Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(anime.title, style: const TextStyle(fontSize: 19, height: 1.15, fontWeight: FontWeight.w800, color: OxyyColors.textPrimary)),
                const SizedBox(height: 9),
                if (detail?.score != null) _meta('★ ${detail!.score!.toStringAsFixed(2)} / 10'),
                if (detail?.year != null) _meta('${detail!.year} · ${detail.season}'),
                if (detail?.episodesTotal != null) _meta('${detail!.episodesTotal} episodios'),
                if (detail?.status.isNotEmpty == true) _meta(detail!.status),
                if (detail?.studios.isNotEmpty == true) _meta(detail!.studios.join(', ')),
              ])),
            ]),
          )),
          SliverToBoxAdapter(child: Padding(padding: const EdgeInsets.fromLTRB(20, 18, 20, 0), child: Row(children: [
            Expanded(child: CupertinoButton.filled(padding: const EdgeInsets.symmetric(vertical: 11), onPressed: app.registered ? () async { try { await app.toggleFavorite(anime); if (mounted) setState(() {}); } catch (e) { if (mounted) showCupertinoDialog<void>(context: context, builder: (_) => CupertinoAlertDialog(title: const Text('No se pudo guardar'), content: Text(e.toString()), actions: [CupertinoDialogAction(onPressed: () => Navigator.pop(context), child: const Text('Aceptar'))])); } } : null, child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [Icon(app.favorites.contains(anime.id) ? CupertinoIcons.heart_fill : CupertinoIcons.heart, size: 16), const SizedBox(width: 7), Text(app.favorites.contains(anime.id) ? 'En favoritos' : 'Favorito')]))),
            const SizedBox(width: 10),
            Expanded(child: CupertinoButton(padding: const EdgeInsets.symmetric(vertical: 11), color: OxyyColors.surfaceHigh, onPressed: app.registered ? () async { try { await app.toggleWatchlist(anime.title, animeId: anime.id, posterUrl: anime.cover, animeUrl: anime.url); if (mounted) setState(() {}); } catch (e) { if (mounted) showCupertinoDialog<void>(context: context, builder: (_) => CupertinoAlertDialog(title: const Text('No se pudo guardar'), content: Text(e.toString()), actions: [CupertinoDialogAction(onPressed: () => Navigator.pop(context), child: const Text('Aceptar'))])); } } : null, child: Text(app.isPending(anime.title) ? 'En mi lista' : 'Ver después', style: const TextStyle(color: OxyyColors.textPrimary)))),
          ]))),
          SliverToBoxAdapter(child: Padding(padding: const EdgeInsets.fromLTRB(20, 22, 20, 0), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            _heading('Sinopsis'),
            const SizedBox(height: 8),
            Text(detail?.synopsis.isNotEmpty == true ? detail!.synopsis : (anime.synopsis.isNotEmpty ? anime.synopsis : 'Sinopsis no disponible.'), style: const TextStyle(fontSize: 13, height: 1.55, color: OxyyColors.textSecondary)),
            if (detail?.genres.isNotEmpty == true) ...[
              const SizedBox(height: 14),
              Wrap(spacing: 7, runSpacing: 7, children: detail!.genres.map((g) => _chip(g)).toList()),
            ],
          ]))),
          SliverToBoxAdapter(child: Padding(padding: const EdgeInsets.fromLTRB(20, 24, 20, 10), child: _heading('Temporadas y relacionados'))),
          if (detail?.relations.isNotEmpty == true)
            SliverList(delegate: SliverChildBuilderDelegate((context, i) {
              final r = detail!.relations[i];
              return Padding(padding: const EdgeInsets.fromLTRB(20, 5, 20, 5), child: CupertinoButton(padding: EdgeInsets.zero, onPressed: () => widget.onOpenRelated(Anime(title: r.title, malId: r.id, url: r.url)), child: Container(padding: const EdgeInsets.all(13), decoration: BoxDecoration(color: OxyyColors.surface.withOpacity(.65), borderRadius: BorderRadius.circular(14)), child: Row(children: [Expanded(child: Text(r.title, style: const TextStyle(color: OxyyColors.textPrimary, fontWeight: FontWeight.w600))), Text(r.relation, style: const TextStyle(color: OxyyColors.textSecondary, fontSize: 11)), const SizedBox(width: 6), const Icon(CupertinoIcons.chevron_right, color: OxyyColors.textSecondary, size: 13)]))));
            }, childCount: detail!.relations.length))
          else
            const SliverToBoxAdapter(child: Padding(padding: EdgeInsets.symmetric(horizontal: 20), child: Text('El catálogo no registra temporadas relacionadas para este título.', style: TextStyle(color: OxyyColors.textSecondary, fontSize: 12)))),
          SliverToBoxAdapter(child: Padding(padding: const EdgeInsets.fromLTRB(20, 24, 20, 10), child: Row(children: [Expanded(child: _heading('Episodios')), if (detail?.episodesTotal != null) Text('${_episodes.length}/${detail!.episodesTotal}', style: const TextStyle(color: OxyyColors.textSecondary, fontSize: 11))]))),
          if (_loading && _detail == null)
            const SliverToBoxAdapter(child: Center(child: Padding(padding: EdgeInsets.all(24), child: CupertinoActivityIndicator())))
          else if (_error != null && _detail == null)
            SliverToBoxAdapter(child: Padding(padding: const EdgeInsets.all(20), child: Text(_error!, style: const TextStyle(color: OxyyColors.textSecondary))))
          else if (_episodes.isEmpty)
            const SliverToBoxAdapter(child: Padding(padding: EdgeInsets.all(20), child: Text('No hay episodios disponibles en el catálogo.', style: TextStyle(color: OxyyColors.textSecondary))))
          else
            SliverList(delegate: SliverChildBuilderDelegate((context, i) {
              final ep = _episodes[i];
              return CupertinoButton(padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 5), onPressed: () => widget.onPlayEpisode(ep), child: Container(padding: const EdgeInsets.all(13), decoration: BoxDecoration(color: OxyyColors.surface.withOpacity(.62), borderRadius: BorderRadius.circular(14)), child: Row(children: [Container(width: 34, height: 34, alignment: Alignment.center, decoration: BoxDecoration(color: OxyyColors.accent.withOpacity(.15), borderRadius: BorderRadius.circular(10)), child: Text('${ep.number}', style: const TextStyle(color: OxyyColors.accentSoft, fontWeight: FontWeight.w800))), const SizedBox(width: 12), Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text(ep.title, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(color: OxyyColors.textPrimary, fontWeight: FontWeight.w600, fontSize: 12)), if (ep.aired != null) Text(ep.aired!, style: const TextStyle(color: OxyyColors.textSecondary, fontSize: 10))])), const Icon(CupertinoIcons.play_circle, color: OxyyColors.accentSoft)])));
            }, childCount: _episodes.length)),
          SliverToBoxAdapter(child: Padding(padding: const EdgeInsets.fromLTRB(20, 12, 20, 140), child: Column(children: [
            if (_loadingEpisodes) const CupertinoActivityIndicator(),
            if (_hasMore && !_loadingEpisodes) CupertinoButton(onPressed: _loadEpisodes, child: const Text('Cargar más episodios')),
            if (_error != null && _detail != null) Text(_error!, style: const TextStyle(color: OxyyColors.textSecondary, fontSize: 11)),
            const Text('La disponibilidad de reproducción depende de las fuentes configuradas en Oxyy.', textAlign: TextAlign.center, style: TextStyle(color: OxyyColors.textSecondary, fontSize: 11)),
          ]))),
        ]),
      ),
    );
  }

  Widget _meta(String text) => Padding(padding: const EdgeInsets.only(bottom: 6), child: Text(text, style: const TextStyle(color: OxyyColors.textSecondary, fontSize: 11)));
  Widget _heading(String text) => Text(text, style: const TextStyle(color: OxyyColors.textPrimary, fontSize: 15, fontWeight: FontWeight.w800));
  Widget _chip(String text) => Container(padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6), decoration: BoxDecoration(color: OxyyColors.surfaceHigh, borderRadius: BorderRadius.circular(99)), child: Text(text, style: const TextStyle(color: OxyyColors.textSecondary, fontSize: 10)));
}

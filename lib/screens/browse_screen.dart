import 'package:flutter/cupertino.dart';
import '../data/catalog.dart';
import '../data/models.dart';
import '../engine/catalog_search.dart';
import '../theme/oxyy_colors.dart';
import '../state/shell_state.dart';
import '../widgets/anime_card.dart';
import '../widgets/oxyy_bits.dart';

class BrowseScreen extends StatefulWidget {
  const BrowseScreen({super.key, required this.onOpenAnime});
  final ValueChanged<Anime> onOpenAnime;
  @override State<BrowseScreen> createState() => _BrowseScreenState();
}

class _BrowseScreenState extends State<BrowseScreen> {
  final _service = CatalogSearchService();
  final _scroll = ScrollController();
  double _lastOffset = 0;
  List<Anime> _items = [];
  bool _loading = true;
  String? _error;
  String _selected = 'Populares';
  @override void initState() { super.initState(); _scroll.addListener(_onScroll); _load(); }
  void _onScroll() { final shell = ShellScope.maybeOf(context); if (shell == null) return; final delta = _scroll.offset - _lastOffset; _lastOffset = _scroll.offset; shell.onScrollDelta(delta); }
  @override void dispose() { _scroll.removeListener(_onScroll); _scroll.dispose(); _service.close(); super.dispose(); }
  Future<void> _load([String? genre]) async {
    setState(() { _loading = true; _error = null; if (genre != null) _selected = genre; });
    try {
      final data = genre == null || genre == 'Populares' ? await _service.popular(limit: 24) : await _service.searchGenre(genre);
      if (mounted) setState(() { _items = data; _loading = false; });
    } catch (e) { if (mounted) setState(() { _error = e.toString(); _loading = false; }); }
  }
  @override Widget build(BuildContext context) => SafeArea(bottom: false, child: CustomScrollView(controller: _scroll, physics: const BouncingScrollPhysics(), slivers: [
    SliverToBoxAdapter(child: Padding(padding: const EdgeInsets.fromLTRB(20, 18, 20, 18), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      const Text('Browse', style: TextStyle(color: OxyyColors.textPrimary, fontSize: 32, fontWeight: FontWeight.w800, letterSpacing: -1)),
      const SizedBox(height: 6), const Text('Explora el catálogo de anime.', style: TextStyle(color: OxyyColors.textSecondary, fontSize: 13)),
      const SizedBox(height: 20),
      SizedBox(height: 38, child: ListView(scrollDirection: Axis.horizontal, children: [for (final g in ['Populares', ...kGenres]) Padding(padding: const EdgeInsets.only(right: 8), child: GlassChip(label: g, onTap: () => _load(g == 'Populares' ? null : g))) ])),
      const SizedBox(height: 20), Text(_selected, style: const TextStyle(color: OxyyColors.textPrimary, fontSize: 18, fontWeight: FontWeight.w700)),
    ]))),
    if (_loading) const SliverFillRemaining(child: Center(child: CupertinoActivityIndicator()))
    else if (_error != null) SliverFillRemaining(child: Center(child: Padding(padding: const EdgeInsets.all(24), child: Column(mainAxisSize: MainAxisSize.min, children: [Text(_error!, textAlign: TextAlign.center, style: const TextStyle(color: OxyyColors.textSecondary)), const SizedBox(height: 12), CupertinoButton(onPressed: () => _load(_selected == 'Populares' ? null : _selected), child: const Text('Reintentar'))]))))
    else if (_items.isEmpty) const SliverFillRemaining(child: Center(child: Text('No hay títulos para mostrar.', style: TextStyle(color: OxyyColors.textSecondary))))
    else SliverPadding(padding: const EdgeInsets.fromLTRB(20, 0, 20, 130), sliver: SliverGrid(delegate: SliverChildBuilderDelegate((context, i) => AnimeCard(anime: _items[i], width: double.infinity, onTap: () => widget.onOpenAnime(_items[i])), childCount: _items.length), gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(crossAxisCount: 2, mainAxisSpacing: 16, crossAxisSpacing: 14, childAspectRatio: 0.60))),
  ]));
}

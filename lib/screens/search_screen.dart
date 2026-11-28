// OXYY — Buscar: campo de cristal, chips de género y resultados en grid.
import 'dart:async';

import 'package:flutter/cupertino.dart';

import '../data/catalog.dart';
import '../data/models.dart';
import '../engine/catalog_search.dart';
import '../state/shell_state.dart';
import '../theme/oxyy_colors.dart';
import '../widgets/anime_card.dart';
import '../widgets/oxyy_bits.dart';

class SearchScreen extends StatefulWidget {
  const SearchScreen({super.key, required this.onOpenAnime});

  final ValueChanged<Anime> onOpenAnime;

  @override
  State<SearchScreen> createState() => _SearchScreenState();
}

class _SearchScreenState extends State<SearchScreen> {
  final _ctrl = TextEditingController();
  final _catalogSearch = CatalogSearchService();
  final _scroll = ScrollController();
  Timer? _debounce;
  String _query = '';
  bool _loading = false;
  String? _error;
  List<Anime> _results = [];
  List<Anime> _popular = [];
  bool _popularLoading = true;
  double _lastOffset = 0;

  @override
  void initState() {
    super.initState();
    _loadPopular();
    _scroll.addListener(() {
      final shell = ShellScope.maybeOf(context);
      if (shell == null) return;
      final d = _scroll.offset - _lastOffset;
      _lastOffset = _scroll.offset;
      shell.onScrollDelta(d);
    });
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _ctrl.dispose();
    _catalogSearch.close();
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _loadPopular() async {
    try {
      final items = await _catalogSearch.popular();
      if (mounted) setState(() { _popular = items; _popularLoading = false; });
    } catch (e) {
      if (mounted) setState(() { _error = e.toString().replaceFirst('Exception: ', ''); _popularLoading = false; });
    }
  }

  void _onChanged(String v) {
    _debounce?.cancel();
    setState(() {
      _query = v.trim();
      if (_query.isEmpty) {
        _results = [];
        _loading = false;
        _error = null;
      }
    });
    if (_query.isEmpty) return;
    _debounce = Timer(const Duration(milliseconds: 500), _run);
  }

  Future<void> _searchGenre(String genre) async {
    _debounce?.cancel();
    setState(() { _query = genre; _loading = true; _error = null; });
    try {
      final items = await _catalogSearch.searchGenre(genre);
      if (!mounted || _query != genre) return;
      setState(() { _results = items; _loading = false; });
    } catch (e) {
      if (mounted) setState(() { _error = e.toString().replaceFirst('Exception: ', ''); _loading = false; });
    }
  }

  Future<void> _run() async {
    final q = _query;
    setState(() { _loading = true; _error = null; });
    try {
      final r = await _catalogSearch.search(q);
      if (!mounted || q != _query) return;
      setState(() {
        _results = r;
        _error = null;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.toString().replaceFirst('Exception: ', '');
        _loading = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final typing = _query.isNotEmpty;
    return SafeArea(
      bottom: false,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            AnimatedSize(
              duration: const Duration(milliseconds: 280),
              curve: Curves.easeOutCubic,
              child: typing
                  ? const SizedBox(width: double.infinity)
                  : Padding(
                      padding: const EdgeInsets.only(top: 12, bottom: 14),
                      child: oxText('Buscar',
                          size: 34,
                          weight: FontWeight.w800,
                          letterSpacing: -0.8),
                    ),
            ),
            Padding(
              padding: EdgeInsets.only(top: typing ? 12 : 0),
              child: CupertinoSearchTextField(
                controller: _ctrl,
                placeholder: 'Anime, géneros…',
                style: const TextStyle(color: OxyyColors.textPrimary),
                placeholderStyle:
                    const TextStyle(color: OxyyColors.textSecondary),
                backgroundColor: OxyyColors.surface.withOpacity(0.72),
                itemColor: OxyyColors.textSecondary,
                onChanged: _onChanged,
              ),
            ),
            const SizedBox(height: 16),
            Expanded(child: _body(typing)),
          ],
        ),
      ),
    );
  }

  Widget _body(bool typing) {
    if (!typing) {
      return ListView(
        controller: _scroll,
        physics: const BouncingScrollPhysics(),
        children: [
          const Text('Géneros',
              style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 1,
                  color: OxyyColors.textSecondary)),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final g in kGenres)
                GlassChip(
                  label: g,
                  onTap: () {
                    _ctrl.text = g;
                    _searchGenre(g);
                  },
                ),
            ],
          ),
          const SizedBox(height: 26),
          const Text('Populares ahora', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, letterSpacing: 1, color: OxyyColors.textSecondary)),
          const SizedBox(height: 12),
          if (_popularLoading)
            const Padding(padding: EdgeInsets.all(24), child: Center(child: CupertinoActivityIndicator()))
          else if (_popular.isEmpty)
            Padding(padding: const EdgeInsets.all(20), child: Text(_error ?? 'No se pudo cargar el catálogo popular.', style: const TextStyle(color: OxyyColors.textSecondary, fontSize: 12)))
          else
            GridView.builder(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              itemCount: _popular.length,
              gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(crossAxisCount: 2, mainAxisSpacing: 16, crossAxisSpacing: 14, childAspectRatio: 0.60),
              itemBuilder: (_, i) => AnimeCard(anime: _popular[i], width: double.infinity, onTap: () => widget.onOpenAnime(_popular[i])),
            ),
          const SizedBox(height: 130),
        ],
      );
    }
    if (_loading) {
      return const Center(child: CupertinoActivityIndicator(radius: 14));
    }
    if (_error != null) {
      return Center(child: Padding(padding: const EdgeInsets.all(24), child: Column(mainAxisSize: MainAxisSize.min, children: [oxText(_error!, color: OxyyColors.textSecondary, align: TextAlign.center), const SizedBox(height: 12), CupertinoButton(onPressed: _run, child: const Text('Reintentar'))])));
    }
    if (_results.isEmpty) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(CupertinoIcons.search,
                size: 34, color: OxyyColors.textSecondary),
            const SizedBox(height: 10),
            oxText('Sin resultados', color: OxyyColors.textSecondary),
          ],
        ),
      );
    }
    return GridView.builder(
      controller: _scroll,
      physics: const BouncingScrollPhysics(),
      padding: const EdgeInsets.only(bottom: 130),
      itemCount: _results.length,
      gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: 2,
        mainAxisSpacing: 16,
        crossAxisSpacing: 14,
        childAspectRatio: 0.60,
      ),
      itemBuilder: (_, i) => AnimeCard(
        anime: _results[i],
        width: double.infinity,
        onTap: () => widget.onOpenAnime(_results[i]),
      ),
    );
  }
}

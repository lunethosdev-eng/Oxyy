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
  double _lastOffset = 0;

  @override
  void initState() {
    super.initState();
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

  Future<void> _run() async {
    final q = _query;
    setState(() => _loading = true);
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
        _error = e.toString();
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
                    _onChanged(g);
                  },
                ),
            ],
          ),
          const SizedBox(height: 26),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(18),
            decoration: BoxDecoration(
              color: OxyyColors.surface.withOpacity(0.55),
              borderRadius: BorderRadius.circular(20),
              border: Border.all(color: OxyyColors.separator),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  CatalogSearchConfig.isConfigured
                      ? 'Busca en tu catálogo'
                      : 'Catálogo sin configurar',
                  style: const TextStyle(
                      fontSize: 14, fontWeight: FontWeight.w700,
                      color: OxyyColors.textPrimary),
                ),
                const SizedBox(height: 6),
                Text(
                  CatalogSearchConfig.isConfigured
                      ? 'Escribe el nombre de un anime o selecciona un género.'
                      : 'Los títulos y las tendencias no se mostrarán con datos de demostración. Configura CATALOG_BASE para consultar una fuente real.',
                  style: const TextStyle(
                      fontSize: 12, height: 1.45,
                      color: OxyyColors.textSecondary),
                ),
              ],
            ),
          ),
          const SizedBox(height: 130),
        ],
      );
    }
    if (_loading) {
      return const Center(child: CupertinoActivityIndicator(radius: 14));
    }
    if (!CatalogSearchConfig.isConfigured) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: oxText(
            'El catálogo no está configurado. No se mostrarán resultados inventados.',
            color: OxyyColors.textSecondary,
            align: TextAlign.center,
          ),
        ),
      );
    }
    if (_error != null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: oxText(_error!,
              color: OxyyColors.textSecondary, align: TextAlign.center),
        ),
      );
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

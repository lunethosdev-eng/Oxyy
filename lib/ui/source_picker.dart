// ============================================================================
//  Oxyy · Selector de fuentes
// ----------------------------------------------------------------------------
//  Hoja modal que consulta el motor multi-proveedor en paralelo, muestra las
//  calidades/audios/subtítulos encontrados y permite:
//
//    · Reproducir la mejor variante (o cualquiera concreta) en el Xuper Player.
//    · Encolar cualquier variante en el gestor de descargas.
//    · Resolver manualmente una URL pegada (.m3u8 / .mp4 / .mpd o página).
//
//  Los errores de cada proveedor se muestran aislados: uno caído no impide
//  ver los resultados de los demás.
// ============================================================================

import 'dart:async';
import 'dart:ui' show ImageFilter;

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

import '../engine/downloader.dart';
import '../engine/models.dart';
import '../engine/providers.dart';
import '../theme/oxyy_colors.dart';
import 'player_screen.dart';

// Alias locales para no tocar el cuerpo existente.
const Color _surface = OxyyColors.surface;
const Color _surfaceHigh = OxyyColors.surfaceHigh;
const Color _accent = OxyyColors.accent;
const Color _textPrimary = OxyyColors.textPrimary;
const Color _textSecondary = OxyyColors.textSecondary;
const Color _separator = OxyyColors.separator;

/// Abre el selector de fuentes para [title].
Future<void> showSourcePicker(
  BuildContext context, {
  required String title,
  String? pageUrl,
  String? posterUrl,
  String? episodeLabel,
  String? searchQuery,
  String? animeId,
  int? episodeNumber,
  VoidCallback? onNextEpisode,
  String? nextEpisodeLabel,
  String? partyRoomId,
  bool partyHost = false,
  Duration? resumeAt,
  Duration initialWatched = Duration.zero,
  Future<void> Function(String sessionId, Duration position, Duration duration, Duration watchedDelta, bool completed)? onProgress,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    barrierColor: Colors.black.withOpacity(0.28),
    builder: (_) => _SourcePickerSheet(
      title: title,
      pageUrl: pageUrl,
      posterUrl: posterUrl,
      episodeLabel: episodeLabel,
      searchQuery: searchQuery,
      animeId: animeId,
      episodeNumber: episodeNumber,
      onNextEpisode: onNextEpisode,
      nextEpisodeLabel: nextEpisodeLabel,
      partyRoomId: partyRoomId,
      partyHost: partyHost,
      resumeAt: resumeAt,
      initialWatched: initialWatched,
      onProgress: onProgress,
    ),
  );
}

class _SourcePickerSheet extends StatefulWidget {
  const _SourcePickerSheet({
    required this.title,
    this.pageUrl,
    this.posterUrl,
    this.episodeLabel,
    this.searchQuery,
    this.animeId,
    this.episodeNumber,
    this.onNextEpisode,
    this.nextEpisodeLabel,
    this.partyRoomId,
    this.partyHost = false,
    this.resumeAt,
    this.initialWatched = Duration.zero,
    this.onProgress,
  });

  final String title;
  final String? pageUrl;
  final String? posterUrl;
  final String? episodeLabel;
  final String? searchQuery;
  final String? animeId;
  final int? episodeNumber;
  final VoidCallback? onNextEpisode;
  final String? nextEpisodeLabel;
  final String? partyRoomId;
  final bool partyHost;
  final Duration? resumeAt;
  final Duration initialWatched;
  final Future<void> Function(String sessionId, Duration position, Duration duration, Duration watchedDelta, bool completed)? onProgress;

  @override
  State<_SourcePickerSheet> createState() => _SourcePickerSheetState();
}

class _SourcePickerSheetState extends State<_SourcePickerSheet> {
  bool _loading = true;
  ProviderBatch? _batch;
  String? _error;
  final List<ProviderEvent> _events = <ProviderEvent>[];

  final TextEditingController _manualController = TextEditingController();
  bool _manualLoading = false;
  String? _manualError;

  @override
  void initState() {
    super.initState();
    _run();
  }

  @override
  void dispose() {
    _manualController.dispose();
    super.dispose();
  }

  Future<void> _run() async {
    setState(() {
      _loading = true;
      _error = null;
      _events.clear();
    });
    try {
      final batch = await ProviderRegistry.instance.extractForTitle(
        widget.searchQuery ?? widget.title,
        pageUrl: widget.pageUrl,
        onEvent: (event) {
          if (!mounted) return;
          setState(() => _events.add(event));
        },
      );
      if (!mounted) return;
      setState(() {
        _batch = batch;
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

  Future<void> _resolveManual() async {
    final raw = _manualController.text.trim();
    if (raw.isEmpty) return;
    setState(() {
      _manualLoading = true;
      _manualError = null;
    });
    try {
      final variants = await ProviderRegistry.instance.resolveUrl(raw);
      if (!mounted) return;
      if (variants.isEmpty) {
        setState(() {
          _manualLoading = false;
          _manualError = 'No se encontró ningún flujo reproducible';
        });
        return;
      }
      final episode = EpisodeStreams(
        title: widget.title,
        providerId: 'manual',
        providerName: 'Enlace manual',
        pageUrl: raw,
        variants: variants,
        subtitles: const <SubtitleTrack>[],
        warnings: const <String>[],
        fetchedAt: DateTime.now(),
      );
      setState(() {
        _manualLoading = false;
        _batch = ProviderBatch(
          results: <EpisodeStreams>[episode, ...?_batch?.results],
          errors: _batch?.errors ?? const <ProviderError>[],
          elapsed: _batch?.elapsed ?? Duration.zero,
        );
      });
      _play(variants.first, episode);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _manualLoading = false;
        _manualError = e.toString();
      });
    }
  }

  void _play(StreamVariant variant, EpisodeStreams episode) {
    final variants = episode.variants.isNotEmpty ? episode.variants : <StreamVariant>[variant];
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        fullscreenDialog: true,
        builder: (_) => XuperPlayerScreen(
          args: PlayerArgs(
            title: widget.title,
            animeId: widget.animeId,
            episodeNumber: widget.episodeNumber,
            subtitle: widget.episodeLabel ?? episode.title,
            posterUrl: widget.posterUrl,
            variants: variants,
            subtitles: episode.allSubtitles,
            onNextEpisode: widget.onNextEpisode,
            nextEpisodeLabel: widget.nextEpisodeLabel,
            partyRoomId: widget.partyRoomId,
            partyHost: widget.partyHost,
            startAt: widget.resumeAt,
            initialWatched: widget.initialWatched,
            onProgress: widget.onProgress,
          ),
        ),
      ),
    );
  }

  void _download(StreamVariant variant) {
    if (!DownloadManager.canDownload(variant)) {
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(
        const SnackBar(content: Text('Esta fuente no admite descarga local. Elige MP4 o HLS VOD.')),
      );
      return;
    }
    try {
      DownloadManager.instance.enqueue(
        title: widget.title,
        variant: variant,
        posterUrl: widget.posterUrl,
        animeId: widget.animeId,
        episodeNumber: widget.episodeNumber,
      );
    } catch (e) {
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(
        SnackBar(content: Text('No se pudo añadir la descarga: $e')),
      );
      return;
    }
    ScaffoldMessenger.maybeOf(context)?.showSnackBar(
      SnackBar(
        backgroundColor: _surfaceHigh,
        behavior: SnackBarBehavior.floating,
        content: Text(
          'Descarga añadida · ${variant.qualityLabel} · ${variant.audio.label}',
          style: const TextStyle(color: _textPrimary),
        ),
      ),
    );
  }

  StreamVariant? get _best {
    final batch = _batch;
    if (batch == null) return null;
    final variants = batch.allVariants;
    if (variants.isEmpty) return null;
    variants.sort((a, b) => b.sortKey.compareTo(a.sortKey));
    return variants.first;
  }

  @override
  Widget build(BuildContext context) {
    final height = MediaQuery.of(context).size.height;
    return ClipRRect(
      borderRadius: const BorderRadius.vertical(top: Radius.circular(38)),
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 30, sigmaY: 30),
        child: Container(
          height: height * 0.88,
          decoration: BoxDecoration(
            color: OxyyColors.surface.withOpacity(0.93),
            borderRadius: const BorderRadius.vertical(top: Radius.circular(38)),
            border: Border(
              top: BorderSide(color: Colors.white.withOpacity(0.14)),
            ),
          ),
          child: Column(
            children: <Widget>[
              const SizedBox(height: 10),
              Container(
                width: 38,
                height: 4.5,
                decoration: BoxDecoration(
                  color: Colors.white.withOpacity(0.22),
                  borderRadius: BorderRadius.circular(3),
                ),
              ),
              _buildHeader(),
              Divider(height: 1, color: Colors.white.withOpacity(0.08)),
              Expanded(child: _buildBody()),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildHeader() {
    final batch = _batch;
    final count = batch?.results.length ?? 0;
    final variants = batch?.allVariants.length ?? 0;
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 14, 16, 14),
      child: Row(
        children: <Widget>[
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                Text(
                  widget.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: _textPrimary,
                    fontSize: 18,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  _loading
                      ? 'Buscando fuentes en paralelo…'
                      : '$count fuentes · $variants variantes',
                  style: const TextStyle(color: _textSecondary, fontSize: 12),
                ),
              ],
            ),
          ),
          IconButton(
            onPressed: () => Navigator.of(context).maybePop(),
            icon: const Icon(CupertinoIcons.xmark, color: _textSecondary),
          ),
        ],
      ),
    );
  }

  Widget _buildBody() {
    if (_loading) return _buildLoading();
    if (_error != null) return _buildError();
    final batch = _batch;
    if (batch == null || (batch.results.isEmpty && batch.errors.isEmpty)) {
      return _buildEmpty();
    }
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 28),
      children: <Widget>[
        if (_best != null) _buildBestCard(_best!),
        const SizedBox(height: 14),
        _buildManualCard(),
        const SizedBox(height: 18),
        for (final episode in batch.results) ...<Widget>[
          _buildProviderSection(episode),
          const SizedBox(height: 16),
        ],
        if (batch.errors.isNotEmpty) _buildErrors(batch.errors),
      ],
    );
  }

  Widget _buildLoading() {
    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 18, 20, 28),
      children: <Widget>[
        const SizedBox(height: 6),
        const Center(
          child: CupertinoActivityIndicator(radius: 16, color: _accent),
        ),
        const SizedBox(height: 22),
        for (final event in _events)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Row(
              children: <Widget>[
                _phaseDot(event.phase),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    '${event.providerName} · ${event.message}',
                    style: const TextStyle(
                        color: _textSecondary, fontSize: 12.5),
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }

  Widget _phaseDot(ProviderPhase phase) {
    Color color;
    switch (phase) {
      case ProviderPhase.searching:
        color = const Color(0xFF5AC8FA);
        break;
      case ProviderPhase.extracting:
        color = _accent;
        break;
      case ProviderPhase.done:
        color = const Color(0xFF34C759);
        break;
      case ProviderPhase.error:
        color = const Color(0xFFFF453A);
        break;
    }
    return Container(
      width: 8,
      height: 8,
      decoration: BoxDecoration(color: color, shape: BoxShape.circle),
    );
  }

  Widget _buildError() {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(28),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            const Icon(CupertinoIcons.exclamationmark_triangle,
                color: _accent, size: 40),
            const SizedBox(height: 14),
            Text(
              _error!,
              textAlign: TextAlign.center,
              style: const TextStyle(color: _textSecondary, fontSize: 13),
            ),
            const SizedBox(height: 18),
            CupertinoButton(
              color: _accent,
              borderRadius: BorderRadius.circular(14),
              onPressed: _run,
              child: const Text('Reintentar'),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildEmpty() {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(28),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            const Icon(CupertinoIcons.search, color: _textSecondary, size: 38),
            const SizedBox(height: 14),
            const Text(
              'No se encontraron fuentes para este título.\n'
              'Pega una URL directa abajo para resolverla.',
              textAlign: TextAlign.center,
              style: TextStyle(color: _textSecondary, fontSize: 13),
            ),
            const SizedBox(height: 20),
            _buildManualCard(),
          ],
        ),
      ),
    );
  }

  Widget _buildBestCard(StreamVariant best) {
    return GestureDetector(
      onTap: () {
        final episode = _batch!.results.firstWhere(
          (e) => e.variants.any((v) => v.url == best.url),
          orElse: () => _batch!.results.first,
        );
        _play(best, episode);
      },
      child: Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          gradient: LinearGradient(
            colors: <Color>[
              _accent.withOpacity(0.26),
              _accent.withOpacity(0.08),
            ],
          ),
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: _accent.withOpacity(0.55)),
        ),
        child: Row(
          children: <Widget>[
            Container(
              width: 46,
              height: 46,
              decoration: const BoxDecoration(
                color: _accent,
                shape: BoxShape.circle,
              ),
              child: const Icon(CupertinoIcons.play_fill,
                  color: Colors.white, size: 20),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  const Text(
                    'Reproducir mejor calidad',
                    style: TextStyle(
                      color: _textPrimary,
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    '${best.qualityLabel} · ${best.audio.label} · ${best.providerName}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                        color: _textSecondary, fontSize: 11.5),
                  ),
                ],
              ),
            ),
            const Icon(CupertinoIcons.chevron_forward,
                color: _textSecondary, size: 18),
          ],
        ),
      ),
    );
  }

  Widget _buildManualCard() {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: _surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: _separator),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          const Text(
            'ENLACE MANUAL',
            style: TextStyle(
              color: _textSecondary,
              fontSize: 10.5,
              letterSpacing: 1.2,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 8),
          Row(
            children: <Widget>[
              Expanded(
                child: TextField(
                  controller: _manualController,
                  style: const TextStyle(color: _textPrimary, fontSize: 13),
                  decoration: InputDecoration(
                    hintText: 'https://…/playlist.m3u8',
                    hintStyle:
                        const TextStyle(color: _textSecondary, fontSize: 12),
                    isDense: true,
                    filled: true,
                    fillColor: _surfaceHigh,
                    contentPadding: const EdgeInsets.symmetric(
                        horizontal: 12, vertical: 11),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(11),
                      borderSide: BorderSide.none,
                    ),
                  ),
                  keyboardType: TextInputType.url,
                  textInputAction: TextInputAction.go,
                  onSubmitted: (_) => _resolveManual(),
                ),
              ),
              const SizedBox(width: 8),
              GestureDetector(
                onTap: _manualLoading ? null : _resolveManual,
                child: Container(
                  width: 44,
                  height: 42,
                  decoration: BoxDecoration(
                    color: _accent,
                    borderRadius: BorderRadius.circular(11),
                  ),
                  child: _manualLoading
                      ? const Padding(
                          padding: EdgeInsets.all(12),
                          child: CircularProgressIndicator(
                              strokeWidth: 2, color: Colors.white),
                        )
                      : const Icon(CupertinoIcons.arrow_right,
                          color: Colors.white, size: 18),
                ),
              ),
            ],
          ),
          if (_manualError != null)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(
                _manualError!,
                style: const TextStyle(
                    color: Color(0xFFFF453A), fontSize: 11.5),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildProviderSection(EpisodeStreams episode) {
    final variants = episode.sortedVariants;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Row(
          children: <Widget>[
            Container(
              width: 6,
              height: 6,
              decoration: const BoxDecoration(
                  color: _accent, shape: BoxShape.circle),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                episode.providerName,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  color: _textPrimary,
                  fontSize: 14,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            Text(
              '${variants.length}',
              style: const TextStyle(color: _textSecondary, fontSize: 12),
            ),
          ],
        ),
        const SizedBox(height: 8),
        for (final variant in variants)
          Padding(
            padding: const EdgeInsets.only(bottom: 7),
            child: _buildVariantTile(variant, episode),
          ),
      ],
    );
  }

  Widget _buildVariantTile(StreamVariant variant, EpisodeStreams episode) {
    return Container(
      decoration: BoxDecoration(
        color: _surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: _separator),
      ),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(14),
          onTap: () => _play(variant, episode),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 10, 6, 10),
            child: Row(
              children: <Widget>[
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                  decoration: BoxDecoration(
                    color: _surfaceHigh,
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Text(
                    variant.qualityLabel,
                    style: const TextStyle(
                      color: _textPrimary,
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: <Widget>[
                      Row(
                        children: <Widget>[
                          _chip(variant.audio.label, _audioColor(variant.audio)),
                          const SizedBox(width: 6),
                          _chip(
                            variant.protocol.label,
                            variant.protocol.isSegmented
                                ? const Color(0xFF5AC8FA)
                                : const Color(0xFF34C759),
                          ),
                          if (variant.subtitles.isNotEmpty) ...<Widget>[
                            const SizedBox(width: 6),
                            _chip(
                              'CC ${variant.subtitles.length}',
                              const Color(0xFFAF52DE),
                            ),
                          ],
                          if (variant.isLive) ...<Widget>[
                            const SizedBox(width: 6),
                            _chip('LIVE', const Color(0xFFFF453A)),
                          ],
                        ],
                      ),
                      if (variant.audioTrackName != null)
                        Padding(
                          padding: const EdgeInsets.only(top: 3),
                          child: Text(
                            variant.audioTrackName!,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                                color: _textSecondary, fontSize: 10.5),
                          ),
                        ),
                    ],
                  ),
                ),
                IconButton(
                  onPressed: DownloadManager.canDownload(variant) ? () => _download(variant) : null,
                  icon: const Icon(CupertinoIcons.arrow_down_to_line,
                      color: _textSecondary, size: 18),
                  tooltip: 'Descargar',
                ),
                IconButton(
                  onPressed: () => _play(variant, episode),
                  icon: const Icon(CupertinoIcons.play_circle_fill,
                      color: _accent, size: 24),
                  tooltip: 'Reproducir',
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _chip(String text, Color color) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: color.withOpacity(0.16),
        borderRadius: BorderRadius.circular(5),
      ),
      child: Text(
        text,
        style: TextStyle(
          color: color,
          fontSize: 9.5,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }

  Color _audioColor(AudioLanguage audio) {
    switch (audio) {
      case AudioLanguage.latino:
        return const Color(0xFF34C759);
      case AudioLanguage.castellano:
        return const Color(0xFF5AC8FA);
      case AudioLanguage.japones:
        return const Color(0xFFFF9F0A);
      case AudioLanguage.original:
        return const Color(0xFFAF52DE);
      case AudioLanguage.unknown:
        return _textSecondary;
    }
  }

  Widget _buildErrors(List<ProviderError> errors) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: _surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: _separator),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          const Text(
            'PROVEEDORES SIN RESULTADO',
            style: TextStyle(
              color: _textSecondary,
              fontSize: 10.5,
              letterSpacing: 1.2,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 8),
          for (final error in errors)
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  const Icon(CupertinoIcons.exclamationmark_circle,
                      color: Color(0xFFFF453A), size: 13),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      '${error.providerName}: ${error.message}',
                      style: const TextStyle(
                          color: _textSecondary, fontSize: 11.5),
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

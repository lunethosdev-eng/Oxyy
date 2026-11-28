// ============================================================================
//  Oxyy · Módulo 3 · Xuper Custom Interactive Player
// ----------------------------------------------------------------------------
//  Reproductor nativo (video_player) forzado a horizontal con:
//
//   · Zona izquierda  → arrastre vertical controla BRILLO.
//   · Zona derecha    → arrastre vertical controla VOLUMEN.
//   · Arrastre horizontal → SEEK con indicador flotante de tiempo.
//   · Doble toque izquierda/derecha → ±10 s; centro → play/pausa.
//   · Panel lateral translúcido con BackdropFilter (frosted glass) animado:
//     calidad, pista de audio, subtítulos y salto al siguiente episodio.
//   · Botón flotante de bloqueo de pantalla (oculta controles y gestos).
//   · Superposición de subtítulos VTT/SRT sincronizada.
//
//  La orientación y el modo inmersivo se restauran al salir.
// ============================================================================

import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:screen_brightness/screen_brightness.dart';
import 'package:video_player/video_player.dart';
import 'package:volume_controller/volume_controller.dart';
import 'package:wakelock_plus/wakelock_plus.dart';

import '../engine/downloader.dart';
import '../engine/models.dart';
import '../engine/subtitles.dart';
import '../engine/oxyy_backend.dart';
import '../engine/party_service.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

// ---------------------------------------------------------------------------
//  Argumentos de entrada
// ---------------------------------------------------------------------------

class PlayerArgs {
  const PlayerArgs({
    required this.title,
    required this.variants,
    this.animeId,
    this.episodeNumber,
    this.subtitle,
    this.posterUrl,
    this.subtitles = const <SubtitleTrack>[],
    this.onNextEpisode,
    this.nextEpisodeLabel,
    this.partyRoomId,
    this.partyHost = false,
    this.startAt,
    this.initialWatched = Duration.zero,
    this.onProgress,
  });

  final String title;
  final String? animeId;
  final int? episodeNumber;
  final String? subtitle;
  final String? posterUrl;
  final List<StreamVariant> variants;
  final List<SubtitleTrack> subtitles;
  final VoidCallback? onNextEpisode;
  final String? nextEpisodeLabel;
  final String? partyRoomId;
  final bool partyHost;
  final Duration? startAt;
  final Duration initialWatched;
  final Future<void> Function(String sessionId, Duration position, Duration duration, Duration watchedDelta, bool completed)? onProgress;

  List<StreamVariant> get safeVariants =>
      variants.where((v) => v.url.isNotEmpty).toList(growable: false);
}

// ---------------------------------------------------------------------------
//  Pantalla
// ---------------------------------------------------------------------------

class XuperPlayerScreen extends StatefulWidget {
  const XuperPlayerScreen({super.key, required this.args});

  final PlayerArgs args;

  @override
  State<XuperPlayerScreen> createState() => _XuperPlayerScreenState();
}

enum _GestureMode { none, brightness, volume, seek }

class _XuperPlayerScreenState extends State<XuperPlayerScreen> with WidgetsBindingObserver {
  static const Color _accent = Color(0xFFF47521);

  VideoPlayerController? _video;
  late StreamVariant _variant;
  bool _initializing = true;
  String? _error;

  bool _controlsVisible = true;
  bool _panelOpen = false;
  bool _locked = false;

  double _brightness = 0.5;
  double _volume = 0.5;

  _GestureMode _gesture = _GestureMode.none;
  double _gestureStartValue = 0;
  double _gestureAccum = 0;
  Duration _dragStartPosition = Duration.zero;
  Duration _seekPreview = Duration.zero;

  double? _hudValue;
  _GestureMode _hudKind = _GestureMode.none;
  Timer? _hudTimer;

  String? _toastText;
  Timer? _toastTimer;

  SubtitleTrack? _subtitleTrack;
  SubtitleDocument? _subtitleDoc;
  SubtitleCue? _activeCue;
  bool _loadingSubtitle = false;

  Timer? _hideTimer;
  bool _wasPlayingBeforeSeek = false;
  RealtimeChannel? _partyChannel;
  DateTime _lastPartyWrite = DateTime.fromMillisecondsSinceEpoch(0);
  bool _applyingRemotePartyState = false;
  bool _completionRecorded = false;
  Duration _lastObservedPosition = Duration.zero;
  Duration _watchedSinceSave = Duration.zero;
  Duration _sessionWatched = Duration.zero;
  DateTime _lastProgressSave = DateTime.now();
  late final String _sessionId = _newSessionId();
  bool _progressSaving = false;
  bool _completionSaved = false;

  String _newSessionId() {
    final bytes = List<int>.generate(16, (_) => math.Random.secure().nextInt(256));
    bytes[6] = (bytes[6] & 0x0f) | 0x40; bytes[8] = (bytes[8] & 0x3f) | 0x80;
    final h = bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
    return '${h.substring(0,8)}-${h.substring(8,12)}-${h.substring(12,16)}-${h.substring(16,20)}-${h.substring(20)}';
  }
  bool get _isPartyGuest => widget.args.partyRoomId != null && !widget.args.partyHost;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _variant = widget.args.safeVariants.isNotEmpty
        ? widget.args.safeVariants.first
        : (widget.args.variants.isNotEmpty
            ? widget.args.variants.first
            : _fallbackVariant());

    SystemChrome.setPreferredOrientations(const <DeviceOrientation>[
      DeviceOrientation.landscapeLeft,
      DeviceOrientation.landscapeRight,
    ]);
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
    WakelockPlus.enable();

    _bootstrap();
    _subscribeParty();
    _scheduleHide();
  }

  StreamVariant _fallbackVariant() => const StreamVariant(
        id: 'empty',
        url: '',
        protocol: StreamProtocol.unknown,
        providerId: 'none',
        providerName: '—',
      );

  Future<void> _bootstrap() async {
    try {
      _brightness = await ScreenBrightness().application;
    } catch (_) {}
    try {
      _volume = await VolumeController.instance.getVolume();
    } catch (_) {}
    if (mounted) setState(() {});
    await _openVariant(_variant, startAt: widget.args.startAt);
    _autoSelectSubtitle();
  }

  Future<void> _openVariant(StreamVariant variant, {Duration? startAt}) async {
    final previous = _video;
    final resumeAt = startAt ?? previous?.value.position;

    setState(() {
      _initializing = true;
      _error = null;
      _variant = variant;
    });

    final uri = Uri.parse(variant.url);
    final isLocal = uri.scheme == 'file' || variant.url.startsWith('/');
    final controller = isLocal
        ? VideoPlayerController.file(
            File(uri.scheme == 'file' ? uri.toFilePath() : variant.url),
            videoPlayerOptions: VideoPlayerOptions(mixWithOthers: true),
          )
        : VideoPlayerController.networkUrl(
            uri,
            httpHeaders: variant.headers,
            videoPlayerOptions: VideoPlayerOptions(mixWithOthers: true),
          );

    try {
      await controller.initialize();
      await controller.setLooping(false);
      if (resumeAt != null && resumeAt > Duration.zero) {
        await controller.seekTo(resumeAt);
      }
      await controller.play();
      _lastObservedPosition = controller.value.position;
      controller.addListener(_onTick);

      await previous?.pause();
      await previous?.dispose();

      if (!mounted) {
        await controller.dispose();
        return;
      }
      setState(() {
        _video = controller;
        _initializing = false;
      });
      if (widget.args.partyRoomId != null) {
        if (widget.args.partyHost) {
          await _publishPartyState();
        } else {
          try { await _applyPartyState(await PartyService.instance.loadRoom(widget.args.partyRoomId!)); } catch (_) {}
        }
      }
    } catch (e) {
      await controller.dispose();
      await previous?.dispose();
      if (!mounted) return;
      setState(() {
        _video = null;
        _initializing = false;
        _error = 'No se pudo reproducir esta fuente.\n$e';
      });
    }
  }

  void _onTick() {
    final v = _video;
    if (v == null || !mounted || !v.value.isInitialized) return;
    final current = v.value.position;
    final previous = _lastObservedPosition;
    if (v.value.isPlaying) {
      final delta = current - previous;
      // Ignore seeks, decoder jumps and discontinuities; only count forward playback ticks.
      if (delta > Duration.zero && delta <= const Duration(seconds: 2)) {
        _watchedSinceSave += delta;
        _sessionWatched += delta;
      }
    }
    _lastObservedPosition = current;
    final doc = _subtitleDoc;
    if (doc != null && !doc.isEmpty) {
      final cue = doc.cueAt(current);
      if (cue != _activeCue) setState(() => _activeCue = cue);
    }
    final duration = v.value.duration;
    final completed = duration > Duration.zero && current.inMilliseconds >= (duration.inMilliseconds * .95) && _sessionWatched >= const Duration(seconds: 5) && (_sessionWatched + widget.args.initialWatched).inMilliseconds >= (duration.inMilliseconds * .70);
    if (completed && !_completionRecorded) {
      _completionRecorded = true;
      _flushPlaybackProgress(completed: true);
    } else if (_watchedSinceSave >= const Duration(seconds: 15) || DateTime.now().difference(_lastProgressSave) >= const Duration(seconds: 20)) {
      _flushPlaybackProgress();
    }
    if (widget.args.partyRoomId != null && widget.args.partyHost && !_applyingRemotePartyState && DateTime.now().difference(_lastPartyWrite).inSeconds >= 4) {
      _publishPartyState();
    }
  }

  Future<void> _flushPlaybackProgress({bool completed = false}) async {
    if (_progressSaving || widget.args.onProgress == null) return;
    final video = _video;
    if (video == null || !video.value.isInitialized) return;
    final delta = _watchedSinceSave;
    if (delta < const Duration(seconds: 5) && !completed) return;
    _progressSaving = true;
    _watchedSinceSave = Duration.zero;
    _lastProgressSave = DateTime.now();
    try {
      await widget.args.onProgress!(_sessionId, video.value.position, video.value.duration, delta, completed);
      if (completed) _completionSaved = true;
    } catch (_) {
      _watchedSinceSave += delta;
    } finally {
      _progressSaving = false;
      if (_completionRecorded && !_completionSaved) { unawaited(_flushPlaybackProgress(completed: true)); }
    }
  }

  void _subscribeParty() {
    final roomId = widget.args.partyRoomId;
    if (roomId == null) return;
    _partyChannel = OxyyBackend.client.channel('oxyy:party-player:$roomId')
      .onPostgresChanges(event: PostgresChangeEvent.update, schema: 'public', table: 'oxyy_party_rooms', filter: PostgresChangeFilter(type: PostgresChangeFilterType.eq, column: 'id', value: roomId), callback: (payload) {
        if (!mounted || widget.args.partyHost) return;
        final row = payload.newRecord;
        _applyPartyState(row);
      }).subscribe();
  }

  Future<void> _applyPartyState(Map<String, dynamic> row) async {
    final video = _video;
    if (video == null || !video.value.isInitialized) return;
    _applyingRemotePartyState = true;
    try {
      final target = Duration(milliseconds: (row['position_ms'] as num?)?.toInt() ?? 0);
      if ((video.value.position - target).inMilliseconds.abs() > 2500) await video.seekTo(target);
      final playing = row['is_playing'] == true;
      if (playing && !video.value.isPlaying) await video.play();
      if (!playing && video.value.isPlaying) await video.pause();
    } catch (_) {} finally { _applyingRemotePartyState = false; }
  }

  Future<void> _publishPartyState() async {
    final roomId = widget.args.partyRoomId;
    final video = _video;
    if (roomId == null || !widget.args.partyHost || video == null || !video.value.isInitialized) return;
    _lastPartyWrite = DateTime.now();
    try { await PartyService.instance.updatePlayback(roomId: roomId, playing: video.value.isPlaying, positionMs: video.value.position.inMilliseconds, durationMs: video.value.duration.inMilliseconds); } catch (_) {}
  }

  Future<void> _autoSelectSubtitle() async {
    final tracks = _allSubtitles();
    if (tracks.isEmpty) return;
    final preferred = tracks.firstWhere(
      (t) => t.isDefault,
      orElse: () => tracks.first,
    );
    await _selectSubtitle(preferred);
  }

  List<SubtitleTrack> _allSubtitles() {
    final seen = <String>{};
    final out = <SubtitleTrack>[];
    for (final t in <SubtitleTrack>[...widget.args.subtitles, ..._variant.subtitles]) {
      if (t.url.isEmpty || !seen.add(t.url)) continue;
      out.add(t);
    }
    return out;
  }

  Future<void> _selectSubtitle(SubtitleTrack? track) async {
    if (track == null) {
      setState(() {
        _subtitleTrack = null;
        _subtitleDoc = null;
        _activeCue = null;
      });
      return;
    }
    setState(() => _loadingSubtitle = true);
    try {
      final doc = await SubtitleLoader.load(track);
      if (!mounted) return;
      setState(() {
        _subtitleTrack = track;
        _subtitleDoc = doc;
        _loadingSubtitle = false;
        _activeCue = doc.cueAt(_video?.value.position ?? Duration.zero);
      });
      _toast('Subtítulos: ${track.label}');
    } catch (e) {
      if (!mounted) return;
      setState(() => _loadingSubtitle = false);
      _toast('No se pudieron cargar los subtítulos');
    }
  }

  // -- Ciclo de vida -------------------------------------------------------

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.inactive || state == AppLifecycleState.paused || state == AppLifecycleState.detached) {
      unawaited(_flushPlaybackProgress());
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _hideTimer?.cancel();
    _hudTimer?.cancel();
    _toastTimer?.cancel();
    unawaited(_flushPlaybackProgress(completed: _completionRecorded));
    _video?.removeListener(_onTick);
    _video?.dispose();
    final party = _partyChannel; if (party != null) OxyyBackend.client.removeChannel(party);
    WakelockPlus.disable();
    ScreenBrightness().resetApplicationScreenBrightness().catchError((_) {});
    SystemChrome.setPreferredOrientations(const <DeviceOrientation>[
      DeviceOrientation.portraitUp,
    ]);
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    super.dispose();
  }

  // -- Controles de UI -----------------------------------------------------

  void _scheduleHide() {
    _hideTimer?.cancel();
    if (!_controlsVisible) return;
    _hideTimer = Timer(const Duration(milliseconds: 3800), () {
      if (!mounted) return;
      if (_panelOpen) return;
      setState(() => _controlsVisible = false);
    });
  }

  void _toggleControls() {
    if (_locked) {
      _toast('Pantalla bloqueada · toca el candado para desbloquear');
      return;
    }
    setState(() => _controlsVisible = !_controlsVisible);
    if (_controlsVisible) _scheduleHide();
  }

  void _toast(String text) {
    _toastTimer?.cancel();
    setState(() => _toastText = text);
    _toastTimer = Timer(const Duration(milliseconds: 2200), () {
      if (mounted) setState(() => _toastText = null);
    });
  }

  void _showHud(_GestureMode kind, double value) {
    _hudTimer?.cancel();
    setState(() {
      _hudKind = kind;
      _hudValue = value.clamp(0.0, 1.0);
    });
    _hudTimer = Timer(const Duration(milliseconds: 900), () {
      if (mounted) setState(() => _hudValue = null);
    });
  }

  void _togglePlay() {
    if (_isPartyGuest) { _toast('El anfitrión controla la reproducción'); return; }
    final v = _video;
    if (v == null) return;
    setState(() {
      if (v.value.isPlaying) {
        v.pause();
        _flushPlaybackProgress();
      } else {
        v.play();
      }
    });
    Future<void>.delayed(const Duration(milliseconds: 120), _publishPartyState);
    _scheduleHide();
  }

  Future<void> _seekBy(Duration delta) async {
    if (_isPartyGuest) { _toast('El anfitrión controla la reproducción'); return; }
    final v = _video;
    if (v == null) return;
    final target = _clampDuration(v.value.position + delta, v.value.duration);
    await v.seekTo(target);
    await _publishPartyState();
    _scheduleHide();
  }

  Duration _clampDuration(Duration value, Duration total) {
    if (total <= Duration.zero) return value < Duration.zero ? Duration.zero : value;
    if (value < Duration.zero) return Duration.zero;
    if (value > total) return total;
    return value;
  }

  // -- Gestos --------------------------------------------------------------

  void _onVerticalStart(DragStartDetails d, Size size) {
    if (_locked) return;
    final isLeft = d.localPosition.dx < size.width / 2;
    _gesture = isLeft ? _GestureMode.brightness : _GestureMode.volume;
    _gestureStartValue = isLeft ? _brightness : _volume;
    _gestureAccum = 0;
  }

  void _onVerticalUpdate(DragUpdateDetails d, Size size) {
    if (_locked || _gesture == _GestureMode.none) return;
    _gestureAccum += -d.delta.dy / (size.height * 0.62);
    final value = (_gestureStartValue + _gestureAccum).clamp(0.0, 1.0);
    if (_gesture == _GestureMode.brightness) {
      _brightness = value;
      ScreenBrightness().setApplicationScreenBrightness(value).catchError((_) {});
    } else {
      _volume = value;
      VolumeController.instance.setVolume(value).catchError((_) {});
    }
    _showHud(_gesture, value);
  }

  void _onVerticalEnd(DragEndDetails d) {
    _gesture = _GestureMode.none;
    _hudTimer?.cancel();
    _hudTimer = Timer(const Duration(milliseconds: 500), () {
      if (mounted) setState(() => _hudValue = null);
    });
  }

  void _onHorizontalStart(DragStartDetails d) {
    if (_locked || _isPartyGuest) return;
    final v = _video;
    if (v == null || !v.value.isInitialized) return;
    _gesture = _GestureMode.seek;
    _dragStartPosition = v.value.position;
    _seekPreview = v.value.position;
    _gestureAccum = 0;
    _wasPlayingBeforeSeek = v.value.isPlaying;
  }

  void _onHorizontalUpdate(DragUpdateDetails d, Size size) {
    if (_locked || _isPartyGuest || _gesture != _GestureMode.seek) return;
    final v = _video;
    if (v == null) return;
    _gestureAccum += d.delta.dx;
    final span = math.max(size.width * 1.15, 1.0);
    final totalMs = math.max(v.value.duration.inMilliseconds, 1);
    final deltaMs = (_gestureAccum / span) * totalMs;
    _seekPreview = _clampDuration(
      _dragStartPosition + Duration(milliseconds: deltaMs.round()),
      v.value.duration,
    );
    setState(() {});
  }

  Future<void> _onHorizontalEnd(DragEndDetails d) async {
    if (_isPartyGuest || _gesture != _GestureMode.seek) return;
    _gesture = _GestureMode.none;
    final v = _video;
    if (v == null) return;
    await v.seekTo(_seekPreview);
    await _publishPartyState();
    if (_wasPlayingBeforeSeek && !v.value.isPlaying) {
      await v.play();
    }
    _scheduleHide();
  }

  void _onDoubleTapDown(TapDownDetails d, Size size) {
    if (_locked) return;
    if (_isPartyGuest) { _toast('El anfitrión controla la reproducción'); return; }
    final x = d.localPosition.dx;
    if (x < size.width * 0.35) {
      _seekBy(const Duration(seconds: -10));
      _toast('« 10 s');
    } else if (x > size.width * 0.65) {
      _seekBy(const Duration(seconds: 10));
      _toast('10 s »');
    } else {
      _togglePlay();
    }
  }

  // -- Calidad / audio -----------------------------------------------------

  List<StreamVariant> _qualityOptions() {
    final byHeight = <int, StreamVariant>{};
    for (final v in widget.args.variants) {
      final key = v.height ?? v.sortKey;
      final existing = byHeight[key];
      if (existing == null || (v.bandwidth ?? 0) > (existing.bandwidth ?? 0)) {
        byHeight[key] = v;
      }
    }
    final list = byHeight.values.toList()
      ..sort((a, b) => b.sortKey.compareTo(a.sortKey));
    return list;
  }

  List<AudioLanguage> _audioOptions() {
    final seen = <AudioLanguage>{};
    for (final v in widget.args.variants) {
      seen.add(v.audio);
    }
    final list = seen.toList()
      ..sort((a, b) => a.sortOrder.compareTo(b.sortOrder));
    return list;
  }

  StreamVariant? _variantFor({int? height, AudioLanguage? audio}) {
    StreamVariant? best;
    for (final v in widget.args.variants) {
      if (height != null && (v.height ?? v.sortKey) != height) continue;
      if (audio != null && v.audio != audio) continue;
      if (best == null || (v.bandwidth ?? 0) > (best.bandwidth ?? 0)) {
        best = v;
      }
    }
    if (best == null && height != null) {
      // Sin coincidencia exacta: buscar la calidad más cercana.
      final options = _qualityOptions();
      if (options.isNotEmpty) {
        final closest = options.reduce(
          (a, b) => (a.sortKey - height).abs() < (b.sortKey - height).abs() ? a : b,
        );
        return closest;
      }
    }
    return best;
  }

  Future<void> _switchQuality(StreamVariant v) async {
    if (v.url == _variant.url) {
      setState(() => _panelOpen = false);
      return;
    }
    final position = _video?.value.position ?? Duration.zero;
    setState(() => _panelOpen = false);
    await _openVariant(v, startAt: position);
    _toast('Calidad: ${v.qualityLabel}');
  }

  Future<void> _switchAudio(AudioLanguage audio) async {
    final height = _variant.height ?? _variant.sortKey;
    final target = _variantFor(height: height, audio: audio) ??
        _variantFor(audio: audio);
    if (target == null) {
      _toast('Sin pista ${audio.label} en esta calidad');
      return;
    }
    final position = _video?.value.position ?? Duration.zero;
    setState(() => _panelOpen = false);
    await _openVariant(target, startAt: position);
    _toast('Audio: ${audio.label}');
  }

  void _downloadCurrent() {
    if (!DownloadManager.canDownload(_variant)) {
      _toast('Esta fuente no admite descarga local.');
      return;
    }
    try {
      final task = DownloadManager.instance.enqueue(
        title: widget.args.title,
        variant: _variant,
        posterUrl: widget.args.posterUrl,
        animeId: widget.args.animeId,
        episodeNumber: widget.args.episodeNumber,
      );
      _toast('Descarga añadida · ${task.variant.qualityLabel}');
    } catch (e) {
      _toast('No se pudo descargar: $e');
    }
  }

  // -- Build ---------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.of(context).size;
    return PopScope(
      canPop: !_locked,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && _locked) {
          _toast('Desbloquea la pantalla para salir');
        }
      },
      child: Scaffold(
        backgroundColor: Colors.black,
        body: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: _toggleControls,
          onDoubleTapDown: (d) => _onDoubleTapDown(d, size),
          onDoubleTap: () {},
          onVerticalDragStart: (d) => _onVerticalStart(d, size),
          onVerticalDragUpdate: (d) => _onVerticalUpdate(d, size),
          onVerticalDragEnd: _onVerticalEnd,
          onHorizontalDragStart: _onHorizontalStart,
          onHorizontalDragUpdate: (d) => _onHorizontalUpdate(d, size),
          onHorizontalDragEnd: _onHorizontalEnd,
          child: Stack(
            fit: StackFit.expand,
            children: <Widget>[
              _buildVideo(),
              _buildSubtitleOverlay(size),
              _buildSeekOverlay(size),
              _buildHud(size),
              if (!_locked) _buildTopBar(size),
              if (!_locked) _buildBottomBar(size),
              if (!_locked) _buildCenterPlay(size),
              _buildLockButton(size),
              _buildPanel(size),
              _buildToast(size),
              if (_locked) _buildLockedBadge(size),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildVideo() {
    final v = _video;
    if (_error != null) {
      return _buildError();
    }
    if (v == null || _initializing || !v.value.isInitialized) {
      return const Center(
        child: CupertinoActivityIndicator(radius: 18, color: Colors.white),
      );
    }
    final ar = v.value.aspectRatio == 0 ? 16 / 9 : v.value.aspectRatio;
    return Center(
      child: AspectRatio(
        aspectRatio: ar,
        child: VideoPlayer(v),
      ),
    );
  }

  Widget _buildError() {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            const Icon(CupertinoIcons.exclamationmark_triangle,
                color: _accent, size: 42),
            const SizedBox(height: 14),
            Text(
              _error!,
              textAlign: TextAlign.center,
              style: const TextStyle(color: Colors.white70, fontSize: 14),
            ),
            const SizedBox(height: 18),
            CupertinoButton(
              color: _accent,
              borderRadius: BorderRadius.circular(14),
              onPressed: () => _openVariant(_variant),
              child: const Text('Reintentar'),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildSubtitleOverlay(Size size) {
    final cue = _activeCue;
    if (cue == null || _locked) return const SizedBox.shrink();
    return Positioned(
      left: size.width * 0.12,
      right: size.width * 0.12,
      bottom: _controlsVisible ? 118 : 52,
      child: IgnorePointer(
        child: Center(
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
            decoration: BoxDecoration(
              color: Colors.black.withOpacity(0.62),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Text(
              cue.text,
              textAlign: TextAlign.center,
              style: const TextStyle(
                color: Colors.white,
                fontSize: 17,
                height: 1.28,
                fontWeight: FontWeight.w500,
                shadows: <Shadow>[
                  Shadow(blurRadius: 6, color: Colors.black87),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildSeekOverlay(Size size) {
    if (_gesture != _GestureMode.seek) return const SizedBox.shrink();
    final v = _video;
    final total = v?.value.duration ?? Duration.zero;
    final delta = _seekPreview - _dragStartPosition;
    final sign = delta.isNegative ? '−' : '+';
    final abs = delta.abs();
    return IgnorePointer(
      child: Center(
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 14),
          decoration: BoxDecoration(
            color: Colors.black.withOpacity(0.72),
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: Colors.white.withOpacity(0.12)),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Text(
                '$sign${_fmt(abs)}',
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 30,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 0.4,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                '${_fmt(_seekPreview)} / ${_fmt(total)}',
                style: const TextStyle(color: Colors.white70, fontSize: 13),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildHud(Size size) {
    if (_hudValue == null || _gesture == _GestureMode.seek) {
      return const SizedBox.shrink();
    }
    final isBrightness = _hudKind == _GestureMode.brightness;
    final icon = isBrightness
        ? CupertinoIcons.sun_max_fill
        : (_hudValue! <= 0.01
            ? CupertinoIcons.speaker_slash_fill
            : CupertinoIcons.speaker_3_fill);
    return IgnorePointer(
      child: Align(
        alignment: isBrightness
            ? const Alignment(-0.78, 0)
            : const Alignment(0.78, 0),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 16),
          decoration: BoxDecoration(
            color: Colors.black.withOpacity(0.62),
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: Colors.white.withOpacity(0.1)),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Icon(icon, color: Colors.white, size: 22),
              const SizedBox(height: 10),
              SizedBox(
                width: 8,
                height: 132,
                child: RotatedBox(
                  quarterTurns: 3,
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(8),
                    child: LinearProgressIndicator(
                      value: _hudValue,
                      minHeight: 8,
                      backgroundColor: Colors.white24,
                      valueColor: const AlwaysStoppedAnimation<Color>(_accent),
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 10),
              Text(
                '${(_hudValue! * 100).round()}%',
                style: const TextStyle(color: Colors.white70, fontSize: 11),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildTopBar(Size size) {
    return AnimatedOpacity(
      opacity: _controlsVisible ? 1 : 0,
      duration: const Duration(milliseconds: 220),
      child: IgnorePointer(
        ignoring: !_controlsVisible,
        child: Align(
          alignment: Alignment.topCenter,
          child: Container(
            padding: EdgeInsets.fromLTRB(10, size.height * 0.02, 14, 20),
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: <Color>[
                  Colors.black.withOpacity(0.78),
                  Colors.transparent,
                ],
              ),
            ),
            child: Row(
              children: <Widget>[
                _circleButton(
                  icon: CupertinoIcons.chevron_back,
                  onTap: () => Navigator.of(context).maybePop(),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: <Widget>[
                      Text(
                        widget.args.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 15,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      if (widget.args.subtitle != null)
                        Text(
                          widget.args.subtitle!,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: Colors.white60,
                            fontSize: 12,
                          ),
                        ),
                    ],
                  ),
                ),
                if (_video?.value.isBuffering == true)
                  const Padding(
                    padding: EdgeInsets.only(right: 12),
                    child: SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: Colors.white70,
                      ),
                    ),
                  ),
                _pillButton(
                  label: _variant.qualityLabel,
                  icon: CupertinoIcons.slider_horizontal_3,
                  onTap: () => setState(() {
                    _panelOpen = true;
                    _controlsVisible = true;
                  }),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildCenterPlay(Size size) {
    final v = _video;
    if (v == null || !v.value.isInitialized) return const SizedBox.shrink();
    final playing = v.value.isPlaying;
    return AnimatedOpacity(
      opacity: _controlsVisible ? 1 : 0,
      duration: const Duration(milliseconds: 200),
      child: IgnorePointer(
        ignoring: !_controlsVisible,
        child: Center(
          child: GestureDetector(
            onTap: _togglePlay,
            child: Container(
              width: 74,
              height: 74,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: Colors.black.withOpacity(0.42),
                border: Border.all(color: Colors.white24),
              ),
              child: Icon(
                playing ? CupertinoIcons.pause_fill : CupertinoIcons.play_fill,
                color: Colors.white,
                size: 34,
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildBottomBar(Size size) {
    final v = _video;
    final position = v?.value.position ?? Duration.zero;
    final duration = v?.value.duration ?? Duration.zero;
    final maxMs = math.max(duration.inMilliseconds, 1).toDouble();
    final valueMs = position.inMilliseconds.clamp(0, maxMs.toInt()).toDouble();

    return AnimatedOpacity(
      opacity: _controlsVisible ? 1 : 0,
      duration: const Duration(milliseconds: 220),
      child: IgnorePointer(
        ignoring: !_controlsVisible,
        child: Align(
          alignment: Alignment.bottomCenter,
          child: Container(
            padding: EdgeInsets.fromLTRB(16, 34, 16, size.height * 0.02),
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.bottomCenter,
                end: Alignment.topCenter,
                colors: <Color>[
                  Colors.black.withOpacity(0.82),
                  Colors.transparent,
                ],
              ),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                Row(
                  children: <Widget>[
                    Text(_fmt(position),
                        style: const TextStyle(
                            color: Colors.white70, fontSize: 12)),
                    Expanded(
                      child: SliderTheme(
                        data: SliderTheme.of(context).copyWith(
                          trackHeight: 3,
                          activeTrackColor: _accent,
                          inactiveTrackColor: Colors.white24,
                          thumbColor: _accent,
                          overlayShape:
                              const RoundSliderOverlayShape(overlayRadius: 14),
                          thumbShape: const RoundSliderThumbShape(
                              enabledThumbRadius: 6),
                        ),
                        child: Slider(
                          value: valueMs,
                          max: maxMs,
                          onChanged: _isPartyGuest ? null : (value) async {
                            if (v == null) return;
                            await v.seekTo(
                                Duration(milliseconds: value.round()));
                          },
                          onChangeEnd: (_) { _publishPartyState(); _scheduleHide(); },
                        ),
                      ),
                    ),
                    Text(_fmt(duration),
                        style: const TextStyle(
                            color: Colors.white70, fontSize: 12)),
                  ],
                ),
                const SizedBox(height: 4),
                Row(
                  children: <Widget>[
                    _circleButton(
                      icon: (v?.value.isPlaying ?? false)
                          ? CupertinoIcons.pause_fill
                          : CupertinoIcons.play_fill,
                      onTap: _togglePlay,
                    ),
                    const SizedBox(width: 8),
                    _circleButton(
                      icon: CupertinoIcons.gobackward_10,
                      onTap: () => _seekBy(const Duration(seconds: -10)),
                    ),
                    const SizedBox(width: 8),
                    _circleButton(
                      icon: CupertinoIcons.goforward_10,
                      onTap: () => _seekBy(const Duration(seconds: 10)),
                    ),
                    const Spacer(),
                    if (_allSubtitles().isNotEmpty)
                      _pillButton(
                        label: _subtitleTrack == null
                            ? 'Subtítulos'
                            : _subtitleTrack!.label,
                        icon: CupertinoIcons.text_bubble,
                        active: _subtitleTrack != null,
                        onTap: () => setState(() {
                          _panelOpen = true;
                          _controlsVisible = true;
                        }),
                      ),
                    const SizedBox(width: 8),
                    _circleButton(
                      icon: CupertinoIcons.arrow_down_to_line,
                      onTap: _downloadCurrent,
                    ),
                    const SizedBox(width: 8),
                    _circleButton(
                      icon: CupertinoIcons.slider_horizontal_3,
                      onTap: () => setState(() {
                        _panelOpen = true;
                        _controlsVisible = true;
                      }),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildLockButton(Size size) {
    return Positioned(
      left: _locked ? null : 14,
      right: _locked ? size.width / 2 - 24 : null,
      top: _locked ? size.height / 2 - 24 : null,
      bottom: _locked ? null : size.height * 0.3,
      child: AnimatedOpacity(
        opacity: (_controlsVisible || _locked) ? 1 : 0,
        duration: const Duration(milliseconds: 220),
        child: IgnorePointer(
          ignoring: !(_controlsVisible || _locked),
          child: GestureDetector(
            onTap: () {
              setState(() {
                _locked = !_locked;
                _controlsVisible = !_locked;
                _panelOpen = false;
              });
              if (!_locked) _scheduleHide();
            },
            child: Container(
              width: 48,
              height: 48,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: _locked
                    ? _accent.withOpacity(0.92)
                    : Colors.black.withOpacity(0.46),
                border: Border.all(color: Colors.white24),
              ),
              child: Icon(
                _locked ? CupertinoIcons.lock_fill : CupertinoIcons.lock_open_fill,
                color: Colors.white,
                size: 20,
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildLockedBadge(Size size) {
    return IgnorePointer(
      child: Align(
        alignment: Alignment.topRight,
        child: Padding(
          padding: const EdgeInsets.all(18),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            decoration: BoxDecoration(
              color: Colors.black.withOpacity(0.5),
              borderRadius: BorderRadius.circular(20),
            ),
            child: const Row(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                Icon(CupertinoIcons.lock_fill, color: Colors.white70, size: 12),
                SizedBox(width: 6),
                Text('Bloqueado',
                    style: TextStyle(color: Colors.white70, fontSize: 11)),
              ],
            ),
          ),
        ),
      ),
    );
  }

  // -- Panel frosted glass -------------------------------------------------

  Widget _buildPanel(Size size) {
    final width = math.min(360.0, size.width * 0.44);
    return AnimatedPositioned(
      duration: const Duration(milliseconds: 340),
      curve: Curves.easeOutCubic,
      top: 0,
      bottom: 0,
      right: _panelOpen ? 0 : -width - 24,
      width: width,
      child: ClipRect(
        child: BackdropFilter(
          filter: ui.ImageFilter.blur(sigmaX: 26, sigmaY: 26),
          child: Container(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: <Color>[
                  Colors.white.withOpacity(0.10),
                  Colors.black.withOpacity(0.55),
                ],
              ),
              border: Border(
                left: BorderSide(color: Colors.white.withOpacity(0.14)),
              ),
            ),
            child: SafeArea(
              left: false,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(18, 14, 18, 14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Row(
                      children: <Widget>[
                        const Text(
                          'Reproducción',
                          style: TextStyle(
                            color: Colors.white,
                            fontSize: 16,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const Spacer(),
                        _circleButton(
                          icon: CupertinoIcons.xmark,
                          onTap: () => setState(() => _panelOpen = false),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    Expanded(
                      child: ListView(
                        padding: EdgeInsets.zero,
                        children: <Widget>[
                          _sectionTitle('Calidad'),
                          ..._qualityOptions().map(_qualityRow),
                          const SizedBox(height: 18),
                          _sectionTitle('Audio'),
                          ..._audioOptions().map(_audioRow),
                          const SizedBox(height: 18),
                          _sectionTitle('Subtítulos'),
                          _subtitleRow(null, 'Desactivados'),
                          ..._allSubtitles().map((t) => _subtitleRow(t, t.label)),
                          if (_loadingSubtitle)
                            const Padding(
                              padding: EdgeInsets.only(top: 8),
                              child: LinearProgressIndicator(
                                minHeight: 2,
                                color: _accent,
                                backgroundColor: Colors.white12,
                              ),
                            ),
                          const SizedBox(height: 18),
                          _sectionTitle('Acciones'),
                          _actionRow(
                            icon: CupertinoIcons.arrow_down_to_line,
                            label: 'Descargar esta calidad',
                            onTap: _downloadCurrent,
                          ),
                          if (widget.args.onNextEpisode != null)
                            _actionRow(
                              icon: CupertinoIcons.forward_end_fill,
                              label: widget.args.nextEpisodeLabel ??
                                  'Siguiente episodio',
                              onTap: () {
                                setState(() => _panelOpen = false);
                                widget.args.onNextEpisode!.call();
                              },
                            ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _sectionTitle(String text) => Padding(
        padding: const EdgeInsets.only(bottom: 8, top: 4),
        child: Text(
          text.toUpperCase(),
          style: const TextStyle(
            color: Colors.white54,
            fontSize: 11,
            letterSpacing: 1.2,
            fontWeight: FontWeight.w600,
          ),
        ),
      );

  Widget _qualityRow(StreamVariant v) {
    final selected = v.url == _variant.url;
    return _optionTile(
      selected: selected,
      title: v.qualityLabel,
      subtitle: <String>[
        if (v.width != null && v.height != null) '${v.width}x${v.height}',
        if (v.bandwidth != null) '${(v.bandwidth! / 1000).round()} kbps',
        if (v.codecs != null) v.codecs!,
      ].join(' · '),
      onTap: () => _switchQuality(v),
    );
  }

  Widget _audioRow(AudioLanguage audio) {
    final selected = _variant.audio == audio;
    return _optionTile(
      selected: selected,
      title: audio.label,
      subtitle: audio.code,
      onTap: () => _switchAudio(audio),
    );
  }

  Widget _subtitleRow(SubtitleTrack? track, String label) {
    final selected = track == null
        ? _subtitleTrack == null
        : _subtitleTrack?.url == track.url;
    return _optionTile(
      selected: selected,
      title: label,
      subtitle: track?.language ?? '',
      onTap: () => _selectSubtitle(track),
    );
  }

  Widget _optionTile({
    required bool selected,
    required String title,
    required String subtitle,
    required VoidCallback onTap,
  }) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: GestureDetector(
        onTap: onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          decoration: BoxDecoration(
            color: selected
                ? _accent.withOpacity(0.18)
                : Colors.white.withOpacity(0.04),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: selected ? _accent.withOpacity(0.7) : Colors.white12,
            ),
          ),
          child: Row(
            children: <Widget>[
              Icon(
                selected
                    ? CupertinoIcons.checkmark_circle_fill
                    : CupertinoIcons.circle,
                color: selected ? _accent : Colors.white38,
                size: 18,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: Colors.white,
                        fontSize: 13.5,
                        fontWeight:
                            selected ? FontWeight.w700 : FontWeight.w500,
                      ),
                    ),
                    if (subtitle.isNotEmpty)
                      Text(
                        subtitle,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                            color: Colors.white38, fontSize: 10.5),
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _actionRow({
    required IconData icon,
    required String label,
    required VoidCallback onTap,
  }) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: GestureDetector(
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
          decoration: BoxDecoration(
            color: Colors.white.withOpacity(0.05),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: Colors.white12),
          ),
          child: Row(
            children: <Widget>[
              Icon(icon, color: _accent, size: 18),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                      color: Colors.white, fontSize: 13.5),
                ),
              ),
              const Icon(CupertinoIcons.chevron_forward,
                  color: Colors.white30, size: 16),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildToast(Size size) {
    final text = _toastText;
    if (text == null) return const SizedBox.shrink();
    return Positioned(
      bottom: size.height * 0.16,
      left: 0,
      right: 0,
      child: IgnorePointer(
        child: Center(
          child: AnimatedOpacity(
            opacity: 1,
            duration: const Duration(milliseconds: 150),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 9),
              decoration: BoxDecoration(
                color: Colors.black.withOpacity(0.78),
                borderRadius: BorderRadius.circular(20),
                border: Border.all(color: Colors.white12),
              ),
              child: Text(
                text,
                style: const TextStyle(color: Colors.white, fontSize: 12.5),
              ),
            ),
          ),
        ),
      ),
    );
  }

  // -- Botones -------------------------------------------------------------

  Widget _circleButton({required IconData icon, required VoidCallback onTap}) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        width: 40,
        height: 40,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: Colors.black.withOpacity(0.4),
          border: Border.all(color: Colors.white12),
        ),
        child: Icon(icon, color: Colors.white, size: 18),
      ),
    );
  }

  Widget _pillButton({
    required String label,
    required IconData icon,
    required VoidCallback onTap,
    bool active = false,
  }) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        decoration: BoxDecoration(
          color: active
              ? _accent.withOpacity(0.22)
              : Colors.black.withOpacity(0.4),
          borderRadius: BorderRadius.circular(20),
          border: Border.all(
            color: active ? _accent.withOpacity(0.7) : Colors.white12,
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Icon(icon, color: Colors.white, size: 14),
            const SizedBox(width: 6),
            Text(
              label,
              style: const TextStyle(
                color: Colors.white,
                fontSize: 12,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ),
      ),
    );
  }

  // -- Formato -------------------------------------------------------------

  String _fmt(Duration d) {
    final total = d.inSeconds;
    final h = total ~/ 3600;
    final m = (total % 3600) ~/ 60;
    final s = total % 60;
    if (h > 0) {
      return '$h:${m.toString().padLeft(2, '0')}:${s.toString().padLeft(2, '0')}';
    }
    return '$m:${s.toString().padLeft(2, '0')}';
  }
}

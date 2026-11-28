// ============================================================================
//  Oxyy · Módulo 2 · Motor de descargas (yt-dlp / FFmpeg emulation)
// ----------------------------------------------------------------------------
//  Descarga en segundo plano flujos directos (.mp4) y HLS (.m3u8) con:
//
//   · Reanudación por HTTP `Range` para archivos planos.
//   · Descarga HLS multi-hilo (N workers) de segmentos, con soporte de
//     `#EXT-X-BYTERANGE`, `#EXT-X-MAP` (init segment) y `#EXT-X-KEY`
//     (AES-128-CBC, clave cacheada por URI).
//   · Rendition de audio separada (`#EXT-X-MEDIA:TYPE=AUDIO`) descargada en
//     paralelo y unificada por `StreamMuxer`.
//   · Medición de velocidad real en MB/s con ventana deslizante de 3 s y ETA.
//   · Cola con concurrencia limitada, pausa/reanudación/cancelación y
//     persistencia del estado en JSON dentro del almacenamiento de la app.
//
//  Todo el I/O es binario y en streaming: nunca se carga un vídeo completo en
//  memoria, sólo los segmentos individuales mientras se escriben a disco.
// ============================================================================

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

import 'aes.dart';
import 'hls.dart';
import 'models.dart';
import 'muxer.dart';
import 'providers.dart' show kBrowserUserAgent;

// ---------------------------------------------------------------------------
//  Estado de una descarga
// ---------------------------------------------------------------------------

enum DownloadStatus {
  queued,
  preparing,
  downloading,
  muxing,
  completed,
  paused,
  failed,
  canceled;

  bool get isActive =>
      this == DownloadStatus.preparing ||
      this == DownloadStatus.downloading ||
      this == DownloadStatus.muxing;

  bool get isFinished =>
      this == DownloadStatus.completed ||
      this == DownloadStatus.failed ||
      this == DownloadStatus.canceled;

  String get label {
    switch (this) {
      case DownloadStatus.queued:
        return 'En cola';
      case DownloadStatus.preparing:
        return 'Preparando';
      case DownloadStatus.downloading:
        return 'Descargando';
      case DownloadStatus.muxing:
        return 'Unificando';
      case DownloadStatus.completed:
        return 'Completado';
      case DownloadStatus.paused:
        return 'Pausado';
      case DownloadStatus.failed:
        return 'Error';
      case DownloadStatus.canceled:
        return 'Cancelado';
    }
  }
}

// ---------------------------------------------------------------------------
//  Tarea persistente
// ---------------------------------------------------------------------------

class DownloadTask {
  DownloadTask({
    required this.id,
    required this.title,
    required this.variant,
    this.posterUrl,
    this.animeId,
    this.episodeNumber,
    this.status = DownloadStatus.queued,
    this.receivedBytes = 0,
    this.totalBytes = 0,
    this.speedBps = 0,
    this.segmentsDone = 0,
    this.segmentsTotal = 0,
    this.filePath,
    this.error,
    DateTime? createdAt,
    DateTime? updatedAt,
    this.completedAt,
  })  : createdAt = createdAt ?? DateTime.now(),
        updatedAt = updatedAt ?? DateTime.now();

  final String id;
  final String title;
  final StreamVariant variant;
  final String? posterUrl;
  final String? animeId;
  final int? episodeNumber;

  DownloadStatus status;
  int receivedBytes;
  int totalBytes;
  double speedBps;
  int segmentsDone;
  int segmentsTotal;
  String? filePath;
  String? error;
  final DateTime createdAt;
  DateTime updatedAt;
  DateTime? completedAt;

  bool get usesSegments => segmentsTotal > 0;

  bool get hasLocalFile => filePath != null && filePath!.isNotEmpty;

  double get progress {
    if (status == DownloadStatus.completed) return 1;
    if (usesSegments) {
      return (segmentsDone / segmentsTotal).clamp(0.0, 1.0);
    }
    if (totalBytes > 0) {
      return (receivedBytes / totalBytes).clamp(0.0, 1.0);
    }
    return 0;
  }

  Duration? get eta {
    if (status != DownloadStatus.downloading || speedBps <= 0) return null;
    int remaining;
    if (usesSegments) {
      if (segmentsDone == 0) return null;
      final perSeg = receivedBytes / segmentsDone;
      remaining = ((segmentsTotal - segmentsDone) * perSeg).round();
    } else {
      if (totalBytes <= 0) return null;
      remaining = totalBytes - receivedBytes;
    }
    if (remaining <= 0) return null;
    return Duration(seconds: (remaining / speedBps).round());
  }

  String get speedLabel {
    if (speedBps <= 0) return '—';
    final mb = speedBps / (1024 * 1024);
    if (mb >= 1) return '${mb.toStringAsFixed(2)} MB/s';
    final kb = speedBps / 1024;
    return '${kb.toStringAsFixed(0)} KB/s';
  }

  String get sizeLabel {
    final total = totalBytes > 0 ? totalBytes : receivedBytes;
    return _fmtBytes(total);
  }

  static String _fmtBytes(int bytes) {
    if (bytes <= 0) return '0 B';
    const units = <String>['B', 'KB', 'MB', 'GB'];
    var value = bytes.toDouble();
    var i = 0;
    while (value >= 1024 && i < units.length - 1) {
      value /= 1024;
      i++;
    }
    return '${value.toStringAsFixed(i == 0 ? 0 : 1)} ${units[i]}';
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'title': title,
        'variant': variant.toJson(),
        'posterUrl': posterUrl,
        'animeId': animeId,
        'episodeNumber': episodeNumber,
        'status': status.name,
        'receivedBytes': receivedBytes,
        'totalBytes': totalBytes,
        'segmentsDone': segmentsDone,
        'segmentsTotal': segmentsTotal,
        'filePath': filePath,
        'error': error,
        'createdAt': createdAt.toIso8601String(),
        'updatedAt': updatedAt.toIso8601String(),
        'completedAt': completedAt?.toIso8601String(),
      };

  factory DownloadTask.fromJson(Map<String, dynamic> j) {
    var status = DownloadStatus.values.firstWhere(
      (s) => s.name == j['status'],
      orElse: () => DownloadStatus.queued,
    );
    // Estados transitorios vuelven a la cola al reiniciar la app.
    if (status == DownloadStatus.preparing ||
        status == DownloadStatus.downloading ||
        status == DownloadStatus.muxing) {
      status = DownloadStatus.queued;
    }
    return DownloadTask(
      id: '${j['id']}',
      title: '${j['title']}',
      variant: StreamVariant.fromJson(Map<String, dynamic>.from(j['variant'] as Map)),
      posterUrl: j['posterUrl'] as String?,
      animeId: j['animeId'] as String?,
      episodeNumber: (j['episodeNumber'] as num?)?.toInt(),
      status: status,
      receivedBytes: (j['receivedBytes'] as num?)?.toInt() ?? 0,
      totalBytes: (j['totalBytes'] as num?)?.toInt() ?? 0,
      segmentsDone: (j['segmentsDone'] as num?)?.toInt() ?? 0,
      segmentsTotal: (j['segmentsTotal'] as num?)?.toInt() ?? 0,
      filePath: j['filePath'] as String?,
      error: j['error'] as String?,
      createdAt: DateTime.tryParse('${j['createdAt']}'),
      updatedAt: DateTime.tryParse('${j['updatedAt']}'),
      completedAt: j['completedAt'] == null ? null : DateTime.tryParse('${j['completedAt']}'),
    );
  }
}

// ---------------------------------------------------------------------------
//  Medidor de velocidad (ventana deslizante)
// ---------------------------------------------------------------------------

class SpeedMeter {
  final List<_SpeedSample> _samples = <_SpeedSample>[];
  int _total = 0;

  void add(int bytes) {
    _total += bytes;
    final now = DateTime.now();
    _samples.add(_SpeedSample(now, _total));
    while (_samples.length > 2 &&
        now.difference(_samples.first.at).inMilliseconds > 3000) {
      _samples.removeAt(0);
    }
  }

  double get bps {
    if (_samples.length < 2) return 0;
    final first = _samples.first;
    final last = _samples.last;
    final ms = last.at.difference(first.at).inMilliseconds;
    if (ms <= 0) return 0;
    return (last.total - first.total) * 1000 / ms;
  }

  void reset() {
    _samples.clear();
    _total = 0;
  }
}

class _SpeedSample {
  _SpeedSample(this.at, this.total);
  final DateTime at;
  final int total;
}

// ---------------------------------------------------------------------------
//  Señales internas de control
// ---------------------------------------------------------------------------

class _JobAbort implements Exception {
  _JobAbort({required this.paused});
  final bool paused;
}

class _Job {
  bool cancelRequested = false;
  bool pauseRequested = false;
  bool get aborted => cancelRequested || pauseRequested;
}

// ---------------------------------------------------------------------------
//  Gestor de descargas
// ---------------------------------------------------------------------------

class DownloadManager extends ChangeNotifier {
  DownloadManager._();
  static final DownloadManager instance = DownloadManager._();

  static const int maxConcurrent = 2;
  static const int hlsWorkers = 4;

  final List<DownloadTask> _tasks = <DownloadTask>[];
  final Map<String, _Job> _jobs = <String, _Job>{};
  final StreamMuxer _muxer = StreamMuxer();

  Directory? _root;
  bool _initialized = false;
  bool _pumping = false;
  DateTime _lastNotify = DateTime.fromMillisecondsSinceEpoch(0);
  Timer? _saveTimer;

  List<DownloadTask> get tasks => List<DownloadTask>.unmodifiable(_tasks);
  List<DownloadTask> get activeTasks =>
      _tasks.where((t) => t.status.isActive).toList(growable: false);
  List<DownloadTask> get completedTasks =>
      _tasks.where((t) => t.status == DownloadStatus.completed).toList(growable: false);
  List<DownloadTask> get playableTasks =>
      completedTasks.where((t) => t.hasLocalFile).toList(growable: false);

  static bool canDownload(StreamVariant variant) {
    if (variant.isLive || variant.url.isEmpty) return false;
    final uri = Uri.tryParse(variant.url);
    if (uri == null || uri.scheme == 'file') return false;
    final protocol = variant.protocol == StreamProtocol.unknown
        ? StreamProtocol.fromUrl(variant.url)
        : variant.protocol;
    return protocol == StreamProtocol.mp4 || protocol == StreamProtocol.hls;
  }
  int get activeCount => activeTasks.length;

  Directory? get root => _root;

  Future<void> init({String? rootOverride}) async {
    if (_initialized) return;
    if (rootOverride != null) {
      _root = Directory(rootOverride);
    } else {
      final docs = await getApplicationDocumentsDirectory();
      _root = Directory('${docs.path}/oxyy_downloads');
    }
    await _root!.create(recursive: true);
    await _load();
    await _validateCompletedFiles();
    _initialized = true;
    // Reanudar automáticamente la cola.
    unawaited(_pump());
  }

  // -- API pública ---------------------------------------------------------

  DownloadTask enqueue({
    required String title,
    required StreamVariant variant,
    String? posterUrl,
    String? animeId,
    int? episodeNumber,
  }) {
    if (!_initialized) {
      throw StateError('DownloadManager debe inicializarse antes de encolar descargas');
    }
    if (!canDownload(variant)) {
      throw UnsupportedError('Esta fuente no permite descarga local (solo MP4 y HLS VOD)');
    }
    final existing = _tasks.where(
      (t) =>
          t.variant.url == variant.url &&
          t.status != DownloadStatus.canceled &&
          t.status != DownloadStatus.failed,
    );
    if (existing.isNotEmpty) return existing.first;

    final task = DownloadTask(
      id: 'dl_${DateTime.now().microsecondsSinceEpoch}_${_tasks.length}',
      title: title,
      variant: variant,
      posterUrl: posterUrl,
      animeId: animeId,
      episodeNumber: episodeNumber,
    );
    _tasks.insert(0, task);
    _scheduleSave();
    notifyListeners();
    unawaited(_pump());
    return task;
  }

  void pause(String id) {
    final task = _byId(id);
    if (task == null || task.status.isFinished) return;
    _jobs[id]?.pauseRequested = true;
    if (task.status == DownloadStatus.queued) {
      task.status = DownloadStatus.paused;
      task.updatedAt = DateTime.now();
      notifyListeners();
      _scheduleSave();
    }
  }

  void resume(String id) {
    final task = _byId(id);
    if (task == null) return;
    if (task.status != DownloadStatus.paused &&
        task.status != DownloadStatus.failed &&
        task.status != DownloadStatus.canceled) {
      return;
    }
    task.status = DownloadStatus.queued;
    task.error = null;
    task.speedBps = 0;
    task.updatedAt = DateTime.now();
    notifyListeners();
    _scheduleSave();
    unawaited(_pump());
  }

  void cancel(String id) {
    final task = _byId(id);
    if (task == null) return;
    _jobs[id]?.cancelRequested = true;
    if (task.status == DownloadStatus.queued || task.status == DownloadStatus.paused) {
      task.status = DownloadStatus.canceled;
      task.updatedAt = DateTime.now();
      notifyListeners();
      _scheduleSave();
    }
  }

  Future<void> remove(String id, {bool deleteFile = true}) async {
    final task = _byId(id);
    if (task == null) return;
    cancel(id);
    _jobs[id]?.cancelRequested = true;
    _tasks.remove(task);
    notifyListeners();
    _scheduleSave();
    if (deleteFile) {
      await _deleteQuietly(task.filePath);
      await _deleteQuietly(_workDir(task.id).path);
    }
  }

  void retry(String id) => resume(id);

  Future<void> clearCompleted() async {
    final completed = _tasks.where((t) => t.status == DownloadStatus.completed).toList();
    _tasks.removeWhere((t) => t.status == DownloadStatus.completed);
    notifyListeners();
    _scheduleSave();
    for (final task in completed) {
      await _deleteQuietly(task.filePath);
    }
  }

  Future<bool> fileAvailable(DownloadTask task) async {
    final path = task.filePath;
    if (task.status != DownloadStatus.completed || path == null || path.isEmpty) return false;
    try {
      final file = File(path);
      return await file.exists() && await file.length() > 0;
    } catch (_) {
      return false;
    }
  }

  Future<void> _validateCompletedFiles() async {
    var changed = false;
    for (final task in _tasks.where((t) => t.status == DownloadStatus.completed)) {
      if (!await fileAvailable(task)) {
        task.status = DownloadStatus.failed;
        task.error = 'El archivo descargado ya no está disponible. Vuelve a descargarlo.';
        task.filePath = null;
        task.updatedAt = DateTime.now();
        changed = true;
      }
    }
    if (changed) {
      notifyListeners();
      _scheduleSave();
    }
  }

  DownloadTask? byId(String id) => _byId(id);

  // -- Cola ----------------------------------------------------------------

  Future<void> _pump() async {
    if (_pumping) return;
    _pumping = true;
    try {
      while (true) {
        final running = _tasks.where((t) => t.status.isActive).length;
        if (running >= maxConcurrent) break;
        final next = _tasks.firstWhereOrNull((t) => t.status == DownloadStatus.queued);
        if (next == null) break;
        final job = _Job();
        _jobs[next.id] = job;
        next.status = DownloadStatus.preparing;
        next.error = null;
        next.updatedAt = DateTime.now();
        notifyListeners();
        unawaited(_run(next, job));
      }
    } finally {
      _pumping = false;
    }
  }

  Future<void> _run(DownloadTask task, _Job job) async {
    final meter = SpeedMeter();
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 20)
      ..idleTimeout = const Duration(seconds: 30)
      ..autoUncompress = false
      ..maxConnectionsPerHost = math.max(hlsWorkers, 4);

    final dir = _workDir(task.id);
    try {
      await dir.create(recursive: true);
      task.status = DownloadStatus.downloading;
      task.receivedBytes = 0;
      task.segmentsDone = 0;
      task.updatedAt = DateTime.now();
      notifyListeners();

      final isHls = task.variant.protocol == StreamProtocol.hls ||
          task.variant.url.contains('.m3u8');

      String outputBase;
      if (isHls) {
        outputBase = await _downloadHls(task, job, dir, client, meter);
      } else {
        outputBase = await _downloadDirect(task, job, dir, client, meter);
      }

      if (job.cancelRequested) throw _JobAbort(paused: false);

      task.status = DownloadStatus.muxing;
      task.speedBps = 0;
      task.updatedAt = DateTime.now();
      notifyListeners();

      final finalPath = await _finalize(task, dir, outputBase, isHls, meter);

      final finalFile = File(finalPath);
      if (!await finalFile.exists() || await finalFile.length() <= 0) {
        throw StateError('La descarga terminó sin generar un archivo reproducible');
      }
      task.filePath = finalPath;
      task.status = DownloadStatus.completed;
      task.completedAt = DateTime.now();
      task.updatedAt = DateTime.now();
      task.speedBps = 0;
      if (task.totalBytes <= 0) {
        task.totalBytes = await _lengthQuietly(finalPath);
      }
      task.receivedBytes = task.totalBytes;
      notifyListeners();
      _scheduleSave();
      await _deleteQuietly(dir.path);
    } on _JobAbort catch (e) {
      if (e.paused) {
        task.status = DownloadStatus.paused;
      } else {
        task.status = DownloadStatus.canceled;
        await _deleteQuietly(dir.path);
      }
      task.speedBps = 0;
      task.updatedAt = DateTime.now();
      notifyListeners();
      _scheduleSave();
    } catch (e) {
      task.status = DownloadStatus.failed;
      task.error = e.toString();
      task.speedBps = 0;
      task.updatedAt = DateTime.now();
      notifyListeners();
      _scheduleSave();
    } finally {
      client.close(force: true);
      _jobs.remove(task.id);
      unawaited(_pump());
    }
  }

  // -- Descarga directa (MP4) ---------------------------------------------

  Future<String> _downloadDirect(
    DownloadTask task,
    _Job job,
    Directory dir,
    HttpClient client,
    SpeedMeter meter,
  ) async {
    final uri = Uri.parse(task.variant.url);
    final part = File('${dir.path}/video.part');
    var start = await part.exists() ? await part.length() : 0;

    final req = await client.getUrl(uri);
    _applyHeaders(req, task.variant.headers, referer: task.variant.pageUrl);
    if (start > 0) {
      req.headers.set(HttpHeaders.rangeHeader, 'bytes=$start-');
    }
    final resp = await req.close();

    if (resp.statusCode == HttpStatus.partialContent) {
      final len = resp.contentLength;
      task.totalBytes = len > 0 ? start + len : 0;
    } else if (resp.statusCode == HttpStatus.ok) {
      if (start > 0) {
        // El servidor ignoró el Range: reiniciar desde cero.
        start = 0;
        await part.delete();
      }
      task.totalBytes = resp.contentLength > 0 ? resp.contentLength : 0;
    } else {
      throw HttpException('HTTP ${resp.statusCode} al descargar ${uri.host}', uri: uri);
    }

    task.receivedBytes = start;
    final sink = part.openWrite(
      mode: start > 0 ? FileMode.append : FileMode.write,
    );
    try {
      await for (final chunk in resp) {
        if (job.aborted) throw _JobAbort(paused: job.pauseRequested);
        sink.add(chunk);
        task.receivedBytes += chunk.length;
        meter.add(chunk.length);
        _tick(task, meter);
      }
      await sink.flush();
    } finally {
      await sink.close();
    }

    if (job.aborted) throw _JobAbort(paused: job.pauseRequested);
    if (task.totalBytes > 0 && task.receivedBytes < task.totalBytes) {
      throw HttpException(
        'Descarga incompleta: ${task.receivedBytes}/${task.totalBytes} bytes',
        uri: uri,
      );
    }
    final ext = _guessExtension(task.variant, fallback: 'mp4');
    final out = '${dir.path}/video.$ext';
    await part.rename(out);
    return out;
  }

  // -- Descarga HLS --------------------------------------------------------

  Future<String> _downloadHls(
    DownloadTask task,
    _Job job,
    Directory dir,
    HttpClient client,
    SpeedMeter meter,
  ) async {
    final media = await _resolveMedia(
      Uri.parse(task.variant.url),
      task.variant.headers,
      client,
      height: task.variant.height,
      depth: 0,
    );

    if (media.segments.isEmpty) {
      throw StateError('La playlist HLS no contiene segmentos');
    }
    if (media.isLive) {
      throw StateError('No se puede descargar un stream en directo (sin #EXT-X-ENDLIST)');
    }

    task.segmentsTotal = media.segments.length;
    task.segmentsDone = 0;
    if (task.totalBytes <= 0 && task.variant.duration != null) {
      final seconds = task.variant.duration!.inMilliseconds / 1000.0;
      final bw = task.variant.bandwidth;
      if (bw != null && bw > 0) {
        task.totalBytes = (seconds * bw / 8).round();
      }
    }
    notifyListeners();

    final keyCache = <String, Uint8List>{};
    final segDir = Directory('${dir.path}/segments');
    await segDir.create(recursive: true);

    // Init segment (fMP4 / CMAF).
    String? initPath;
    if (media.initSegment != null) {
      final f = await _fetchSegmentFile(
        media.initSegment!,
        segDir,
        -1,
        keyCache,
        client,
        job,
        task,
        meter,
      );
      initPath = f.path;
    }

    final files = List<File?>.filled(media.segments.length, null);
    var cursor = 0;
    Object? workerError;

    Future<void> worker() async {
      while (true) {
        if (job.aborted || workerError != null) return;
        final i = cursor++;
        if (i >= media.segments.length) return;
        try {
          files[i] = await _fetchSegmentFile(
            media.segments[i],
            segDir,
            i,
            keyCache,
            client,
            job,
            task,
            meter,
          );
          task.segmentsDone++;
          _tick(task, meter);
        } catch (e) {
          workerError ??= e;
          return;
        }
      }
    }

    await Future.wait(List<Future<void>>.generate(hlsWorkers, (_) => worker()));
    if (job.aborted) throw _JobAbort(paused: job.pauseRequested);
    if (workerError != null) throw workerError!;

    final parts = <String>[
      if (initPath != null) initPath,
      for (final f in files)
        if (f != null) f.path,
    ];
    if (parts.isEmpty) throw StateError('No se descargó ningún segmento');

    // Audio separado, si la variante lo declara.
    String? audioPath;
    if (task.variant.audioUrl != null && task.variant.audioUrl!.isNotEmpty) {
      try {
        audioPath = await _downloadAudioRendition(
          task,
          job,
          dir,
          client,
          meter,
          Uri.parse(task.variant.audioUrl!),
        );
      } catch (e) {
        task.error = 'Audio separado no disponible: $e';
      }
    }

    final ext = media.segmentExtension;
    final joined = '${dir.path}/video_joined.$ext';
    final result = await _muxer.concat(
      parts: parts,
      output: joined,
      protocol: StreamProtocol.hls,
      onProgress: (done, total) {
        task.status = DownloadStatus.muxing;
      },
    );
    if (result.warnings.isNotEmpty) {
      task.error = result.warnings.join(' · ');
    }

    // Guardamos la ruta del audio para la fase de finalización.
    if (audioPath != null) {
      _audioPaths[task.id] = audioPath;
    }
    return joined;
  }

  final Map<String, String> _audioPaths = <String, String>{};

  Future<String> _downloadAudioRendition(
    DownloadTask task,
    _Job job,
    Directory dir,
    HttpClient client,
    SpeedMeter meter,
    Uri audioUri,
  ) async {
    final media = await _resolveMedia(
      audioUri,
      task.variant.headers,
      client,
      height: null,
      depth: 0,
    );
    final keyCache = <String, Uint8List>{};
    final segDir = Directory('${dir.path}/audio_segments');
    await segDir.create(recursive: true);

    final files = <String>[];
    if (media.initSegment != null) {
      final f = await _fetchSegmentFile(
        media.initSegment!,
        segDir,
        -1,
        keyCache,
        client,
        job,
        task,
        meter,
      );
      files.add(f.path);
    }
    for (var i = 0; i < media.segments.length; i++) {
      if (job.aborted) throw _JobAbort(paused: job.pauseRequested);
      final f = await _fetchSegmentFile(
        media.segments[i],
        segDir,
        i,
        keyCache,
        client,
        job,
        task,
        meter,
      );
      files.add(f.path);
    }
    final out = '${dir.path}/audio.${media.segmentExtension}';
    await _muxer.concat(
      parts: files,
      output: out,
      protocol: StreamProtocol.hls,
    );
    return out;
  }

  Future<File> _fetchSegmentFile(
    HlsSegment seg,
    Directory dir,
    int index,
    Map<String, Uint8List> keyCache,
    HttpClient client,
    _Job job,
    DownloadTask task,
    SpeedMeter meter,
  ) async {
    final name = index < 0 ? 'init' : 'seg_${index.toString().padLeft(6, '0')}';
    final file = File('${dir.path}/$name.bin');
    if (await file.exists() && await file.length() > 0) {
      final len = await file.length();
      meter.add(len);
      return file;
    }

    final raw = await _fetchBytes(
      seg.uri,
      task.variant.headers,
      client: client,
      job: job,
      meter: meter,
      task: task,
      range: seg.byteRange,
    );

    Uint8List data = raw;
    if (seg.key != null && seg.key!.isAes128) {
      final key = await _loadKey(seg.key!, keyCache, client, task.variant.headers);
      data = AesCbc.decrypt(
        key: key,
        iv: seg.key!.ivFor(seg.sequence),
        data: raw,
      );
    }
    await file.writeAsBytes(data, flush: false);
    return file;
  }

  Future<Uint8List> _fetchBytes(
    Uri uri,
    Map<String, String> headers, {
    required HttpClient client,
    required _Job job,
    required SpeedMeter meter,
    required DownloadTask task,
    HlsByteRange? range,
    int retries = 2,
  }) async {
    Object? lastError;
    for (var attempt = 0; attempt <= retries; attempt++) {
      try {
        final req = await client.getUrl(uri);
        _applyHeaders(req, headers, referer: null);
        if (range != null) {
          req.headers.set(
            HttpHeaders.rangeHeader,
            'bytes=${range.offset}-${range.offset + range.length - 1}',
          );
        }
        final resp = await req.close();
        if (resp.statusCode < 200 || resp.statusCode >= 300) {
          await resp.drain<void>();
          throw HttpException('HTTP ${resp.statusCode}', uri: uri);
        }
        final builder = BytesBuilder(copy: false);
        await for (final chunk in resp) {
          if (job.aborted) throw _JobAbort(paused: job.pauseRequested);
          builder.add(chunk);
          meter.add(chunk.length);
          _tick(task, meter);
        }
        return builder.takeBytes();
      } catch (e) {
        if (e is _JobAbort) rethrow;
        lastError = e;
        if (attempt < retries) {
          await Future<void>.delayed(Duration(milliseconds: 400 * (attempt + 1)));
        }
      }
    }
    throw HttpException('Fallo al descargar segmento: $lastError', uri: uri);
  }

  Future<Uint8List> _loadKey(
    HlsKey key,
    Map<String, Uint8List> cache,
    HttpClient client,
    Map<String, String> headers,
  ) async {
    final uri = key.uri;
    if (uri == null || uri.isEmpty) throw StateError('EXT-X-KEY sin URI');
    final cached = cache[uri];
    if (cached != null) return cached;
    final req = await client.getUrl(Uri.parse(uri));
    _applyHeaders(req, headers, referer: null);
    final resp = await req.close();
    if (resp.statusCode < 200 || resp.statusCode >= 300) {
      throw HttpException('No se pudo obtener la clave AES (${resp.statusCode})');
    }
    final builder = BytesBuilder(copy: false);
    await for (final chunk in resp) {
      builder.add(chunk);
    }
    final bytes = builder.takeBytes();
    if (bytes.length != 16) {
      throw StateError('Clave AES inválida: ${bytes.length} bytes');
    }
    cache[uri] = bytes;
    return bytes;
  }

  Future<HlsMediaPlaylist> _resolveMedia(
    Uri uri,
    Map<String, String> headers,
    HttpClient client, {
    int? height,
    required int depth,
  }) async {
    if (depth > 3) throw StateError('Demasiados niveles de playlist');
    final body = await _fetchText(uri, headers, client);
    final parsed = HlsParser.parse(body, uri);
    if (parsed is HlsMedia) return parsed.media;
    final master = (parsed as HlsMaster).master;
    final chosen = (height != null ? master.variantForHeight(height) : null) ??
        master.best ??
        (master.variants.isNotEmpty ? master.variants.first : null);
    if (chosen == null) throw StateError('El manifiesto maestro no tiene variantes');
    return _resolveMedia(chosen.uri, headers, client, height: height, depth: depth + 1);
  }

  Future<String> _fetchText(
    Uri uri,
    Map<String, String> headers,
    HttpClient client,
  ) async {
    final req = await client.getUrl(uri);
    _applyHeaders(req, headers, referer: null);
    final resp = await req.close();
    if (resp.statusCode < 200 || resp.statusCode >= 300) {
      throw HttpException('HTTP ${resp.statusCode} al leer playlist', uri: uri);
    }
    final builder = BytesBuilder(copy: false);
    await for (final chunk in resp) {
      builder.add(chunk);
    }
    return utf8.decode(builder.takeBytes(), allowMalformed: true);
  }

  // -- Finalización --------------------------------------------------------

  Future<String> _finalize(
    DownloadTask task,
    Directory dir,
    String joinedPath,
    bool isHls,
    SpeedMeter meter,
  ) async {
    final audioPath = _audioPaths.remove(task.id);
    final baseName = _sanitizeFileName(
      '${task.title} [${task.variant.qualityLabel}] [${task.variant.audio.label}]',
    );
    final outputBase = '${_root!.path}/Oxyy/${baseName}_${task.id.replaceAll(RegExp(r'[^a-zA-Z0-9_-]'), '')}';
    await Directory('${_root!.path}/Oxyy').create(recursive: true);

    if (!isHls) {
      final ext = joinedPath.split('.').last;
      final target = '$outputBase.$ext';
      await File(joinedPath).rename(target);
      return target;
    }

    final result = await _muxer.finalize(
      videoParts: <String>[joinedPath],
      audioPath: audioPath,
      outputBase: outputBase,
      protocol: StreamProtocol.hls,
    );
    if (result.warnings.isNotEmpty && (task.error == null || task.error!.isEmpty)) {
      task.error = result.warnings.join(' · ');
    }
    return result.path;
  }

  // -- Utilidades ----------------------------------------------------------

  void _applyHeaders(
    HttpClientRequest req,
    Map<String, String> headers, {
    String? referer,
  }) {
    var hasUa = false;
    headers.forEach((k, v) {
      final lower = k.toLowerCase();
      if (lower == 'user-agent') hasUa = true;
      if (lower == 'content-length' || lower == 'host') return;
      req.headers.set(k, v);
    });
    if (!hasUa) {
      req.headers.set(HttpHeaders.userAgentHeader, kBrowserUserAgent);
    }
    if (referer != null && referer.isNotEmpty) {
      final hasReferer = headers.keys.any((k) => k.toLowerCase() == 'referer');
      if (!hasReferer) req.headers.set(HttpHeaders.refererHeader, referer);
    }
    req.headers.set(HttpHeaders.acceptEncodingHeader, 'identity');
  }

  void _tick(DownloadTask? task, SpeedMeter meter) {
    final now = DateTime.now();
    if (now.difference(_lastNotify).inMilliseconds < 300) return;
    _lastNotify = now;
    if (task != null) {
      task.speedBps = meter.bps;
      task.updatedAt = now;
    }
    notifyListeners();
  }

  String _guessExtension(StreamVariant v, {required String fallback}) {
    if (v.container != null && v.container!.isNotEmpty) return v.container!;
    final path = Uri.tryParse(v.url)?.path ?? '';
    final dot = path.lastIndexOf('.');
    if (dot != -1 && dot < path.length - 1) {
      final ext = path.substring(dot + 1).toLowerCase();
      if (ext.length <= 5) return ext;
    }
    return fallback;
  }

  String _sanitizeFileName(String raw) {
    final cleaned = raw
        .replaceAll(RegExp(r'[\\/:*?"<>|]'), '_')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    if (cleaned.isEmpty) return 'Oxyy_${DateTime.now().millisecondsSinceEpoch}';
    return cleaned.length > 120 ? cleaned.substring(0, 120) : cleaned;
  }

  Directory _workDir(String id) => Directory('${_root!.path}/.work/$id');

  DownloadTask? _byId(String id) {
    for (final t in _tasks) {
      if (t.id == id) return t;
    }
    return null;
  }

  Future<int> _lengthQuietly(String path) async {
    try {
      return await File(path).length();
    } catch (_) {
      return 0;
    }
  }

  Future<void> _deleteQuietly(String? path) async {
    if (path == null || path.isEmpty) return;
    try {
      final f = File(path);
      if (await f.exists()) {
        await f.delete();
        return;
      }
      final d = Directory(path);
      if (await d.exists()) await d.delete(recursive: true);
    } catch (_) {
      // best-effort
    }
  }

  // -- Persistencia --------------------------------------------------------

  File get _stateFile => File('${_root!.path}/tasks.json');

  Future<void> _load() async {
    try {
      final f = _stateFile;
      if (!await f.exists()) return;
      final raw = await f.readAsString();
      if (raw.trim().isEmpty) return;
      final list = jsonDecode(raw) as List;
      _tasks
        ..clear()
        ..addAll(list
            .whereType<Map>()
            .map((e) => DownloadTask.fromJson(Map<String, dynamic>.from(e))));
      notifyListeners();
    } catch (_) {
      // Estado corrupto: se ignora y se empieza limpio.
    }
  }

  void _scheduleSave() {
    _saveTimer?.cancel();
    _saveTimer = Timer(const Duration(milliseconds: 600), () {
      unawaited(_save());
    });
  }

  Future<void> _save() async {
    try {
      final root = _root;
      if (root == null) return;
      await root.create(recursive: true);
      final payload = jsonEncode(_tasks.map((t) => t.toJson()).toList());
      final tmp = File('${_stateFile.path}.tmp');
      await tmp.writeAsString(payload, flush: true);
      await tmp.rename(_stateFile.path);
    } catch (_) {
      // La persistencia es best-effort.
    }
  }
}

// ---------------------------------------------------------------------------
//  Pequeños helpers
// ---------------------------------------------------------------------------

extension _FirstWhereOrNull<E> on Iterable<E> {
  E? firstWhereOrNull(bool Function(E element) test) {
    for (final e in this) {
      if (test(e)) return e;
    }
    return null;
  }
}

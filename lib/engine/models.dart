// ══════════════════════════════════════════════════════════════════════════════
// OXYY ENGINE · Modelos de dominio del motor de extracción
// ══════════════════════════════════════════════════════════════════════════════
//
// Estos modelos son el contrato compartido entre el motor de scraping, el
// gestor de descargas y el reproductor. Ninguna capa de UI conoce detalles de
// protocolos (HLS/DASH/MP4) ni de cabeceras HTTP: sólo consume estos objetos.

import 'dart:convert';

/// Idioma de la pista de audio de una variante.
///
/// El motor normaliza cualquier etiqueta que encuentre en el HTML ("latino",
/// "lat", "es-419", "castellano", "españa", "jap", "vose"…) a este enum, de
/// modo que el reproductor pueda ofrecer un selector estable.
enum AudioLanguage {
  latino('Latino', 'es-419'),
  castellano('Castellano', 'es-ES'),
  japones('Japonés', 'ja'),
  original('Original', 'und'),
  unknown('Desconocido', 'und');

  const AudioLanguage(this.label, this.code);

  final String label;
  final String code;

  static AudioLanguage fromText(String raw) {
    final t = raw.toLowerCase();
    if (RegExp(r'\blat(ino|am)?\b|latinoamerica|es-419|es_419').hasMatch(t)) {
      return AudioLanguage.latino;
    }
    if (RegExp(r'cast(ellano)?\b|espa[nñ]a|\besp\b|es-es|es_es').hasMatch(t)) {
      return AudioLanguage.castellano;
    }
    if (RegExp(r'\bjap|japon|\bjp\b|\bja\b|vose|subtitulad|sub\b|japanese')
        .hasMatch(t)) {
      return AudioLanguage.japones;
    }
    if (RegExp(r'\boriginal\b|\bund\b|\braw\b').hasMatch(t)) {
      return AudioLanguage.original;
    }
    return AudioLanguage.unknown;
  }

  static AudioLanguage fromCode(String code) {
    final c = code.toLowerCase().replaceAll('_', '-');
    if (c.startsWith('es-419') || c == 'es-la' || c == 'es-mx') {
      return AudioLanguage.latino;
    }
    if (c.startsWith('es')) return AudioLanguage.castellano;
    if (c.startsWith('ja')) return AudioLanguage.japones;
    if (c.startsWith('und') || c.isEmpty) return AudioLanguage.original;
    return AudioLanguage.unknown;
  }

  /// Orden de presentación en el panel del reproductor.
  int get sortOrder => switch (this) {
        AudioLanguage.latino => 0,
        AudioLanguage.castellano => 1,
        AudioLanguage.japones => 2,
        AudioLanguage.original => 3,
        AudioLanguage.unknown => 4,
      };
}

/// Contenedor/protocolo de transporte del flujo.
enum StreamProtocol {
  hls('HLS', 'm3u8'),
  dash('DASH', 'mpd'),
  mp4('MP4', 'mp4'),
  unknown('Desconocido', 'bin');

  const StreamProtocol(this.label, this.extension);

  final String label;
  final String extension;

  bool get isSegmented => this == StreamProtocol.hls || this == StreamProtocol.dash;

  static StreamProtocol fromUrl(String url) {
    final path = Uri.tryParse(url)?.path.toLowerCase() ?? url.toLowerCase();
    if (path.endsWith('.m3u8') || url.toLowerCase().contains('format=m3u8')) {
      return StreamProtocol.hls;
    }
    if (path.endsWith('.mpd')) return StreamProtocol.dash;
    if (path.endsWith('.mp4') ||
        path.endsWith('.m4v') ||
        path.endsWith('.webm') ||
        path.endsWith('.mkv')) {
      return StreamProtocol.mp4;
    }
    return StreamProtocol.unknown;
  }

  static StreamProtocol fromContentType(String? contentType) {
    final ct = (contentType ?? '').toLowerCase();
    if (ct.contains('mpegurl') || ct.contains('x-mpegurl')) {
      return StreamProtocol.hls;
    }
    if (ct.contains('dash+xml')) return StreamProtocol.dash;
    if (ct.contains('video/') || ct.contains('audio/')) {
      return StreamProtocol.mp4;
    }
    return StreamProtocol.unknown;
  }
}

/// Pista de subtítulos independiente (VTT/SRT/ASS).
class SubtitleTrack {
  const SubtitleTrack({
    required this.id,
    required this.label,
    required this.language,
    required this.url,
    this.format = 'vtt',
    this.isDefault = false,
    this.isForced = false,
    this.headers = const {},
  });

  final String id;
  final String label;
  final String language;
  final String url;
  final String format;
  final bool isDefault;
  final bool isForced;
  final Map<String, String> headers;

  SubtitleTrack copyWith({String? label, bool? isDefault}) => SubtitleTrack(
        id: id,
        label: label ?? this.label,
        language: language,
        url: url,
        format: format,
        isDefault: isDefault ?? this.isDefault,
        isForced: isForced,
        headers: headers,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'label': label,
        'language': language,
        'url': url,
        'format': format,
        'default': isDefault,
        'forced': isForced,
        'headers': headers,
      };

  factory SubtitleTrack.fromJson(Map<String, dynamic> j) => SubtitleTrack(
        id: '${j['id']}',
        label: '${j['label'] ?? ''}',
        language: '${j['language'] ?? 'und'}',
        url: '${j['url']}',
        format: '${j['format'] ?? 'vtt'}',
        isDefault: j['default'] == true,
        isForced: j['forced'] == true,
        headers: (j['headers'] as Map?)?.map((k, v) => MapEntry('$k', '$v')) ??
            const {},
      );
}

/// Una fuente reproducible concreta: URL final + metadatos de calidad/audio.
class StreamVariant {
  const StreamVariant({
    required this.id,
    required this.url,
    required this.protocol,
    required this.providerId,
    required this.providerName,
    this.qualityLabel = 'Auto',
    this.width,
    this.height,
    this.bandwidth,
    this.codecs,
    this.audio = AudioLanguage.unknown,
    this.audioTrackName,
    this.audioUrl,
    this.masterUrl,
    this.subtitles = const [],
    this.headers = const {},
    this.pageUrl,
    this.isLive = false,
    this.duration,
    this.container,
  });

  final String id;
  final String url;
  final StreamProtocol protocol;
  final String providerId;
  final String providerName;

  /// Etiqueta legible: "1080p", "720p", "Auto", "Audio 128k"…
  final String qualityLabel;
  final int? width;
  final int? height;
  final int? bandwidth;
  final String? codecs;

  final AudioLanguage audio;

  /// Nombre exacto de la pista de audio en el manifiesto (p. ej. "Español (Latino)").
  final String? audioTrackName;

  /// Playlist de audio separada (HLS con `#EXT-X-MEDIA:TYPE=AUDIO`).
  final String? audioUrl;

  /// Manifiesto maestro del que proviene la variante (si lo hubo).
  final String? masterUrl;

  final List<SubtitleTrack> subtitles;
  final Map<String, String> headers;
  final String? pageUrl;
  final bool isLive;
  final Duration? duration;

  /// Extensión real del contenedor cuando se conoce (ts, m4s, mp4…).
  final String? container;

  int get sortKey => height ?? (bandwidth != null ? bandwidth! ~/ 1000 : 0);

  String get resolutionLabel {
    if (height != null && width != null) return '${width}x$height';
    if (height != null) return '${height}p';
    return qualityLabel;
  }

  StreamVariant copyWith({
    String? id,
    String? url,
    StreamProtocol? protocol,
    String? qualityLabel,
    int? width,
    int? height,
    int? bandwidth,
    String? codecs,
    AudioLanguage? audio,
    String? audioTrackName,
    String? audioUrl,
    String? masterUrl,
    List<SubtitleTrack>? subtitles,
    Map<String, String>? headers,
    String? pageUrl,
    bool? isLive,
    Duration? duration,
    String? container,
  }) =>
      StreamVariant(
        id: id ?? this.id,
        url: url ?? this.url,
        protocol: protocol ?? this.protocol,
        providerId: providerId,
        providerName: providerName,
        qualityLabel: qualityLabel ?? this.qualityLabel,
        width: width ?? this.width,
        height: height ?? this.height,
        bandwidth: bandwidth ?? this.bandwidth,
        codecs: codecs ?? this.codecs,
        audio: audio ?? this.audio,
        audioTrackName: audioTrackName ?? this.audioTrackName,
        audioUrl: audioUrl ?? this.audioUrl,
        masterUrl: masterUrl ?? this.masterUrl,
        subtitles: subtitles ?? this.subtitles,
        headers: headers ?? this.headers,
        pageUrl: pageUrl ?? this.pageUrl,
        isLive: isLive ?? this.isLive,
        duration: duration ?? this.duration,
        container: container ?? this.container,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'url': url,
        'protocol': protocol.name,
        'providerId': providerId,
        'providerName': providerName,
        'qualityLabel': qualityLabel,
        'width': width,
        'height': height,
        'bandwidth': bandwidth,
        'codecs': codecs,
        'audio': audio.name,
        'audioTrackName': audioTrackName,
        'audioUrl': audioUrl,
        'masterUrl': masterUrl,
        'subtitles': subtitles.map((s) => s.toJson()).toList(),
        'headers': headers,
        'pageUrl': pageUrl,
        'isLive': isLive,
        'durationMs': duration?.inMilliseconds,
        'container': container,
      };

  factory StreamVariant.fromJson(Map<String, dynamic> j) => StreamVariant(
        id: '${j['id']}',
        url: '${j['url']}',
        protocol: StreamProtocol.values.firstWhere(
          (p) => p.name == j['protocol'],
          orElse: () => StreamProtocol.fromUrl('${j['url']}'),
        ),
        providerId: '${j['providerId'] ?? ''}',
        providerName: '${j['providerName'] ?? ''}',
        qualityLabel: '${j['qualityLabel'] ?? 'Auto'}',
        width: (j['width'] as num?)?.toInt(),
        height: (j['height'] as num?)?.toInt(),
        bandwidth: (j['bandwidth'] as num?)?.toInt(),
        codecs: j['codecs'] as String?,
        audio: AudioLanguage.values.firstWhere(
          (a) => a.name == j['audio'],
          orElse: () => AudioLanguage.unknown,
        ),
        audioTrackName: j['audioTrackName'] as String?,
        audioUrl: j['audioUrl'] as String?,
        masterUrl: j['masterUrl'] as String?,
        subtitles: (j['subtitles'] as List?)
                ?.map((e) => SubtitleTrack.fromJson(e as Map<String, dynamic>))
                .toList() ??
            const [],
        headers:
            (j['headers'] as Map?)?.map((k, v) => MapEntry('$k', '$v')) ?? const {},
        pageUrl: j['pageUrl'] as String?,
        isLive: j['isLive'] == true,
        duration: j['durationMs'] == null
            ? null
            : Duration(milliseconds: (j['durationMs'] as num).toInt()),
        container: j['container'] as String?,
      );
}

/// Resultado completo de extraer un episodio de un proveedor.
class EpisodeStreams {
  EpisodeStreams({
    required this.title,
    required this.providerId,
    required this.providerName,
    required this.variants,
    this.pageUrl,
    this.subtitles = const [],
    this.warnings = const [],
    DateTime? fetchedAt,
  }) : fetchedAt = fetchedAt ?? DateTime.now();

  final String title;
  final String providerId;
  final String providerName;
  final String? pageUrl;
  final List<StreamVariant> variants;
  final List<SubtitleTrack> subtitles;
  final List<String> warnings;
  final DateTime fetchedAt;

  bool get isEmpty => variants.isEmpty;

  /// Todas las pistas de subtítulos (propias + las declaradas por variante),
  /// deduplicadas por URL.
  List<SubtitleTrack> get allSubtitles {
    final map = <String, SubtitleTrack>{};
    for (final s in subtitles) {
      map.putIfAbsent(s.url, () => s);
    }
    for (final v in variants) {
      for (final s in v.subtitles) {
        map.putIfAbsent(s.url, () => s);
      }
    }
    return map.values.toList()
      ..sort((a, b) {
        if (a.isDefault != b.isDefault) return a.isDefault ? -1 : 1;
        return a.label.compareTo(b.label);
      });
  }

  List<AudioLanguage> get availableAudio {
    final set = <AudioLanguage>{for (final v in variants) v.audio};
    final list = set.toList()..sort((a, b) => a.sortOrder.compareTo(b.sortOrder));
    return list;
  }

  /// Variantes ordenadas de mayor a menor calidad.
  List<StreamVariant> get sortedVariants =>
      [...variants]..sort((a, b) => b.sortKey.compareTo(a.sortKey));

  StreamVariant? bestFor(AudioLanguage? audio, {int? preferredHeight}) {
    var pool = sortedVariants;
    if (audio != null) {
      final filtered = pool.where((v) => v.audio == audio).toList();
      if (filtered.isNotEmpty) pool = filtered;
    }
    if (preferredHeight != null) {
      final exact = pool.where((v) => v.height == preferredHeight).toList();
      if (exact.isNotEmpty) return exact.first;
    }
    return pool.isEmpty ? null : pool.first;
  }
}

/// Elemento de catálogo devuelto por un proveedor.
class SearchHit {
  const SearchHit({
    required this.id,
    required this.title,
    required this.url,
    required this.providerId,
    this.cover,
    this.subtitle,
    this.extra = const {},
  });

  final String id;
  final String title;
  final String url;
  final String providerId;
  final String? cover;
  final String? subtitle;
  final Map<String, dynamic> extra;
}

/// Error aislado de un proveedor (no aborta la extracción en paralelo).
class ProviderError {
  const ProviderError({
    required this.providerId,
    required this.providerName,
    required this.message,
  });

  final String providerId;
  final String providerName;
  final String message;

  @override
  String toString() => '$providerName: $message';
}

/// Agregado de una extracción multi-proveedor en paralelo.
class ProviderBatch {
  ProviderBatch({
    required this.results,
    required this.errors,
    required this.elapsed,
  });

  final List<EpisodeStreams> results;
  final List<ProviderError> errors;
  final Duration elapsed;

  bool get isEmpty => results.every((r) => r.isEmpty);

  List<StreamVariant> get allVariants =>
      [for (final r in results) ...r.variants];

  List<SubtitleTrack> get allSubtitles {
    final map = <String, SubtitleTrack>{};
    for (final r in results) {
      for (final s in r.allSubtitles) {
        map.putIfAbsent(s.url, () => s);
      }
    }
    return map.values.toList();
  }
}

/// Utilidades de serialización usadas por la persistencia de descargas.
String encodeJson(Object? value) => jsonEncode(value);

Map<String, dynamic> decodeJsonObject(String source) {
  final decoded = jsonDecode(source);
  if (decoded is Map<String, dynamic>) return decoded;
  throw const FormatException('Se esperaba un objeto JSON');
}

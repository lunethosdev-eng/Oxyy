// ══════════════════════════════════════════════════════════════════════════════
// OXYY ENGINE · Parser HLS (RFC 8216)
// ══════════════════════════════════════════════════════════════════════════════
//
// Soporta:
//   · Master playlists: #EXT-X-STREAM-INF (BANDWIDTH, RESOLUTION, CODECS,
//     FRAME-RATE, AUDIO, SUBTITLES) y #EXT-X-MEDIA (audio/subtítulos por idioma).
//   · Media playlists: #EXTINF, #EXT-X-MAP (init de fMP4), #EXT-X-KEY
//     (AES-128 con IV explícito o derivado), #EXT-X-BYTERANGE, discontinuidades,
//     #EXT-X-ENDLIST y playlists en vivo.
//   · Resolución de URIs relativas contra la URI del manifiesto.

import 'aes.dart';

/// Parser de listas de atributos `CLAVE=VALOR,CLAVE="VALOR,CON,COMAS"`.
Map<String, String> parseHlsAttributes(String source) {
  final out = <String, String>{};
  var i = 0;
  while (i < source.length) {
    while (i < source.length && (source[i] == ',' || source[i] == ' ')) {
      i++;
    }
    if (i >= source.length) break;
    final eq = source.indexOf('=', i);
    if (eq == -1) break;
    final key = source.substring(i, eq).trim().toUpperCase();
    i = eq + 1;
    String value;
    if (i < source.length && source[i] == '"') {
      final end = source.indexOf('"', i + 1);
      value = end == -1 ? source.substring(i + 1) : source.substring(i + 1, end);
      i = end == -1 ? source.length : end + 1;
    } else {
      final comma = source.indexOf(',', i);
      value = comma == -1 ? source.substring(i) : source.substring(i, comma);
      i = comma == -1 ? source.length : comma;
    }
    out[key] = value.trim();
  }
  return out;
}

class HlsByteRange {
  const HlsByteRange(this.length, this.offset);
  final int length;
  final int offset;

  @override
  String toString() => '$length@$offset';
}

class HlsKey {
  const HlsKey({
    required this.method,
    this.uri,
    this.iv,
    this.keyFormat,
  });

  final String method;
  final String? uri;
  final String? iv;
  final String? keyFormat;

  bool get isEncrypted => method.toUpperCase() != 'NONE';
  bool get isAes128 => method.toUpperCase() == 'AES-128';

  /// IV efectivo: el declarado o, si falta, el número de secuencia.
  List<int> ivFor(int sequence) {
    if (iv != null && iv!.isNotEmpty) return AesCbc.parseIv(iv!);
    return AesCbc.ivSequence(sequence);
  }
}

class HlsSegment {
  HlsSegment({
    required this.uri,
    required this.duration,
    required this.sequence,
    this.byteRange,
    this.key,
    this.discontinuity = false,
    this.title,
  });

  final Uri uri;
  final double duration;
  final int sequence;
  final HlsByteRange? byteRange;
  final HlsKey? key;
  final bool discontinuity;
  final String? title;

  bool get isEncrypted => key?.isEncrypted ?? false;
}

class HlsMediaPlaylist {
  HlsMediaPlaylist({
    required this.uri,
    required this.targetDuration,
    required this.mediaSequence,
    required this.segments,
    required this.isEndList,
    this.initSegment,
    this.version = 3,
    this.playlistType,
  });

  final Uri uri;
  final int targetDuration;
  final int mediaSequence;
  final List<HlsSegment> segments;
  final bool isEndList;
  final HlsSegment? initSegment;
  final int version;
  final String? playlistType;

  bool get isLive => !isEndList;

  Duration get totalDuration => Duration(
        milliseconds:
            (segments.fold<double>(0, (a, s) => a + s.duration) * 1000).round(),
      );

  bool get hasEncryption => segments.any((s) => s.isEncrypted);

  /// Extensión dominante de los segmentos (`ts`, `m4s`, `mp4`…).
  String get segmentExtension {
    if (initSegment != null) return 'mp4';
    if (segments.isEmpty) return 'ts';
    final path = segments.first.uri.path.toLowerCase();
    final dot = path.lastIndexOf('.');
    if (dot == -1 || dot == path.length - 1) return 'ts';
    final ext = path.substring(dot + 1);
    return ext.length <= 5 ? ext : 'ts';
  }
}

class HlsRendition {
  const HlsRendition({
    required this.type,
    required this.groupId,
    required this.name,
    this.language,
    this.uri,
    this.isDefault = false,
    this.isForced = false,
    this.channels,
    this.characteristics,
  });

  final String type; // AUDIO | SUBTITLES | CLOSED-CAPTIONS
  final String groupId;
  final String name;
  final String? language;
  final Uri? uri;
  final bool isDefault;
  final bool isForced;
  final String? channels;
  final String? characteristics;

  bool get isAudio => type.toUpperCase() == 'AUDIO';
  bool get isSubtitles => type.toUpperCase() == 'SUBTITLES';
}

class HlsVariant {
  const HlsVariant({
    required this.uri,
    required this.bandwidth,
    this.averageBandwidth,
    this.width,
    this.height,
    this.codecs,
    this.frameRate,
    this.audioGroup,
    this.subtitleGroup,
    this.hdcpLevel,
  });

  final Uri uri;
  final int bandwidth;
  final int? averageBandwidth;
  final int? width;
  final int? height;
  final String? codecs;
  final double? frameRate;
  final String? audioGroup;
  final String? subtitleGroup;
  final String? hdcpLevel;

  String get qualityLabel => height != null ? '${height}p' : '${bandwidth ~/ 1000}k';
}

class HlsMasterPlaylist {
  HlsMasterPlaylist({
    required this.uri,
    required this.variants,
    required this.renditions,
    this.version = 3,
  });

  final Uri uri;
  final List<HlsVariant> variants;
  final List<HlsRendition> renditions;
  final int version;

  List<HlsRendition> get audioRenditions =>
      renditions.where((r) => r.isAudio && r.uri != null).toList();

  List<HlsRendition> get subtitleRenditions =>
      renditions.where((r) => r.isSubtitles && r.uri != null).toList();

  HlsVariant? get best {
    if (variants.isEmpty) return null;
    return variants.reduce((a, b) => a.bandwidth >= b.bandwidth ? a : b);
  }

  HlsVariant? variantForHeight(int height) {
    final sorted = [...variants]..sort((a, b) => (b.height ?? 0).compareTo(a.height ?? 0));
    for (final v in sorted) {
      if ((v.height ?? 0) <= height) return v;
    }
    return sorted.isEmpty ? null : sorted.last;
  }

  List<HlsRendition> audioFor(HlsVariant v) {
    if (v.audioGroup == null) return const [];
    return renditions
        .where((r) => r.isAudio && r.groupId == v.audioGroup && r.uri != null)
        .toList();
  }

  List<HlsRendition> subtitlesFor(HlsVariant v) {
    if (v.subtitleGroup == null) return const [];
    return renditions
        .where((r) => r.isSubtitles && r.groupId == v.subtitleGroup && r.uri != null)
        .toList();
  }
}

sealed class HlsPlaylist {
  HlsPlaylist(this.uri);
  final Uri uri;
}

class HlsMaster extends HlsPlaylist {
  HlsMaster(this.master) : super(master.uri);
  final HlsMasterPlaylist master;
}

class HlsMedia extends HlsPlaylist {
  HlsMedia(this.media) : super(media.uri);
  final HlsMediaPlaylist media;
}

class HlsParser {
  HlsParser._();

  static bool looksLikePlaylist(String body) {
    final head = body.trimLeft();
    return head.startsWith('#EXTM3U');
  }

  static bool isMaster(String body) => body.contains('#EXT-X-STREAM-INF');

  static HlsPlaylist parse(String body, Uri baseUri) {
    if (!looksLikePlaylist(body)) {
      throw const FormatException('El contenido no es una playlist HLS');
    }
    if (isMaster(body)) {
      return HlsMaster(parseMaster(body, baseUri));
    }
    return HlsMedia(parseMedia(body, baseUri));
  }

  static HlsMasterPlaylist parseMaster(String body, Uri baseUri) {
    final variants = <HlsVariant>[];
    final renditions = <HlsRendition>[];
    var version = 3;

    Map<String, String>? pendingVariant;
    final lines = const LineSplitter().convert(body);
    for (var raw in lines) {
      final line = raw.trim();
      if (line.isEmpty) continue;

      if (line.startsWith('#EXT-X-VERSION:')) {
        version = int.tryParse(line.substring(15)) ?? version;
        continue;
      }
      if (line.startsWith('#EXT-X-MEDIA:')) {
        final attrs = parseHlsAttributes(line.substring(13));
        final uri = attrs['URI'];
        renditions.add(HlsRendition(
          type: attrs['TYPE'] ?? '',
          groupId: attrs['GROUP-ID'] ?? '',
          name: attrs['NAME'] ?? attrs['LANGUAGE'] ?? 'Pista',
          language: attrs['LANGUAGE'],
          uri: uri == null ? null : baseUri.resolve(uri),
          isDefault: (attrs['DEFAULT'] ?? '').toUpperCase() == 'YES',
          isForced: (attrs['FORCED'] ?? '').toUpperCase() == 'YES',
          channels: attrs['CHANNELS'],
          characteristics: attrs['CHARACTERISTICS'],
        ));
        continue;
      }
      if (line.startsWith('#EXT-X-STREAM-INF:')) {
        pendingVariant = parseHlsAttributes(line.substring(18));
        continue;
      }
      if (line.startsWith('#')) continue;

      if (pendingVariant != null) {
        final attrs = pendingVariant;
        pendingVariant = null;
        final resolution = attrs['RESOLUTION'];
        int? width;
        int? height;
        if (resolution != null && resolution.contains('x')) {
          final parts = resolution.split('x');
          width = int.tryParse(parts[0]);
          height = parts.length > 1 ? int.tryParse(parts[1]) : null;
        }
        variants.add(HlsVariant(
          uri: baseUri.resolve(line),
          bandwidth: int.tryParse(attrs['BANDWIDTH'] ?? '') ?? 0,
          averageBandwidth: int.tryParse(attrs['AVERAGE-BANDWIDTH'] ?? ''),
          width: width,
          height: height,
          codecs: attrs['CODECS'],
          frameRate: double.tryParse(attrs['FRAME-RATE'] ?? ''),
          audioGroup: attrs['AUDIO'],
          subtitleGroup: attrs['SUBTITLES'],
          hdcpLevel: attrs['HDCP-LEVEL'],
        ));
      }
    }
    return HlsMasterPlaylist(
      uri: baseUri,
      variants: variants,
      renditions: renditions,
      version: version,
    );
  }

  static HlsMediaPlaylist parseMedia(String body, Uri baseUri) {
    final segments = <HlsSegment>[];
    var targetDuration = 6;
    var mediaSequence = 0;
    var isEndList = false;
    var version = 3;
    String? playlistType;
    HlsSegment? initSegment;
    HlsKey? currentKey;
    HlsByteRange? pendingRange;
    var pendingDuration = 0.0;
    String? pendingTitle;
    var discontinuity = false;
    var sequence = 0;
    var sawSequenceTag = false;

    for (var raw in const LineSplitter().convert(body)) {
      final line = raw.trim();
      if (line.isEmpty) continue;

      if (line.startsWith('#EXT-X-TARGETDURATION:')) {
        targetDuration = int.tryParse(line.substring(22)) ?? targetDuration;
        continue;
      }
      if (line.startsWith('#EXT-X-MEDIA-SEQUENCE:')) {
        mediaSequence = int.tryParse(line.substring(22)) ?? 0;
        sequence = mediaSequence;
        sawSequenceTag = true;
        continue;
      }
      if (line.startsWith('#EXT-X-VERSION:')) {
        version = int.tryParse(line.substring(15)) ?? version;
        continue;
      }
      if (line.startsWith('#EXT-X-PLAYLIST-TYPE:')) {
        playlistType = line.substring(21);
        continue;
      }
      if (line.startsWith('#EXT-X-ENDLIST')) {
        isEndList = true;
        continue;
      }
      if (line.startsWith('#EXT-X-DISCONTINUITY') && !line.startsWith('#EXT-X-DISCONTINUITY-SEQUENCE')) {
        discontinuity = true;
        continue;
      }
      if (line.startsWith('#EXT-X-KEY:')) {
        final attrs = parseHlsAttributes(line.substring(11));
        final method = (attrs['METHOD'] ?? 'NONE').toUpperCase();
        final uri = attrs['URI'];
        currentKey = HlsKey(
          method: method,
          uri: uri == null ? null : baseUri.resolve(uri).toString(),
          iv: attrs['IV'],
          keyFormat: attrs['KEYFORMAT'],
        );
        continue;
      }
      if (line.startsWith('#EXT-X-MAP:')) {
        final attrs = parseHlsAttributes(line.substring(11));
        final uri = attrs['URI'];
        if (uri != null) {
          final range = _parseRange(attrs['BYTERANGE']);
          initSegment = HlsSegment(
            uri: baseUri.resolve(uri),
            duration: 0,
            sequence: -1,
            byteRange: range,
            key: currentKey,
          );
        }
        continue;
      }
      if (line.startsWith('#EXTINF:')) {
        final value = line.substring(8);
        final comma = value.indexOf(',');
        pendingDuration = double.tryParse(
              (comma == -1 ? value : value.substring(0, comma)).trim(),
            ) ??
            0;
        pendingTitle = comma == -1 ? null : value.substring(comma + 1).trim();
        continue;
      }
      if (line.startsWith('#EXT-X-BYTERANGE:')) {
        pendingRange = _parseRange(line.substring(17));
        continue;
      }
      if (line.startsWith('#')) continue;

      // Línea de URI de segmento.
      segments.add(HlsSegment(
        uri: baseUri.resolve(line),
        duration: pendingDuration,
        sequence: sawSequenceTag ? sequence : segments.length,
        byteRange: pendingRange,
        key: currentKey,
        discontinuity: discontinuity,
        title: pendingTitle,
      ));
      if (!sawSequenceTag) sequence++;
      pendingRange = null;
      pendingDuration = 0;
      pendingTitle = null;
      discontinuity = false;
    }

    return HlsMediaPlaylist(
      uri: baseUri,
      targetDuration: targetDuration,
      mediaSequence: mediaSequence,
      segments: segments,
      isEndList: isEndList,
      initSegment: initSegment,
      version: version,
      playlistType: playlistType,
    );
  }

  static HlsByteRange? _parseRange(String? raw) {
    if (raw == null || raw.isEmpty) return null;
    final at = raw.indexOf('@');
    if (at == -1) {
      final len = int.tryParse(raw);
      return len == null ? null : HlsByteRange(len, 0);
    }
    final len = int.tryParse(raw.substring(0, at));
    final off = int.tryParse(raw.substring(at + 1));
    if (len == null || off == null) return null;
    return HlsByteRange(len, off);
  }
}

/// Pequeño helper para no importar `dart:convert` sólo por `LineSplitter`.
class LineSplitter {
  const LineSplitter();
  List<String> convert(String input) => input.split(RegExp(r'\r?\n'));
}

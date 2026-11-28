// ══════════════════════════════════════════════════════════════════════════════
// OXYY ENGINE · Subtítulos (WebVTT / SRT) para el reproductor
// ══════════════════════════════════════════════════════════════════════════════
//
// El reproductor no delega los subtítulos al SO: los descarga, los parsea y los
// pinta él mismo. Así funcionan igual las pistas HLS (`#EXT-X-MEDIA:TYPE=
// SUBTITLES`), los `.vtt` sueltos y los `.srt` clásicos, y se pueden cambiar en
// caliente desde el panel lateral sin recrear el controlador de vídeo.

import 'dart:convert';

import 'package:http/http.dart' as http;

import 'models.dart';

class SubtitleCue {
  const SubtitleCue({
    required this.start,
    required this.end,
    required this.text,
  });

  final Duration start;
  final Duration end;
  final String text;

  bool isActiveAt(Duration position) => position >= start && position < end;

  @override
  String toString() => '[${start.inMilliseconds}-${end.inMilliseconds}] $text';
}

class SubtitleDocument {
  const SubtitleDocument({
    required this.cues,
    this.label = '',
    this.language = 'und',
  });

  final List<SubtitleCue> cues;
  final String label;
  final String language;

  static const empty = SubtitleDocument(cues: []);

  bool get isEmpty => cues.isEmpty;

  /// Búsqueda binaria: los cues están ordenados por tiempo de inicio.
  SubtitleCue? cueAt(Duration position) {
    if (cues.isEmpty) return null;
    var lo = 0;
    var hi = cues.length - 1;
    while (lo <= hi) {
      final mid = (lo + hi) >> 1;
      final cue = cues[mid];
      if (position < cue.start) {
        hi = mid - 1;
      } else if (position >= cue.end) {
        lo = mid + 1;
      } else {
        return cue;
      }
    }
    return null;
  }
}

class SubtitleParser {
  SubtitleParser._();

  static final RegExp _timing = RegExp(
    r'(\d{1,2}:)?(\d{1,2}):(\d{1,2})[.,](\d{1,3})\s*-->\s*(\d{1,2}:)?(\d{1,2}):(\d{1,2})[.,](\d{1,3})',
  );

  static SubtitleDocument parse(
    String content, {
    String label = '',
    String language = 'und',
  }) {
    final normalized = content
        .replaceAll('\r\n', '\n')
        .replaceAll('\r', '\n')
        .replaceFirst('\uFEFF', '');
    final cues = <SubtitleCue>[];
    final blocks = normalized.split(RegExp(r'\n{2,}'));
    for (final block in blocks) {
      final lines = block.split('\n').where((l) => l.trim().isNotEmpty).toList();
      if (lines.isEmpty) continue;
      var timingIndex = -1;
      for (var i = 0; i < lines.length; i++) {
        if (lines[i].contains('-->')) {
          timingIndex = i;
          break;
        }
      }
      if (timingIndex == -1) continue;
      final m = _timing.firstMatch(lines[timingIndex]);
      if (m == null) continue;
      final start = _duration(
        m.group(1),
        m.group(2)!,
        m.group(3)!,
        m.group(4)!,
      );
      final end = _duration(
        m.group(5),
        m.group(6)!,
        m.group(7)!,
        m.group(8)!,
      );
      final text = lines
          .skip(timingIndex + 1)
          .map(_cleanLine)
          .where((l) => l.isNotEmpty)
          .join('\n');
      if (text.isEmpty) continue;
      cues.add(SubtitleCue(start: start, end: end, text: text));
    }
    cues.sort((a, b) => a.start.compareTo(b.start));
    return SubtitleDocument(
      cues: cues,
      label: label,
      language: language,
    );
  }

  static Duration _duration(
    String? hours,
    String minutes,
    String seconds,
    String millis,
  ) {
    final h = hours == null ? 0 : int.tryParse(hours.replaceAll(':', '')) ?? 0;
    final m = int.tryParse(minutes) ?? 0;
    final s = int.tryParse(seconds) ?? 0;
    final ms = int.tryParse(millis.padRight(3, '0').substring(0, 3)) ?? 0;
    return Duration(hours: h, minutes: m, seconds: s, milliseconds: ms);
  }

  static String _cleanLine(String raw) {
    var s = raw;
    // Etiquetas de estilo ASS/SSA y HTML.
    s = s.replaceAll(RegExp(r'\{\\[^}]*\}'), '');
    s = s.replaceAll(RegExp(r'<[^>]+>'), '');
    s = s.replaceAll('&nbsp;', ' ');
    s = s.replaceAll('&amp;', '&');
    s = s.replaceAll('&lt;', '<');
    s = s.replaceAll('&gt;', '>');
    s = s.replaceAll('&quot;', '"');
    s = s.replaceAll('&#39;', "'");
    return s.trim();
  }
}

/// Descarga y cachea documentos de subtítulos.
class SubtitleLoader {
  SubtitleLoader._();

  static final Map<String, SubtitleDocument> _cache = {};

  static Future<SubtitleDocument> load(
    SubtitleTrack track, {
    http.Client? client,
  }) async {
    final cached = _cache[track.url];
    if (cached != null) return cached;

    final ownsClient = client == null;
    final c = client ?? http.Client();
    try {
      final response = await c.get(
        Uri.parse(track.url),
        headers: {
          'User-Agent':
              'Mozilla/5.0 (Linux; Android 14; Pixel 8) AppleWebKit/537.36 '
                  '(KHTML, like Gecko) Chrome/126.0.0.0 Mobile Safari/537.36',
          'Accept': '*/*',
          ...track.headers,
        },
      ).timeout(const Duration(seconds: 20));
      if (response.statusCode != 200) {
        throw SubtitleLoadException(
          'HTTP ${response.statusCode} al descargar subtítulos',
        );
      }
      final body = utf8.decode(response.bodyBytes, allowMalformed: true);
      final doc = SubtitleParser.parse(
        body,
        label: track.label,
        language: track.language,
      );
      _cache[track.url] = doc;
      return doc;
    } finally {
      if (ownsClient) c.close();
    }
  }

  static void evict(String url) => _cache.remove(url);

  static void clear() => _cache.clear();
}

class SubtitleLoadException implements Exception {
  SubtitleLoadException(this.message);
  final String message;
  @override
  String toString() => message;
}

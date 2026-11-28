// ══════════════════════════════════════════════════════════════════════════════
// OXYY ENGINE · Motor de extracción multi-proveedor
// ══════════════════════════════════════════════════════════════════════════════
//
// Arquitectura en tres capas:
//
//   StreamProvider  → conoce UN catálogo (búsqueda + página de episodio).
//   HostResolver    → conoce UN tipo de host (HLS, DASH, MP4, HTML con JS).
//   ProviderRegistry→ ejecuta todos los proveedores EN PARALELO, aísla errores
//                     y agrega las variantes en un `ProviderBatch`.
//
// El motor no depende de la UI ni de `BuildContext`. Todo el trabajo de red se
// hace con `package:http` y cabeceras de navegador real (UA, Accept-Language,
// Referer), que es lo que necesitan los CDNs para no devolver 403.

import 'dart:async';
import 'dart:convert';

import 'package:html/dom.dart' as dom;
import 'package:html/parser.dart' as html_parser;
import 'package:http/http.dart' as http;

import 'hls.dart';
import 'js_unpacker.dart';
import 'models.dart';

// ─────────────────────────────────────────────────────────────────────────────
// HTTP
// ─────────────────────────────────────────────────────────────────────────────

const kBrowserUserAgent =
    'Mozilla/5.0 (Linux; Android 14; Pixel 8) AppleWebKit/537.36 '
    '(KHTML, like Gecko) Chrome/126.0.0.0 Mobile Safari/537.36';

class EngineResponse {
  const EngineResponse({
    required this.statusCode,
    required this.body,
    required this.finalUrl,
    required this.headers,
  });

  final int statusCode;
  final String body;
  final Uri finalUrl;
  final Map<String, String> headers;

  bool get ok => statusCode >= 200 && statusCode < 300;
}

class EngineHttpException implements Exception {
  EngineHttpException(this.message, {this.statusCode});
  final String message;
  final int? statusCode;
  @override
  String toString() => message;
}

class EngineHttp {
  EngineHttp({http.Client? client}) : _client = client ?? http.Client();

  final http.Client _client;

  static const _defaultTimeout = Duration(seconds: 18);

  Map<String, String> headers({
    String? referer,
    String? origin,
    Map<String, String>? extra,
  }) =>
      {
        'User-Agent': kBrowserUserAgent,
        'Accept':
            'text/html,application/xhtml+xml,application/xml;q=0.9,image/avif,image/webp,*/*;q=0.8',
        'Accept-Language': 'es-ES,es;q=0.9,en;q=0.8,ja;q=0.7',
        if (referer != null) 'Referer': referer,
        if (origin != null) 'Origin': origin,
        ...?extra,
      };

  Future<EngineResponse> get(
    Uri url, {
    String? referer,
    String? origin,
    Map<String, String>? extraHeaders,
    Duration timeout = _defaultTimeout,
    int retries = 2,
  }) async {
    Object? lastError;
    for (var attempt = 0; attempt <= retries; attempt++) {
      try {
        final request = http.Request('GET', url)
          ..followRedirects = true
          ..headers.addAll(
            headers(referer: referer, origin: origin, extra: extraHeaders),
          );
        final streamed = await _client.send(request).timeout(timeout);
        final bytes = await streamed.stream.toBytes();
        final body = utf8.decode(bytes, allowMalformed: true);
        final response = EngineResponse(
          statusCode: streamed.statusCode,
          body: body,
          finalUrl: streamed.request?.url ?? url,
          headers: streamed.headers,
        );
        if (response.statusCode >= 500 && attempt < retries) {
          lastError = EngineHttpException(
            'HTTP ${response.statusCode}',
            statusCode: response.statusCode,
          );
          await Future<void>.delayed(Duration(milliseconds: 250 * (attempt + 1)));
          continue;
        }
        if (!response.ok) {
          throw EngineHttpException(
            'HTTP ${response.statusCode} en ${url.host}',
            statusCode: response.statusCode,
          );
        }
        return response;
      } catch (e) {
        lastError = e;
        if (e is EngineHttpException && e.statusCode != null && e.statusCode! < 500) {
          rethrow;
        }
        if (attempt == retries) break;
        await Future<void>.delayed(Duration(milliseconds: 250 * (attempt + 1)));
      }
    }
    throw lastError is EngineHttpException
        ? lastError
        : EngineHttpException('Fallo de red en ${url.host}: $lastError');
  }

  Future<EngineResponse> getWithHeaders(
    Uri url,
    Map<String, String> requestHeaders, {
    Duration timeout = _defaultTimeout,
  }) async {
    final request = http.Request('GET', url)
      ..followRedirects = true
      ..headers.addAll(requestHeaders);
    final streamed = await _client.send(request).timeout(timeout);
    final bytes = await streamed.stream.toBytes();
    return EngineResponse(
      statusCode: streamed.statusCode,
      body: utf8.decode(bytes, allowMalformed: true),
      finalUrl: streamed.request?.url ?? url,
      headers: streamed.headers,
    );
  }

  void close() => _client.close();
}

// ─────────────────────────────────────────────────────────────────────────────
// Resolvers de hosts
// ─────────────────────────────────────────────────────────────────────────────

/// Flujo resuelto por un [HostResolver] antes de convertirse en [StreamVariant].
class ResolvedStream {
  const ResolvedStream({
    required this.url,
    required this.protocol,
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
    this.container,
    this.duration,
    this.isLive = false,
  });

  final String url;
  final StreamProtocol protocol;
  final String qualityLabel;
  final int? width;
  final int? height;
  final int? bandwidth;
  final String? codecs;
  final AudioLanguage audio;
  final String? audioTrackName;
  final String? audioUrl;
  final String? masterUrl;
  final List<SubtitleTrack> subtitles;
  final Map<String, String> headers;
  final String? container;
  final Duration? duration;
  final bool isLive;
}

class ResolveContext {
  ResolveContext({
    required this.http,
    this.referer,
    this.audio = AudioLanguage.unknown,
    this.depth = 2,
    this.headers = const {},
  });

  final EngineHttp http;
  final String? referer;
  final AudioLanguage audio;
  final int depth;
  final Map<String, String> headers;

  ResolveContext child({String? referer, int? depth, AudioLanguage? audio}) =>
      ResolveContext(
        http: http,
        referer: referer ?? this.referer,
        audio: audio ?? this.audio,
        depth: depth ?? this.depth - 1,
        headers: headers,
      );
}

abstract class HostResolver {
  String get id;

  /// Menor = se prueba antes.
  int get priority;

  bool canHandle(Uri uri);

  Future<List<ResolvedStream>> resolve(Uri uri, ResolveContext ctx);
}

/// Hosts que sirven el archivo directamente (`.mp4`, `.m3u8`, `.mpd`).
class DirectMediaResolver implements HostResolver {
  @override
  String get id => 'direct';

  @override
  int get priority => 0;

  @override
  bool canHandle(Uri uri) {
    final p = uri.path.toLowerCase();
    return p.endsWith('.m3u8') ||
        p.endsWith('.mp4') ||
        p.endsWith('.mpd') ||
        p.endsWith('.m4v') ||
        p.endsWith('.webm');
  }

  @override
  Future<List<ResolvedStream>> resolve(Uri uri, ResolveContext ctx) async {
    final protocol = StreamProtocol.fromUrl(uri.toString());
    if (protocol == StreamProtocol.hls) {
      return HlsResolver().resolve(uri, ctx);
    }
    if (protocol == StreamProtocol.dash) {
      return DashResolver().resolve(uri, ctx);
    }
    return [
      ResolvedStream(
        url: uri.toString(),
        protocol: protocol == StreamProtocol.unknown
            ? StreamProtocol.mp4
            : protocol,
        qualityLabel: _qualityFromPath(uri.path),
        audio: ctx.audio,
        headers: {
          if (ctx.referer != null) 'Referer': ctx.referer!,
          ...ctx.headers,
        },
        container: protocol.extension,
      ),
    ];
  }

  static String _qualityFromPath(String path) {
    final m = RegExp(r'(\d{3,4})p').firstMatch(path.toLowerCase());
    if (m != null) return '${m.group(1)}p';
    return 'Auto';
  }
}

/// HLS: expande el master en una variante por calidad, con su pista de audio y
/// sus subtítulos asociados.
class HlsResolver implements HostResolver {
  @override
  String get id => 'hls';

  @override
  int get priority => 1;

  @override
  bool canHandle(Uri uri) => uri.path.toLowerCase().endsWith('.m3u8');

  @override
  Future<List<ResolvedStream>> resolve(Uri uri, ResolveContext ctx) async {
    final response = await ctx.http.get(
      uri,
      referer: ctx.referer,
      extraHeaders: ctx.headers,
    );
    final playlist = HlsParser.parse(response.body, response.finalUrl);
    final headers = {
      if (ctx.referer != null) 'Referer': ctx.referer!,
      ...ctx.headers,
    };

    switch (playlist) {
      case HlsMaster(:final master):
        return _expandMaster(master, headers, ctx);
      case HlsMedia(:final media):
        return [
          ResolvedStream(
            url: media.uri.toString(),
            protocol: StreamProtocol.hls,
            qualityLabel: 'Auto',
            audio: ctx.audio,
            headers: headers,
            container: media.segmentExtension,
            duration: media.totalDuration,
            isLive: media.isLive,
          ),
        ];
    }
  }

  List<ResolvedStream> _expandMaster(
    HlsMasterPlaylist master,
    Map<String, String> headers,
    ResolveContext ctx,
  ) {
    final out = <ResolvedStream>[];
    final variants = [...master.variants]
      ..sort((a, b) => b.bandwidth.compareTo(a.bandwidth));

    for (final variant in variants.take(16)) {
      final audios = master.audioFor(variant);
      final subs = master.subtitlesFor(variant);
      final subtitleTracks = subs
          .map(
            (r) => SubtitleTrack(
              id: '${r.groupId}-${r.language ?? r.name}',
              label: r.name,
              language: r.language ?? 'und',
              url: r.uri!.toString(),
              format: 'vtt',
              isDefault: r.isDefault,
              isForced: r.isForced,
              headers: headers,
            ),
          )
          .toList();

      final defaultAudio = audios.isEmpty
          ? null
          : audios.firstWhere((a) => a.isDefault, orElse: () => audios.first);

      final audioLanguage = defaultAudio == null
          ? ctx.audio
          : (defaultAudio.language != null
              ? AudioLanguage.fromCode(defaultAudio.language!)
              : AudioLanguage.fromText(defaultAudio.name));

      out.add(
        ResolvedStream(
          url: variant.uri.toString(),
          protocol: StreamProtocol.hls,
          qualityLabel: variant.qualityLabel,
          width: variant.width,
          height: variant.height,
          bandwidth: variant.bandwidth,
          codecs: variant.codecs,
          audio: audioLanguage,
          audioTrackName: defaultAudio?.name,
          audioUrl: defaultAudio?.uri?.toString(),
          masterUrl: master.uri.toString(),
          subtitles: subtitleTracks,
          headers: headers,
          container: 'ts',
        ),
      );

      // Si el master expone varias pistas de audio, cada una es una variante
      // seleccionable del mismo vídeo (el reproductor las trata como "audio").
      for (final audio in audios) {
        if (identical(audio, defaultAudio)) continue;
        out.add(
          ResolvedStream(
            url: variant.uri.toString(),
            protocol: StreamProtocol.hls,
            qualityLabel: variant.qualityLabel,
            width: variant.width,
            height: variant.height,
            bandwidth: variant.bandwidth,
            codecs: variant.codecs,
            audio: audio.language != null
                ? AudioLanguage.fromCode(audio.language!)
                : AudioLanguage.fromText(audio.name),
            audioTrackName: audio.name,
            audioUrl: audio.uri?.toString(),
            masterUrl: master.uri.toString(),
            subtitles: subtitleTracks,
            headers: headers,
            container: 'ts',
          ),
        );
      }
    }
    return out;
  }
}

/// DASH: lee `Representation` del MPD para etiquetar calidades. La reproducción
/// se delega al manifiesto (ExoPlayer negocia la representación).
class DashResolver implements HostResolver {
  @override
  String get id => 'dash';

  @override
  int get priority => 2;

  @override
  bool canHandle(Uri uri) => uri.path.toLowerCase().endsWith('.mpd');

  static final RegExp _representation = RegExp(
    r'<Representation\b([^>]*)>',
    caseSensitive: false,
  );

  static final RegExp _attr = RegExp(r'''([\w:-]+)\s*=\s*"([^"]*)"''');

  @override
  Future<List<ResolvedStream>> resolve(Uri uri, ResolveContext ctx) async {
    final response = await ctx.http.get(
      uri,
      referer: ctx.referer,
      extraHeaders: ctx.headers,
    );
    final headers = {
      if (ctx.referer != null) 'Referer': ctx.referer!,
      ...ctx.headers,
    };
    final out = <ResolvedStream>[];
    for (final m in _representation.allMatches(response.body)) {
      final attrs = <String, String>{};
      for (final a in _attr.allMatches(m.group(1)!)) {
        attrs[a.group(1)!.toLowerCase()] = a.group(2)!;
      }
      final height = int.tryParse(attrs['height'] ?? '');
      final bandwidth = int.tryParse(attrs['bandwidth'] ?? '');
      out.add(
        ResolvedStream(
          url: uri.toString(),
          protocol: StreamProtocol.dash,
          qualityLabel: height != null ? '${height}p' : 'Auto',
          width: int.tryParse(attrs['width'] ?? ''),
          height: height,
          bandwidth: bandwidth,
          codecs: attrs['codecs'],
          audio: ctx.audio,
          headers: headers,
          container: 'mpd',
        ),
      );
    }
    if (out.isEmpty) {
      out.add(
        ResolvedStream(
          url: uri.toString(),
          protocol: StreamProtocol.dash,
          qualityLabel: 'Auto',
          audio: ctx.audio,
          headers: headers,
          container: 'mpd',
        ),
      );
    }
    return out;
  }
}

/// HTML genérico: descarga la página, desempaqueta el JS, recoge `<video>`,
/// `<source>`, `<track>`, `og:video`, JSON-LD y URLs embebidas; y resuelve los
/// iframes encontrados (hasta [ResolveContext.depth] niveles).
class Html5Resolver implements HostResolver {
  @override
  String get id => 'html5';

  @override
  int get priority => 10;

  @override
  bool canHandle(Uri uri) => true;

  static final RegExp _ogVideo = RegExp(
    r'''<meta[^>]+(?:property|name)=["'](?:og:video(?::url|:secure_url)?|twitter:player:stream)["'][^>]+content=["']([^"']+)["']''',
    caseSensitive: false,
  );

  static final RegExp _jsonContentUrl = RegExp(
    r'''"(?:contentUrl|embedUrl)"\s*:\s*"([^"]+)"''',
    caseSensitive: false,
  );

  @override
  Future<List<ResolvedStream>> resolve(Uri uri, ResolveContext ctx) async {
    final response = await ctx.http.get(
      uri,
      referer: ctx.referer,
      extraHeaders: ctx.headers,
    );
    final pageUrl = response.finalUrl;
    final doc = html_parser.parse(response.body);
    final referer = pageUrl.toString();

    final candidates = <String>{};
    final subtitles = <SubtitleTrack>[];

    void addCandidate(String? raw) {
      if (raw == null || raw.trim().isEmpty) return;
      var value = raw.trim();
      if (value.startsWith('//')) value = 'https:$value';
      final resolved = pageUrl.resolve(value);
      if (!resolved.scheme.startsWith('http')) return;
      candidates.add(resolved.toString());
    }

    for (final video in doc.querySelectorAll('video')) {
      addCandidate(video.attributes['src']);
      for (final source in video.querySelectorAll('source')) {
        addCandidate(source.attributes['src']);
      }
    }
    for (final track in doc.querySelectorAll('track[src]')) {
      final src = track.attributes['src'];
      if (src == null) continue;
      subtitles.add(
        SubtitleTrack(
          id: 'track-${subtitles.length}',
          label: track.attributes['label'] ??
              track.attributes['srclang'] ??
              'Subtítulos',
          language: track.attributes['srclang'] ?? 'und',
          url: pageUrl.resolve(src).toString(),
          format: (src.split('.').last).toLowerCase() == 'srt' ? 'srt' : 'vtt',
          isDefault: track.attributes.containsKey('default'),
          headers: {'Referer': referer},
        ),
      );
    }
    for (final e in doc.querySelectorAll(
      '[data-player],[data-url],[data-src],[data-video],[data-file]',
    )) {
      addCandidate(
        e.attributes['data-player'] ??
            e.attributes['data-url'] ??
            e.attributes['data-video'] ??
            e.attributes['data-file'],
      );
    }
    for (final m in _ogVideo.allMatches(response.body)) {
      addCandidate(m.group(1));
    }
    for (final m in _jsonContentUrl.allMatches(response.body)) {
      addCandidate(m.group(1));
    }

    // JS ofuscado / empaquetado.
    final js = JsObfuscation.processHtml(response.body);
    for (final url in js.urls) {
      addCandidate(url);
    }

    // iframes: se resuelven recursivamente.
    final iframes = <Uri>[];
    for (final frame in doc.querySelectorAll('iframe[src], iframe[data-src]')) {
      final src = frame.attributes['src'] ?? frame.attributes['data-src'];
      if (src == null) continue;
      var value = src.trim();
      if (value.startsWith('//')) value = 'https:$value';
      final resolved = pageUrl.resolve(value);
      if (resolved.scheme.startsWith('http')) iframes.add(resolved);
    }

    final out = <ResolvedStream>[];
    final seen = <String>{};

    for (final candidate in candidates) {
      if (!seen.add(candidate)) continue;
      final parsed = Uri.parse(candidate);
      if (parsed.path.toLowerCase().endsWith('.m3u8')) {
        out.addAll(await HlsResolver().resolve(parsed, ctx.child(referer: referer)));
      } else if (parsed.path.toLowerCase().endsWith('.mpd')) {
        out.addAll(await DashResolver().resolve(parsed, ctx.child(referer: referer)));
      } else if (StreamProtocol.fromUrl(candidate) == StreamProtocol.mp4 ||
          parsed.path.toLowerCase().contains('get_video')) {
        out.add(
          ResolvedStream(
            url: candidate,
            protocol: StreamProtocol.mp4,
            qualityLabel: DirectMediaResolver._qualityFromPath(parsed.path),
            audio: ctx.audio,
            headers: {'Referer': referer, ...ctx.headers},
            container: 'mp4',
          ),
        );
      }
    }

    if (ctx.depth > 0) {
      for (final frame in iframes.take(4)) {
        try {
          out.addAll(
            await Html5Resolver().resolve(
              frame,
              ctx.child(referer: referer, depth: ctx.depth - 1),
            ),
          );
        } catch (_) {
          // Un iframe caído no invalida el resto.
        }
      }
    }

    // Adjuntamos los subtítulos encontrados a cada variante.
    if (subtitles.isNotEmpty) {
      return [
        for (final s in out)
          ResolvedStream(
            url: s.url,
            protocol: s.protocol,
            qualityLabel: s.qualityLabel,
            width: s.width,
            height: s.height,
            bandwidth: s.bandwidth,
            codecs: s.codecs,
            audio: s.audio,
            audioTrackName: s.audioTrackName,
            audioUrl: s.audioUrl,
            masterUrl: s.masterUrl,
            subtitles: [...s.subtitles, ...subtitles],
            headers: s.headers,
            container: s.container,
            duration: s.duration,
            isLive: s.isLive,
          ),
      ];
    }
    return out;
  }
}

class HostResolverRegistry {
  HostResolverRegistry({List<HostResolver>? resolvers})
      : _resolvers = (resolvers ??
            [
              DirectMediaResolver(),
              HlsResolver(),
              DashResolver(),
              Html5Resolver(),
            ])
          ..sort((a, b) => a.priority.compareTo(b.priority));

  final List<HostResolver> _resolvers;

  List<HostResolver> get resolvers => List.unmodifiable(_resolvers);

  /// Resuelve una URL probando los resolvers en orden de prioridad. Devuelve el
  /// primer resultado no vacío; si ninguno acierta, lanza.
  Future<List<ResolvedStream>> resolve(Uri uri, ResolveContext ctx) async {
    final errors = <String>[];
    for (final resolver in _resolvers) {
      if (!resolver.canHandle(uri)) continue;
      try {
        final streams = await resolver.resolve(uri, ctx);
        if (streams.isNotEmpty) return streams;
      } catch (e) {
        errors.add('${resolver.id}: $e');
      }
    }
    throw EngineHttpException(
      'No se pudo resolver ${uri.host}${errors.isEmpty ? '' : ' (${errors.join(' · ')})'}',
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// Proveedores
// ─────────────────────────────────────────────────────────────────────────────

abstract class StreamProvider {
  String get id;
  String get name;
  String get description;

  /// `false` cuando falta configuración (p. ej. URL base por dart-define).
  bool get isConfigured => true;

  bool canHandle(Uri uri);

  Future<List<SearchHit>> search(String query);

  Future<EpisodeStreams> extract(SearchHit hit);
}

/// Proveedor de enlace directo: el usuario pega una URL `.m3u8/.mp4/.mpd` (o la
/// página de un reproductor) y el motor la resuelve.
class DirectLinkProvider extends StreamProvider {
  DirectLinkProvider({HostResolverRegistry? resolvers, EngineHttp? http})
      : _resolvers = resolvers ?? HostResolverRegistry(),
        _http = http ?? EngineHttp();

  final HostResolverRegistry _resolvers;
  final EngineHttp _http;

  @override
  String get id => 'direct';

  @override
  String get name => 'Enlace directo';

  @override
  String get description => 'Resuelve una URL de vídeo o de reproductor.';

  @override
  bool canHandle(Uri uri) => uri.scheme.startsWith('http');

  @override
  Future<List<SearchHit>> search(String query) async {
    final trimmed = query.trim();
    if (!trimmed.startsWith('http')) return const [];
    return [
      SearchHit(
        id: trimmed,
        title: trimmed,
        url: trimmed,
        providerId: id,
        subtitle: 'Enlace manual',
      ),
    ];
  }

  @override
  Future<EpisodeStreams> extract(SearchHit hit) async {
    final uri = Uri.parse(hit.url);
    final streams = await _resolvers.resolve(
      uri,
      ResolveContext(http: _http, referer: hit.url),
    );
    return EpisodeStreams(
      title: hit.title,
      providerId: id,
      providerName: name,
      pageUrl: hit.url,
      variants: [
        for (var i = 0; i < streams.length; i++)
          _toVariant(streams[i], i, hit.url),
      ],
      subtitles: [
        for (final s in streams) ...s.subtitles,
      ],
    );
  }

  StreamVariant _toVariant(ResolvedStream s, int index, String pageUrl) =>
      StreamVariant(
        id: '$id-$index',
        url: s.url,
        protocol: s.protocol,
        providerId: id,
        providerName: name,
        qualityLabel: s.qualityLabel,
        width: s.width,
        height: s.height,
        bandwidth: s.bandwidth,
        codecs: s.codecs,
        audio: s.audio,
        audioTrackName: s.audioTrackName,
        audioUrl: s.audioUrl,
        masterUrl: s.masterUrl,
        subtitles: s.subtitles,
        headers: s.headers,
        pageUrl: pageUrl,
        isLive: s.isLive,
        duration: s.duration,
        container: s.container,
      );
}

/// Catálogo de demostración con flujos públicos (Apple BipBop, Mux, Bitmovin,
/// Big Buck Bunny). Sirve para probar el reproductor, el cambio de calidad, el
/// cambio de audio y las descargas sin depender de ningún catálogo externo.
class PublicShowcaseProvider extends StreamProvider {
  PublicShowcaseProvider({HostResolverRegistry? resolvers, EngineHttp? http})
      : _resolvers = resolvers ?? HostResolverRegistry(),
        _http = http ?? EngineHttp();

  final HostResolverRegistry _resolvers;
  final EngineHttp _http;

  @override
  String get id => 'showcase';

  @override
  String get name => 'Streams públicos';

  @override
  String get description =>
      'Flujos HLS/MP4 abiertos para probar el motor y el reproductor.';

  static const _catalog = <({String id, String title, String subtitle, String url})>[
    (
      id: 'bipbop',
      title: 'BipBop (Apple)',
      subtitle: 'HLS · multi-audio · subtítulos',
      url:
          'https://devstreaming-cdn.apple.com/videos/streaming/examples/bipbop_16x9/bipbop_16x9_variant.m3u8',
    ),
    (
      id: 'mux',
      title: 'Mux Test Stream',
      subtitle: 'HLS · multi-calidad',
      url: 'https://test-streams.mux.dev/x36xhzz/x36xhzz.m3u8',
    ),
    (
      id: 'sintel',
      title: 'Sintel (Blender)',
      subtitle: 'HLS · Creative Commons',
      url: 'https://bitdash-a.akamaihd.net/content/sintel/hls/playlist.m3u8',
    ),
    (
      id: 'bbb-720',
      title: 'Big Buck Bunny 720p',
      subtitle: 'MP4 · Creative Commons',
      url:
          'https://test-videos.co.uk/vids/bigbuckbunny/mp4/h264/720/Big_Buck_Bunny_720_10s_1MB.mp4',
    ),
    (
      id: 'bbb-360',
      title: 'Big Buck Bunny 360p',
      subtitle: 'MP4 · Creative Commons',
      url:
          'https://test-videos.co.uk/vids/bigbuckbunny/mp4/h264/360/Big_Buck_Bunny_360_10s_1MB.mp4',
    ),
  ];

  @override
  bool canHandle(Uri uri) => _catalog.any((e) => e.url == uri.toString());

  @override
  Future<List<SearchHit>> search(String query) async {
    final q = query.toLowerCase();
    return [
      for (final e in _catalog)
        if (q.isEmpty ||
            e.title.toLowerCase().contains(q) ||
            e.subtitle.toLowerCase().contains(q))
          SearchHit(
            id: e.id,
            title: e.title,
            url: e.url,
            providerId: id,
            subtitle: e.subtitle,
          ),
    ];
  }

  @override
  Future<EpisodeStreams> extract(SearchHit hit) async {
    final entry = _catalog.firstWhere(
      (e) => e.id == hit.id,
      orElse: () => _catalog.first,
    );
    final streams = await _resolvers.resolve(
      Uri.parse(entry.url),
      ResolveContext(http: _http, referer: entry.url),
    );
    return EpisodeStreams(
      title: entry.title,
      providerId: id,
      providerName: name,
      pageUrl: entry.url,
      variants: [
        for (var i = 0; i < streams.length; i++)
          StreamVariant(
            id: '$id-${entry.id}-$i',
            url: streams[i].url,
            protocol: streams[i].protocol,
            providerId: id,
            providerName: name,
            qualityLabel: streams[i].qualityLabel,
            width: streams[i].width,
            height: streams[i].height,
            bandwidth: streams[i].bandwidth,
            codecs: streams[i].codecs,
            audio: streams[i].audio,
            audioTrackName: streams[i].audioTrackName,
            audioUrl: streams[i].audioUrl,
            masterUrl: streams[i].masterUrl,
            subtitles: streams[i].subtitles,
            headers: streams[i].headers,
            pageUrl: entry.url,
            isLive: streams[i].isLive,
            duration: streams[i].duration,
            container: streams[i].container,
          ),
      ],
      subtitles: [for (final s in streams) ...s.subtitles],
    );
  }
}

/// Internet Archive: catálogo real, API pública y contenido de dominio público
/// o con licencias abiertas. Es el proveedor "de producción" del motor.
class InternetArchiveProvider extends StreamProvider {
  InternetArchiveProvider({EngineHttp? http}) : _http = http ?? EngineHttp();

  final EngineHttp _http;

  @override
  String get id => 'archive';

  @override
  String get name => 'Internet Archive';

  @override
  String get description => 'Dominio público y licencias abiertas (API oficial).';

  @override
  bool canHandle(Uri uri) => uri.host.contains('archive.org');

  @override
  Future<List<SearchHit>> search(String query) async {
    final uri = Uri.https('archive.org', '/advancedsearch.php', {
      'q': '$query AND mediatype:(movies)',
      'fl[]': ['identifier', 'title', 'year', 'description'],
      'rows': '20',
      'page': '1',
      'output': 'json',
    });
    final response = await _http.get(uri);
    final decoded = jsonDecode(response.body);
    final docs =
        (decoded['response']?['docs'] as List?)?.cast<Map<String, dynamic>>() ??
            const [];
    return [
      for (final d in docs)
        SearchHit(
          id: '${d['identifier']}',
          title: '${d['title'] ?? d['identifier']}',
          url: 'https://archive.org/details/${d['identifier']}',
          providerId: id,
          subtitle: '${d['year'] ?? ''}',
        ),
    ];
  }

  @override
  Future<EpisodeStreams> extract(SearchHit hit) async {
    final identifier = hit.id;
    final response = await _http.get(
      Uri.https('archive.org', '/metadata/$identifier'),
    );
    final decoded = jsonDecode(response.body) as Map<String, dynamic>;
    final files = (decoded['files'] as List?)?.cast<Map<String, dynamic>>() ??
        const [];

    final videos = files.where((f) {
      final name = '${f['name']}'.toLowerCase();
      final format = '${f['format']}'.toLowerCase();
      return name.endsWith('.mp4') ||
          name.endsWith('.m4v') ||
          format.contains('mpeg4') ||
          format.contains('h.264');
    }).toList()
      ..sort((a, b) {
        final sa = int.tryParse('${a['size']}') ?? 0;
        final sb = int.tryParse('${b['size']}') ?? 0;
        return sb.compareTo(sa);
      });

    final subtitles = <SubtitleTrack>[];
    for (final f in files) {
      final name = '${f['name']}';
      final lower = name.toLowerCase();
      if (lower.endsWith('.vtt') || lower.endsWith('.srt')) {
        subtitles.add(
          SubtitleTrack(
            id: 'ia-sub-$name',
            label: name,
            language: 'und',
            url:
                'https://archive.org/download/$identifier/${Uri.encodeComponent(name)}',
            format: lower.endsWith('.srt') ? 'srt' : 'vtt',
          ),
        );
      }
    }

    final variants = <StreamVariant>[];
    for (var i = 0; i < videos.length && i < 6; i++) {
      final f = videos[i];
      final name = '${f['name']}';
      final url =
          'https://archive.org/download/$identifier/${Uri.encodeComponent(name)}';
      final height = _heightFromName(name);
      variants.add(
        StreamVariant(
          id: '$id-$identifier-$i',
          url: url,
          protocol: StreamProtocol.mp4,
          providerId: id,
          providerName: name,
          qualityLabel: height != null ? '${height}p' : 'Auto',
          height: height,
          audio: AudioLanguage.original,
          subtitles: subtitles,
          headers: const {},
          pageUrl: hit.url,
          container: 'mp4',
        ),
      );
    }

    if (variants.isEmpty) {
      throw EngineHttpException('El ítem no contiene pistas de vídeo MP4');
    }

    return EpisodeStreams(
      title: hit.title,
      providerId: id,
      providerName: name,
      pageUrl: hit.url,
      variants: variants,
      subtitles: subtitles,
    );
  }

  int? _heightFromName(String name) {
    final m = RegExp(r'(\d{3,4})p').firstMatch(name.toLowerCase());
    if (m != null) return int.tryParse(m.group(1)!);
    if (name.toLowerCase().contains('512kb')) return 360;
    if (name.toLowerCase().contains('1mb')) return 720;
    return null;
  }
}

/// Proveedor HTML configurable. No trae selectores de ningún sitio concreto:
/// se configura en compilación con `--dart-define=OXY_SOURCE_BASE=…` y los
/// selectores `OXY_SOURCE_SEARCH` / `OXY_SOURCE_RESULT_SELECTOR`. Úsalo únicamente
/// con fuentes sobre las que tengas derechos de acceso.
class ConfigurableHtmlProvider extends StreamProvider {
  ConfigurableHtmlProvider({HostResolverRegistry? resolvers, EngineHttp? http})
      : _resolvers = resolvers ?? HostResolverRegistry(),
        _http = http ?? EngineHttp();

  final HostResolverRegistry _resolvers;
  final EngineHttp _http;

  static const baseUrl = String.fromEnvironment(
    'OXY_SOURCE_BASE',
    defaultValue: String.fromEnvironment('CATALOG_BASE', defaultValue: ''),
  );
  static const searchPath = String.fromEnvironment(
    'OXY_SOURCE_SEARCH',
    defaultValue: String.fromEnvironment('CATALOG_SEARCH', defaultValue: '/?s='),
  );
  static const resultSelector = String.fromEnvironment(
    'OXY_SOURCE_RESULT_SELECTOR',
    defaultValue: String.fromEnvironment('CATALOG_RESULT_SELECTOR',
      defaultValue: 'article a[href], .anime-card a[href], .item a[href]',
    ),
  );

  @override
  String get id => 'web';

  @override
  String get name => 'Fuente HTML configurada';

  @override
  String get description => baseUrl.isEmpty
      ? 'Sin configurar (usa --dart-define=OXY_SOURCE_BASE=…)'
      : baseUrl;

  @override
  bool get isConfigured => baseUrl.isNotEmpty;

  @override
  bool canHandle(Uri uri) {
    if (baseUrl.isEmpty) return false;
    final base = Uri.tryParse(baseUrl);
    return base != null && uri.host == base.host;
  }

  @override
  Future<List<SearchHit>> search(String query) async {
    if (!isConfigured) return const [];
    final response = await _http.get(
      Uri.parse('$baseUrl$searchPath${Uri.encodeQueryComponent(query)}'),
    );
    final doc = html_parser.parse(response.body);
    final base = Uri.parse(baseUrl);
    final seen = <String>{};
    final out = <SearchHit>[];
    for (final a in doc.querySelectorAll(resultSelector)) {
      final href = a.attributes['href'];
      if (href == null) continue;
      final url = base.resolve(href).toString();
      if (!seen.add(url)) continue;
      final img = a.querySelector('img');
      final title =
          (a.attributes['title'] ?? img?.attributes['alt'] ?? a.text).trim();
      if (title.isEmpty) continue;
      final cover = img?.attributes['data-src'] ?? img?.attributes['src'];
      out.add(
        SearchHit(
          id: url,
          title: title,
          url: url,
          providerId: id,
          cover: cover == null ? null : base.resolve(cover).toString(),
        ),
      );
    }
    return out;
  }

  @override
  Future<EpisodeStreams> extract(SearchHit hit) async {
    final pageUri = Uri.parse(hit.url);
    final response = await _http.get(pageUri);
    final doc = html_parser.parse(response.body);

    final candidates = <_Candidate>[];
    final seen = <String>{};

    void add(String? src, dom.Element ctx) {
      if (src == null || src.trim().isEmpty) return;
      var value = src.trim();
      if (value.startsWith('//')) value = 'https:$value';
      final uri = pageUri.resolve(value);
      if (!uri.scheme.startsWith('http')) return;
      if (seen.add(uri.toString())) {
        candidates.add(_Candidate(uri, _detectLanguage(ctx)));
      }
    }

    for (final frame in doc.querySelectorAll('iframe[src], iframe[data-src]')) {
      add(frame.attributes['src'] ?? frame.attributes['data-src'], frame);
    }
    for (final e in doc.querySelectorAll(
      '[data-player],[data-url],[data-src][data-lang]',
    )) {
      add(
        e.attributes['data-player'] ??
            e.attributes['data-url'] ??
            e.attributes['data-src'],
        e,
      );
    }

    final variants = <StreamVariant>[];
    final subtitles = <SubtitleTrack>[];
    final warnings = <String>[];

    for (var i = 0; i < candidates.length; i++) {
      final candidate = candidates[i];
      try {
        final streams = await _resolvers.resolve(
          candidate.url,
          ResolveContext(
            http: _http,
            referer: hit.url,
            audio: candidate.audio,
          ),
        );
        for (final s in streams) {
          variants.add(
            StreamVariant(
              id: '$id-${hit.id}-${variants.length}',
              url: s.url,
              protocol: s.protocol,
              providerId: id,
              providerName: name,
              qualityLabel: s.qualityLabel,
              width: s.width,
              height: s.height,
              bandwidth: s.bandwidth,
              codecs: s.codecs,
              audio: s.audio == AudioLanguage.unknown ? candidate.audio : s.audio,
              audioTrackName: s.audioTrackName,
              audioUrl: s.audioUrl,
              masterUrl: s.masterUrl,
              subtitles: s.subtitles,
              headers: s.headers,
              pageUrl: hit.url,
              isLive: s.isLive,
              duration: s.duration,
              container: s.container,
            ),
          );
          subtitles.addAll(s.subtitles);
        }
      } catch (e) {
        warnings.add('${candidate.url.host}: $e');
      }
    }

    if (variants.isEmpty) {
      throw EngineHttpException(
        warnings.isEmpty
            ? 'La página no expone ningún flujo reproducible'
            : warnings.join(' · '),
      );
    }

    return EpisodeStreams(
      title: hit.title,
      providerId: id,
      providerName: name,
      pageUrl: hit.url,
      variants: variants,
      subtitles: subtitles,
      warnings: warnings,
    );
  }

  String _detectLanguage(dom.Element el) {
    final buf = StringBuffer();
    dom.Element? cur = el;
    for (var i = 0; i < 5 && cur != null; i++) {
      buf
        ..write(' ${cur.className} ${cur.id} ${cur.attributes['data-lang'] ?? ''} ')
        ..write(cur.text.length > 80 ? cur.text.substring(0, 80) : cur.text);
      cur = cur.parent;
    }
    return AudioLanguage.fromText(buf.toString()).label;
  }
}

class _Candidate {
  _Candidate(this.url, this.language);
  final Uri url;
  final String language;

  AudioLanguage get audio => AudioLanguage.fromText(language);
}

// ─────────────────────────────────────────────────────────────────────────────
// Registro y ejecución en paralelo
// ─────────────────────────────────────────────────────────────────────────────

enum ProviderPhase { searching, extracting, done, error }

class ProviderEvent {
  const ProviderEvent({
    required this.providerId,
    required this.providerName,
    required this.phase,
    required this.message,
  });

  final String providerId;
  final String providerName;
  final ProviderPhase phase;
  final String message;
}

class ProviderRegistry {
  ProviderRegistry._();

  static final ProviderRegistry instance = ProviderRegistry._();

  final EngineHttp http = EngineHttp();
  late final HostResolverRegistry resolvers = HostResolverRegistry();

  // Los streams públicos de prueba son opt-in y nunca aparecen como fuentes
  // normales de anime. Se habilitan solo en builds de desarrollo explícitos.
  static const bool enableShowcase =
      bool.fromEnvironment('OXY_ENABLE_SHOWCASE', defaultValue: false);

  final List<StreamProvider> providers = [
    if (enableShowcase) PublicShowcaseProvider(),
    ConfigurableHtmlProvider(),
    DirectLinkProvider(),
  ];

  StreamProvider? byId(String id) {
    for (final p in providers) {
      if (p.id == id) return p;
    }
    return null;
  }

  List<StreamProvider> get configured =>
      providers.where((p) => p.isConfigured).toList();

  /// Extrae un episodio de todos los proveedores aplicables EN PARALELO.
  ///
  /// Cada proveedor corre con su propio timeout y sus errores se aíslan: si uno
  /// falla, los demás siguen. El resultado llega agregado en [ProviderBatch].
  Future<ProviderBatch> extractAll(
    SearchHit hit, {
    Duration timeout = const Duration(seconds: 40),
    void Function(ProviderEvent event)? onEvent,
    List<String>? onlyProviderIds,
  }) async {
    final stopwatch = Stopwatch()..start();
    final targets = providers.where((p) {
      if (!p.isConfigured) return false;
      if (onlyProviderIds != null && !onlyProviderIds.contains(p.id)) {
        return false;
      }
      return p.id == hit.providerId || p.canHandle(Uri.parse(hit.url));
    }).toList();

    if (targets.isEmpty) {
      return ProviderBatch(
        results: const [],
        errors: const [
          ProviderError(
            providerId: 'engine',
            providerName: 'Motor',
            message: 'Ningún proveedor puede manejar esta URL',
          ),
        ],
        elapsed: stopwatch.elapsed,
      );
    }

    final results = <EpisodeStreams>[];
    final errors = <ProviderError>[];

    await Future.wait(
      targets.map((provider) async {
        onEvent?.call(
          ProviderEvent(
            providerId: provider.id,
            providerName: provider.name,
            phase: ProviderPhase.extracting,
            message: 'Extrayendo…',
          ),
        );
        try {
          final streams = await provider.extract(hit).timeout(timeout);
          if (streams.isEmpty) {
            throw EngineHttpException('Sin variantes reproducibles');
          }
          results.add(streams);
          onEvent?.call(
            ProviderEvent(
              providerId: provider.id,
              providerName: provider.name,
              phase: ProviderPhase.done,
              message: '${streams.variants.length} variantes',
            ),
          );
        } catch (e) {
          errors.add(
            ProviderError(
              providerId: provider.id,
              providerName: provider.name,
              message: e is TimeoutException ? 'Tiempo de espera agotado' : '$e',
            ),
          );
          onEvent?.call(
            ProviderEvent(
              providerId: provider.id,
              providerName: provider.name,
              phase: ProviderPhase.error,
              message: '$e',
            ),
          );
        }
      }),
    );

    stopwatch.stop();
    return ProviderBatch(
      results: results,
      errors: errors,
      elapsed: stopwatch.elapsed,
    );
  }

  /// Dado un título (y opcionalmente una URL de episodio), busca en cada
  /// proveedor y extrae en paralelo el primer resultado de cada uno.
  Future<ProviderBatch> extractForTitle(
    String title, {
    String? pageUrl,
    Duration timeout = const Duration(seconds: 45),
    void Function(ProviderEvent event)? onEvent,
    List<String>? onlyProviderIds,
  }) async {
    final stopwatch = Stopwatch()..start();
    final candidates = <StreamProvider, SearchHit>{};

    if (pageUrl != null && pageUrl.startsWith('http')) {
      final uri = Uri.parse(pageUrl);
      for (final p in providers) {
        if (!p.isConfigured) continue;
        if (onlyProviderIds != null && !onlyProviderIds.contains(p.id)) continue;
        if (p.canHandle(uri) || p.id == 'direct') {
          candidates[p] = SearchHit(
            id: pageUrl,
            title: title,
            url: pageUrl,
            providerId: p.id,
          );
        }
      }
    }

    // Búsqueda paralela en los proveedores que no tengan candidato directo.
    final searchable = providers.where(
      (p) =>
          p.isConfigured &&
          !candidates.containsKey(p) &&
          (onlyProviderIds == null || onlyProviderIds.contains(p.id)) &&
          p.id != 'direct',
    );
    await Future.wait(
      searchable.map((provider) async {
        onEvent?.call(
          ProviderEvent(
            providerId: provider.id,
            providerName: provider.name,
            phase: ProviderPhase.searching,
            message: 'Buscando "$title"…',
          ),
        );
        try {
          final hits = await provider.search(title).timeout(
                const Duration(seconds: 20),
              );
          if (hits.isNotEmpty) candidates[provider] = hits.first;
        } catch (_) {
          // La búsqueda fallida no es fatal: el proveedor simplemente no aporta.
        }
      }),
    );

    if (candidates.isEmpty) {
      return ProviderBatch(
        results: const [],
        errors: const [
          ProviderError(
            providerId: 'engine',
            providerName: 'Motor',
            message: 'Ningún proveedor devolvió resultados para ese título',
          ),
        ],
        elapsed: stopwatch.elapsed,
      );
    }

    final results = <EpisodeStreams>[];
    final errors = <ProviderError>[];

    await Future.wait(
      candidates.entries.map((entry) async {
        final provider = entry.key;
        final hit = entry.value;
        onEvent?.call(
          ProviderEvent(
            providerId: provider.id,
            providerName: provider.name,
            phase: ProviderPhase.extracting,
            message: 'Resolviendo ${Uri.parse(hit.url).host}…',
          ),
        );
        try {
          final streams = await provider.extract(hit).timeout(timeout);
          if (streams.isEmpty) {
            throw EngineHttpException('Sin variantes reproducibles');
          }
          results.add(streams);
          onEvent?.call(
            ProviderEvent(
              providerId: provider.id,
              providerName: provider.name,
              phase: ProviderPhase.done,
              message: '${streams.variants.length} variantes',
            ),
          );
        } catch (e) {
          errors.add(
            ProviderError(
              providerId: provider.id,
              providerName: provider.name,
              message: e is TimeoutException ? 'Tiempo de espera agotado' : '$e',
            ),
          );
          onEvent?.call(
            ProviderEvent(
              providerId: provider.id,
              providerName: provider.name,
              phase: ProviderPhase.error,
              message: '$e',
            ),
          );
        }
      }),
    );

    stopwatch.stop();
    return ProviderBatch(
      results: results,
      errors: errors,
      elapsed: stopwatch.elapsed,
    );
  }

  /// Resuelve una URL suelta (para el botón "pegar enlace").
  Future<List<StreamVariant>> resolveUrl(String url) async {
    final provider = DirectLinkProvider(
      resolvers: resolvers,
      http: http,
    );
    final streams = await provider.extract(
      SearchHit(id: url, title: url, url: url, providerId: provider.id),
    );
    return streams.variants;
  }
}

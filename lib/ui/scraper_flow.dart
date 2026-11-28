// OXYY — Motor de scraping client-side + flujos de UI (servidores / menú).
import 'dart:async';
import 'dart:convert';

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart' show Colors;
import 'package:flutter/services.dart';
import 'package:html/dom.dart' as dom;
import 'package:html/parser.dart' as html_parser;
import 'package:http/http.dart' as http;

import '../data/catalog.dart';
import '../data/models.dart';
import '../state/app_state.dart';
import '../theme/oxyy_colors.dart';
import '../widgets/glass_sheet.dart';
import '../widgets/liquid_glass.dart';

// ════════════════════════════════════════════════════════════════════════════
// 5. SCRAPER CLIENT-SIDE
// ════════════════════════════════════════════════════════════════════════════

class ScraperConfig {
  /// URL base del catálogo. Se inyecta en compilación:
  /// flutter build apk --dart-define=CATALOG_BASE=https://tu-catalogo
  /// Vacío = modo demo (sin red).
  static const baseUrl = String.fromEnvironment('CATALOG_BASE', defaultValue: '');
  static const searchPath = String.fromEnvironment('CATALOG_SEARCH', defaultValue: '/?s=');
  static bool get isConfigured => baseUrl.isNotEmpty;

  /// Selectores CSS del listado de resultados (ajústalos al catálogo elegido).
  static const resultSelector = 'article a[href], .anime-card a[href], .item a[href]';

  /// Cabeceras de navegador móvil real para evitar bloqueos básicos por bot.
  static const userAgent =
      'Mozilla/5.0 (Linux; Android 14; Pixel 8) AppleWebKit/537.36 '
      '(KHTML, like Gecko) Chrome/126.0.0.0 Mobile Safari/537.36';
}

class ScraperException implements Exception {
  ScraperException(this.message);
  final String message;
  @override
  String toString() => message;
}

class VideoServer {
  const VideoServer({
    required this.name,
    required this.language,
    required this.rawUrl,
    required this.quality,
  });
  final String name;
  final String language;
  final String rawUrl;
  final String quality;
}

class _Candidate {
  _Candidate(this.url, this.language);
  final Uri url;
  final String language;
}

class _Stream {
  _Stream(this.url, this.quality);
  final String url;
  final String quality;
}

/// Pipeline del scraper:
///  1. GET de la ficha/episodio con User-Agent de navegador (+ Accept-Language, Referer).
///  2. Parseo del DOM con package:html y búsqueda de contenedores de player
///     (<iframe>, atributos data-player/data-url y URLs de hosts conocidos en scripts).
///  3. Detección del idioma subiendo por los ancestros del elemento
///     (clases, ids, data-lang y texto: "latino", "sub", "castellano"...).
///  4. Resolución de cada iframe: Fembed vía su API, Streamtape desencriptando
///     el "robotlink", y para el resto un barrido regex/DOM buscando .m3u8 / .mp4.
class XuperScraperEngine {
  XuperScraperEngine({http.Client? client}) : _client = client ?? http.Client();
  final http.Client _client;
  static const _timeout = Duration(seconds: 15);

  Map<String, String> _headers({String? referer}) => {
        'User-Agent': ScraperConfig.userAgent,
        'Accept': 'text/html,application/xhtml+xml,application/xml;q=0.9,*/*;q=0.8',
        'Accept-Language': 'es-ES,es;q=0.9,en;q=0.7',
        if (referer != null) 'Referer': referer,
      };

  Future<String> _get(Uri u, {String? referer}) async {
    final r = await _client.get(u, headers: _headers(referer: referer)).timeout(_timeout);
    if (r.statusCode != 200) {
      throw ScraperException('HTTP ${r.statusCode} en ${u.host}');
    }
    return utf8.decode(r.bodyBytes, allowMalformed: true);
  }

  // ── Búsqueda ──────────────────────────────────────────────────────────────
  Future<List<Anime>> search(String q) async {
    if (!ScraperConfig.isConfigured) {
      await Future.delayed(const Duration(milliseconds: 350));
      final low = q.toLowerCase();
      return {...kTrending, ...kContinue}
          .where((a) => a.title.toLowerCase().contains(low))
          .toList();
    }
    final base = Uri.parse(ScraperConfig.baseUrl);
    final body = await _get(
      Uri.parse('${ScraperConfig.baseUrl}${ScraperConfig.searchPath}${Uri.encodeQueryComponent(q)}'),
    );
    final doc = html_parser.parse(body);
    final seen = <String>{};
    final out = <Anime>[];
    for (final a in doc.querySelectorAll(ScraperConfig.resultSelector)) {
      final href = a.attributes['href'];
      if (href == null) continue;
      final url = base.resolve(href).toString();
      if (!seen.add(url)) continue;
      final img = a.querySelector('img');
      final title = (a.attributes['title'] ?? img?.attributes['alt'] ?? a.text).trim();
      if (title.isEmpty) continue;
      final cover = img?.attributes['data-src'] ?? img?.attributes['src'];
      out.add(Anime(
        title: title,
        url: url,
        cover: cover == null ? null : base.resolve(cover).toString(),
      ));
    }
    return out;
  }

  // ── Extracción de servidores ──────────────────────────────────────────────
  Future<List<VideoServer>> findServers(
    Anime anime, {
    required void Function(String) onStatus,
  }) async {
    if (!ScraperConfig.isConfigured || anime.url == null) {
      onStatus('Modo demo: simulando petición…');
      await Future.delayed(const Duration(milliseconds: 700));
      onStatus('Procesando árbol DOM…');
      await Future.delayed(const Duration(milliseconds: 700));
      return _demoServers;
    }

    final pageUrl = Uri.parse(anime.url!);
    onStatus('Descargando página…');
    final body = await _get(pageUrl);

    onStatus('Procesando árbol DOM…');
    final doc = html_parser.parse(body);
    final candidates = _findPlayers(doc, body, pageUrl);
    if (candidates.isEmpty) {
      throw ScraperException('No se encontraron reproductores (iframes) en la página.');
    }

    final servers = <VideoServer>[];
    for (var i = 0; i < candidates.length; i++) {
      final c = candidates[i];
      onStatus('Resolviendo ${c.url.host} (${i + 1}/${candidates.length})…');
      try {
        for (final s in await _resolve(c, pageUrl.toString())) {
          servers.add(VideoServer(
            name: _prettyHost(c.url.host),
            language: c.language,
            rawUrl: s.url,
            quality: s.quality,
          ));
        }
      } catch (_) {
        // Un servidor caído no debe tumbar el resto.
      }
    }
    if (servers.isEmpty) {
      throw ScraperException('Se hallaron reproductores pero ninguno expuso un .m3u8/.mp4.');
    }
    return servers;
  }

  List<_Candidate> _findPlayers(dom.Document doc, String rawHtml, Uri base) {
    final out = <_Candidate>[];
    final seen = <String>{};

    void add(String? src, dom.Element ctx) {
      if (src == null || src.isEmpty) return;
      final fixed = src.startsWith('//') ? 'https:$src' : src;
      final uri = base.resolve(fixed);
      if (!uri.scheme.startsWith('http')) return;
      if (seen.add(uri.toString())) out.add(_Candidate(uri, _detectLanguage(ctx)));
    }

    for (final f in doc.querySelectorAll('iframe')) {
      add(f.attributes['src'] ?? f.attributes['data-src'], f);
    }
    for (final e in doc.querySelectorAll('[data-player],[data-url],[data-src][data-lang]')) {
      add(e.attributes['data-player'] ?? e.attributes['data-url'] ?? e.attributes['data-src'], e);
    }
    // iframes inyectados por JS: URLs de hosts conocidos dentro de <script>.
    final known = RegExp(
      r'''https?:\\?/\\?/(?:[\w-]+\.)*(?:fembed|femax20|streamtape|streamsb|doodstream|mp4upload)[^"'\s<>\\]*''',
    );
    for (final m in known.allMatches(rawHtml.replaceAll(r'\/', '/'))) {
      final url = m.group(0)!;
      if (seen.add(Uri.parse(url).toString())) {
        out.add(_Candidate(Uri.parse(url), 'Otros'));
      }
    }
    return out;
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
    final t = buf.toString().toLowerCase();
    if (RegExp(r'\blat(ino)?\b|latam|espa[nñ]ol latino').hasMatch(t)) return 'Latino';
    if (RegExp(r'\bsub|jap|\bjp\b|vose').hasMatch(t)) return 'Japonés (subtitulado)';
    if (RegExp(r'cast|\besp\b').hasMatch(t)) return 'Castellano';
    return 'Otros';
  }

  Future<List<_Stream>> _resolve(_Candidate c, String referer) async {
    final host = c.url.host.toLowerCase();
    final path = c.url.path.toLowerCase();
    if (path.endsWith('.m3u8') || path.endsWith('.mp4')) {
      return [_Stream(c.url.toString(), path.endsWith('.m3u8') ? 'HLS' : 'MP4')];
    }
    if (host.contains('fembed') || host.contains('femax') || host.contains('fcdn')) {
      return _fembed(c.url);
    }
    final body = await _get(c.url, referer: referer);
    if (host.contains('streamtape')) {
      // El enlace real se arma en JS: '//host/get_video?...token=' + ('xxxx').substring(n)
      final m = RegExp(
        r"robotlink'\)\.innerHTML\s*=\s*'([^']+)'\s*\+\s*\('([^']+)'\)\.substring\((\d+)\)",
      ).firstMatch(body);
      if (m != null) {
        return [_Stream('https:${m[1]}${m[2]!.substring(int.parse(m[3]!))}', 'MP4')];
      }
    }
    return _sniffStreams(body);
  }

  Future<List<_Stream>> _fembed(Uri url) async {
    final id = url.pathSegments.where((s) => s.isNotEmpty).last;
    final r = await _client
        .post(
          Uri.https(url.host, '/api/source/$id'),
          headers: {
            ..._headers(referer: url.toString()),
            'Content-Type': 'application/x-www-form-urlencoded',
          },
          body: {'r': '', 'd': url.host},
        )
        .timeout(_timeout);
    final j = jsonDecode(r.body);
    if (j is Map && j['success'] == true) {
      return (j['data'] as List).map((e) => _Stream('${e['file']}', '${e['label']}')).toList();
    }
    return [];
  }

  List<_Stream> _sniffStreams(String body) {
    final text = body.replaceAll(r'\/', '/');
    final found = <String, _Stream>{};
    final re = RegExp(r'''https?://[^\s"'<>\\]+?\.(?:m3u8|mp4)(?:\?[^\s"'<>\\]*)?''');
    for (final m in re.allMatches(text)) {
      final u = m.group(0)!;
      found[u] = _Stream(u, u.contains('.m3u8') ? 'HLS' : 'MP4');
    }
    for (final s in html_parser.parse(body).querySelectorAll('video source[src], video[src]')) {
      final u = s.attributes['src']!;
      if (u.startsWith('http')) found[u] = _Stream(u, u.contains('.m3u8') ? 'HLS' : 'MP4');
    }
    return found.values.toList();
  }

  String _prettyHost(String h) {
    final parts = h.replaceFirst('www.', '').split('.');
    final n = parts.length > 1 ? parts[parts.length - 2] : parts.first;
    return n.isEmpty ? h : n[0].toUpperCase() + n.substring(1);
  }
}

const _demoServers = [
  VideoServer(
    name: 'Streamtape (demo)',
    language: 'Latino',
    rawUrl: 'https://test-streams.mux.dev/x36xhzz/x36xhzz.m3u8',
    quality: 'HLS',
  ),
  VideoServer(
    name: 'Fembed (demo)',
    language: 'Latino',
    rawUrl: 'https://test-videos.co.uk/vids/bigbuckbunny/mp4/h264/360/Big_Buck_Bunny_360_10s_1MB.mp4',
    quality: '360p',
  ),
  VideoServer(
    name: 'Streamtape (demo)',
    language: 'Japonés (subtitulado)',
    rawUrl: 'https://test-streams.mux.dev/x36xhzz/x36xhzz.m3u8',
    quality: 'HLS',
  ),
  VideoServer(
    name: 'Mp4upload (demo)',
    language: 'Japonés (subtitulado)',
    rawUrl: 'https://test-videos.co.uk/vids/bigbuckbunny/mp4/h264/720/Big_Buck_Bunny_720_10s_1MB.mp4',
    quality: '720p',
  ),
];

// ── Flujo UI del scraper ────────────────────────────────────────────────────

Future<void> runScraperFlow(BuildContext context, Anime anime) async {
  final status = ValueNotifier<String>('Iniciando motor…');
  final nav = Navigator.of(context, rootNavigator: true);
  showCupertinoDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (_) => CupertinoAlertDialog(
      title: const Text('Xuper Scraper Engine'),
      content: Padding(
        padding: const EdgeInsets.only(top: 14),
        child: Column(
          children: [
            const CupertinoActivityIndicator(radius: 14),
            const SizedBox(height: 12),
            ValueListenableBuilder<String>(
              valueListenable: status,
              builder: (_, v, __) => Text(v, style: const TextStyle(fontSize: 13)),
            ),
          ],
        ),
      ),
    ),
  );

  List<VideoServer> servers = [];
  Object? error;
  try {
    servers = await XuperScraperEngine().findServers(anime, onStatus: (s) => status.value = s);
  } catch (e) {
    error = e;
  }
  if (nav.mounted) nav.pop();
  status.dispose();
  if (!context.mounted) return;

  if (error != null || servers.isEmpty) {
    showCupertinoDialog<void>(
      context: context,
      builder: (c) => CupertinoAlertDialog(
        title: const Text('Sin resultados'),
        content: Text(error?.toString() ?? 'No se encontraron servidores.'),
        actions: [
          CupertinoDialogAction(
            isDefaultAction: true,
            onPressed: () => Navigator.pop(c),
            child: const Text('OK'),
          ),
        ],
      ),
    );
    return;
  }
  await showServersSheet(context, anime, servers);
}

Future<void> showServersSheet(
    BuildContext context, Anime anime, List<VideoServer> servers) {
  final state = AppScope.of(context);
  final groups = <String, List<VideoServer>>{};
  for (final s in servers) {
    groups.putIfAbsent(s.language, () => []).add(s);
  }
  return showGlassSheet<void>(
    context: context,
    builder: (ctx) => ListView(
      shrinkWrap: true,
      physics: const BouncingScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(20, 6, 20, 20),
      children: [
        Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  oxText(anime.title, size: 20, weight: FontWeight.w800),
                  const SizedBox(height: 2),
                  oxText('Servidores disponibles',
                      size: 12.5, color: OxyyColors.textSecondary),
                ],
              ),
            ),
            const Icon(CupertinoIcons.antenna_radiowaves_left_right,
                color: OxyyColors.accent, size: 22),
          ],
        ),
        for (final e in groups.entries) ...[
          const SizedBox(height: 18),
          oxText(e.key.toUpperCase(),
              size: 11,
              weight: FontWeight.w700,
              color: OxyyColors.accent,
              letterSpacing: 1.2),
          const SizedBox(height: 8),
          for (final s in e.value) _ServerTile(
            server: s,
            onTap: () async {
              Navigator.pop(ctx);
              await Clipboard.setData(ClipboardData(text: s.rawUrl));
              await state.addWatched(anime);
              if (!context.mounted) return;
              showCupertinoDialog<void>(
                context: context,
                builder: (c) => CupertinoAlertDialog(
                  title: const Text('URL lista'),
                  content: Text(
                    '${s.name} \u00b7 ${s.quality}\n\nLa URL cruda se copi\u00f3 al portapapeles. '
                    'Con\u00e9ctala a tu reproductor (video_player / media_kit).',
                  ),
                  actions: [
                    CupertinoDialogAction(
                      isDefaultAction: true,
                      onPressed: () => Navigator.pop(c),
                      child: const Text('OK'),
                    ),
                  ],
                ),
              );
            },
          ),
        ],
      ],
    ),
  );
}

class _ServerTile extends StatelessWidget {
  const _ServerTile({required this.server, required this.onTap});
  final VideoServer server;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: LiquidGlass(
        borderRadius: BorderRadius.circular(16),
        blur: 14,
        opacity: 0.08,
        padding: EdgeInsets.zero,
        child: CupertinoButton(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          onPressed: onTap,
          child: Row(
            children: [
              Container(
                width: 34,
                height: 34,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(10),
                  gradient: const LinearGradient(colors: OxyyColors.gradientHot),
                ),
                child: const Icon(CupertinoIcons.play_fill,
                    color: Colors.white, size: 16),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    oxText(server.name, size: 15, weight: FontWeight.w600),
                    oxText(server.rawUrl,
                        size: 10.5,
                        color: OxyyColors.textSecondary,
                        maxLines: 1),
                  ],
                ),
              ),
              oxText(server.quality,
                  size: 12, color: OxyyColors.textSecondary),
            ],
          ),
        ),
      ),
    );
  }
}

/// Men\u00fa contextual de cristal (long press).
void showConvexMenu(BuildContext context, Anime anime) {
  final state = AppScope.of(context);
  showGlassSheet<void>(
    context: context,
    builder: (ctx) => Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 18),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    oxText(anime.title, size: 17, weight: FontWeight.w800),
                    if (anime.genre.isNotEmpty)
                      oxText(anime.genre,
                          size: 12, color: OxyyColors.textSecondary),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          _MenuRow(
            icon: CupertinoIcons.play_circle_fill,
            label: 'Ver ahora',
            onTap: () {
              Navigator.pop(ctx);
              runScraperFlow(context, anime);
            },
          ),
          _MenuRow(
            icon: CupertinoIcons.arrow_2_circlepath,
            label: 'Buscar otras fuentes',
            onTap: () {
              Navigator.pop(ctx);
              runScraperFlow(context, anime);
            },
          ),
          _MenuRow(
            icon: CupertinoIcons.checkmark_circle,
            label: state.isPending(anime.title)
                ? 'Quitar de pendientes'
                : 'A\u00f1adir a pendientes',
            onTap: () {
              Navigator.pop(ctx);
              state.toggleWatchlist(anime.title);
            },
          ),
          _MenuRow(
            icon: CupertinoIcons.eye_fill,
            label: 'Marcar episodio como visto',
            onTap: () {
              Navigator.pop(ctx);
              state.addWatched(anime);
            },
          ),
        ],
      ),
    ),
  );
}

class _MenuRow extends StatelessWidget {
  const _MenuRow({required this.icon, required this.label, required this.onTap});
  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return CupertinoButton(
      padding: EdgeInsets.zero,
      onPressed: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 13),
        child: Row(
          children: [
            Icon(icon, size: 19, color: OxyyColors.accentSoft),
            const SizedBox(width: 13),
            Expanded(
              child: Text(label,
                  style: const TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w500,
                      color: OxyyColors.textPrimary)),
            ),
            const Icon(CupertinoIcons.chevron_right,
                size: 14, color: OxyyColors.textSecondary),
          ],
        ),
      ),
    );
  }
}

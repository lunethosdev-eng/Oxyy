// OXYY — app minimalista para ver anime.
// Flutter · CupertinoApp · estado local con shared_preferences · scraper client-side.

import 'dart:async';
import 'dart:convert';

import 'package:flutter/cupertino.dart';
import 'package:flutter/physics.dart';
import 'package:flutter/services.dart';
import 'package:html/dom.dart' as dom;
import 'package:html/parser.dart' as html_parser;
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import 'engine/downloader.dart';
import 'ui/downloads_screen.dart';
import 'ui/source_picker.dart';

// ════════════════════════════════════════════════════════════════════════════
// 1. TEMA
// ════════════════════════════════════════════════════════════════════════════

class OxyyColors {
  static const bg = Color(0xFF0A0A0C);
  static const surface = Color(0xFF141417);
  static const surfaceHigh = Color(0xFF1C1C21);
  static const accent = Color(0xFFF47521);
  static const textPrimary = Color(0xFFF5F5F7);
  static const textSecondary = Color(0xFF8E8E93);
  static const separator = Color(0xFF26262B);
}

Text oxText(
  String s, {
  double size = 15,
  FontWeight weight = FontWeight.w400,
  Color color = OxyyColors.textPrimary,
  TextAlign? align,
  int? maxLines,
  double? height,
  double? letterSpacing,
}) =>
    Text(
      s,
      textAlign: align,
      maxLines: maxLines,
      overflow: maxLines == null ? null : TextOverflow.ellipsis,
      style: TextStyle(
        fontSize: size,
        fontWeight: weight,
        color: color,
        height: height,
        letterSpacing: letterSpacing,
        decoration: TextDecoration.none,
      ),
    );

// ════════════════════════════════════════════════════════════════════════════
// 2. ESTADO LOCAL (autenticación real sin backend)
// ════════════════════════════════════════════════════════════════════════════

class AppState extends ChangeNotifier {
  SharedPreferences? _p;
  bool loaded = false;
  bool liquidEnabled = true;
  bool registered = false;
  String username = '';
  String nickname = '';
  String email = '';
  int bannerIndex = 0;
  int watched = 0;

  Future<void> load() async {
    _p = await SharedPreferences.getInstance();
    liquidEnabled = _p!.getBool('liquid') ?? true;
    registered = _p!.getBool('registered') ?? false;
    username = _p!.getString('username') ?? '';
    nickname = _p!.getString('nickname') ?? '';
    email = _p!.getString('email') ?? '';
    bannerIndex = _p!.getInt('banner') ?? 0;
    watched = _p!.getInt('watched') ?? 0;
    loaded = true;
    notifyListeners();
  }

  Future<void> setLiquid(bool v) async {
    liquidEnabled = v;
    notifyListeners();
    await _p?.setBool('liquid', v);
  }

  Future<void> register({
    required String username,
    required String nickname,
    required String email,
  }) async {
    this.username = username;
    this.nickname = nickname;
    this.email = email;
    registered = true;
    notifyListeners();
    await _p?.setString('username', username);
    await _p?.setString('nickname', nickname);
    await _p?.setString('email', email);
    await _p?.setBool('registered', true);
  }

  Future<void> cycleBanner() async {
    bannerIndex = (bannerIndex + 1) % kBanners.length;
    notifyListeners();
    await _p?.setInt('banner', bannerIndex);
  }

  Future<void> addWatched() async {
    watched++;
    notifyListeners();
    await _p?.setInt('watched', watched);
  }

  Future<void> logout() async {
    for (final k in ['registered', 'username', 'nickname', 'email', 'banner', 'watched']) {
      await _p?.remove(k);
    }
    registered = false;
    username = nickname = email = '';
    bannerIndex = 0;
    watched = 0;
    notifyListeners();
  }
}

class AppScope extends InheritedNotifier<AppState> {
  const AppScope({super.key, required AppState state, required super.child})
      : super(notifier: state);

  static AppState of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<AppScope>()!.notifier!;
}

// ════════════════════════════════════════════════════════════════════════════
// 3. MODELOS Y DATOS DE EJEMPLO
// ════════════════════════════════════════════════════════════════════════════

const kBanners = [
  Color(0xFF1B1B20),
  Color(0xFF2A1A10),
  Color(0xFF101A2A),
  Color(0xFF1A2A1A),
  Color(0xFF2A1020),
];

const _kTones = [
  Color(0xFF1E1E24),
  Color(0xFF241A14),
  Color(0xFF14202A),
  Color(0xFF1A241A),
  Color(0xFF261622),
  Color(0xFF22221A),
];

class Anime {
  const Anime({
    required this.title,
    this.genre = '',
    this.cover,
    this.url,
    this.progress = 0,
  });
  final String title;
  final String genre;
  final String? cover;
  final String? url;
  final double progress;

  Color get tone => _kTones[title.hashCode.abs() % _kTones.length];
}

const kTrending = [
  Anime(title: 'Sousou no Frieren', genre: 'Fantasía'),
  Anime(title: 'Jujutsu Kaisen', genre: 'Acción'),
  Anime(title: 'Solo Leveling', genre: 'Acción'),
  Anime(title: 'Kimetsu no Yaiba', genre: 'Shonen'),
  Anime(title: 'Chainsaw Man', genre: 'Horror'),
  Anime(title: 'Dandadan', genre: 'Sobrenatural'),
  Anime(title: 'Spy x Family', genre: 'Comedia'),
  Anime(title: 'Vinland Saga', genre: 'Histórico'),
];

const kContinue = [
  Anime(title: 'Jujutsu Kaisen', genre: 'T2 · Ep. 14', progress: 0.62),
  Anime(title: 'Dandadan', genre: 'T1 · Ep. 7', progress: 0.25),
  Anime(title: 'Vinland Saga', genre: 'T2 · Ep. 3', progress: 0.9),
];

class AchievementBadge {
  const AchievementBadge(this.title, this.desc, this.icon, this.goal);
  final String title;
  final String desc;
  final IconData icon;
  final int goal;
}

const kBadges = [
  AchievementBadge('Primer paso', '1 episodio', CupertinoIcons.play_fill, 1),
  AchievementBadge('Maratonista', '10 episodios', CupertinoIcons.flame_fill, 10),
  AchievementBadge('Otaku', '50 episodios', CupertinoIcons.star_fill, 50),
  AchievementBadge('Senpai', '100 episodios', CupertinoIcons.shield_fill, 100),
  AchievementBadge('Leyenda', '500 episodios', CupertinoIcons.bolt_fill, 500),
];

// ════════════════════════════════════════════════════════════════════════════
// 4. MOTOR GRÁFICO "LIQUID CLASS"
// ════════════════════════════════════════════════════════════════════════════

/// Botón líquido. Al presionar se estira (scale + skew según el punto de toque),
/// sus esquinas se desplazan como una burbuja y se dibuja una leve aberración
/// cromática. Al soltar, un resorte subamortiguado (equivalente físico a
/// Curves.elasticOut) lo hace rebotar antes de ejecutar la acción.
class LiquidButton extends StatefulWidget {
  const LiquidButton({
    super.key,
    required this.child,
    required this.onPressed,
    this.color = OxyyColors.accent,
    this.padding = const EdgeInsets.symmetric(horizontal: 28, vertical: 16),
    this.radius = 18,
    this.expand = false,
  });

  final Widget child;
  final VoidCallback? onPressed;
  final Color color;
  final EdgeInsetsGeometry padding;
  final double radius;
  final bool expand;

  @override
  State<LiquidButton> createState() => _LiquidButtonState();
}

class _LiquidButtonState extends State<LiquidButton> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController.unbounded(vsync: this, value: 0);
  Offset _touch = Offset.zero;

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  void _down(TapDownDetails d) {
    if (widget.onPressed == null) return;
    final box = context.findRenderObject() as RenderBox?;
    if (box != null && box.hasSize) {
      final s = box.size;
      _touch = Offset(
        ((d.localPosition.dx / s.width) * 2 - 1).clamp(-1.0, 1.0).toDouble(),
        ((d.localPosition.dy / s.height) * 2 - 1).clamp(-1.0, 1.0).toDouble(),
      );
    }
    HapticFeedback.selectionClick();
    _c.animateTo(1, duration: const Duration(milliseconds: 160), curve: Curves.easeOutCubic);
  }

  void _release() {
    _c.animateWith(SpringSimulation(
      const SpringDescription(mass: 1, stiffness: 220, damping: 8),
      _c.value,
      0,
      0,
    ));
  }

  void _tap() {
    final cb = widget.onPressed;
    if (cb == null) return;
    final liquid = AppScope.of(context).liquidEnabled;
    // El botón se estira y rebota antes de ejecutar la acción.
    Future.delayed(Duration(milliseconds: liquid ? 130 : 0), () {
      if (mounted) cb();
    });
  }

  @override
  Widget build(BuildContext context) {
    final liquid = AppScope.of(context).liquidEnabled;
    final enabled = widget.onPressed != null;

    Widget content = Padding(
      padding: widget.padding,
      child: Center(
        widthFactor: widget.expand ? null : 1,
        heightFactor: 1,
        child: DefaultTextStyle(
          style: const TextStyle(
            fontSize: 16,
            fontWeight: FontWeight.w700,
            color: CupertinoColors.white,
            decoration: TextDecoration.none,
          ),
          child: widget.child,
        ),
      ),
    );
    if (widget.expand) content = SizedBox(width: double.infinity, child: content);

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTapDown: _down,
      onTapUp: (_) => _release(),
      onTapCancel: _release,
      onTap: _tap,
      child: AnimatedBuilder(
        animation: _c,
        child: content,
        builder: (context, child) {
          final p = _c.value;
          if (!liquid) {
            return Opacity(
              opacity: enabled ? 1 - 0.25 * p.clamp(0.0, 1.0) : 0.4,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: widget.color,
                  borderRadius: BorderRadius.circular(widget.radius),
                ),
                child: child,
              ),
            );
          }
          final sx = 1 + 0.10 * p + 0.02 * _touch.dx.abs() * p;
          final sy = 1 - 0.07 * p;
          final m = Matrix4.identity()
            ..scale(sx, sy, 1.0)
            ..setEntry(0, 1, 0.05 * p * _touch.dx);
          return Opacity(
            opacity: enabled ? 1 : 0.4,
            child: Transform(
              alignment: Alignment.center,
              transform: m,
              child: CustomPaint(
                painter: _LiquidPainter(p, _touch, widget.color, widget.radius),
                child: child,
              ),
            ),
          );
        },
      ),
    );
  }
}

class _LiquidPainter extends CustomPainter {
  _LiquidPainter(this.p, this.touch, this.color, this.radius);
  final double p;
  final Offset touch;
  final Color color;
  final double radius;

  // "Bubble displacement": las esquinas cercanas al toque se hinchan y las
  // opuestas se tensan, deformando el borde de forma fluida.
  RRect _shape(Rect r) {
    double c(double sx, double sy) {
      final near = (sx * touch.dx + sy * touch.dy) / 2;
      return (radius * (1 + 0.65 * p * near + 0.15 * p.abs())).clamp(2.0, 80.0).toDouble();
    }

    return RRect.fromRectAndCorners(
      r,
      topLeft: Radius.circular(c(-1, -1)),
      topRight: Radius.circular(c(1, -1)),
      bottomLeft: Radius.circular(c(-1, 1)),
      bottomRight: Radius.circular(c(1, 1)),
    );
  }

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final amt = p.abs().clamp(0.0, 1.5).toDouble();
    if (amt > 0.03) {
      final shift = 3.2 * amt;
      final shape = _shape(rect);
      // Aberración cromática sutil (azul desplazado a la izquierda, rojo a la derecha).
      canvas.drawRRect(
        shape.shift(Offset(-shift, 0)),
        Paint()..color = const Color(0xFF5AC8FA).withOpacity((0.30 * amt).clamp(0.0, 0.4)),
      );
      canvas.drawRRect(
        shape.shift(Offset(shift, 0)),
        Paint()..color = const Color(0xFFFF453A).withOpacity((0.30 * amt).clamp(0.0, 0.4)),
      );
    }
    canvas.drawRRect(_shape(rect), Paint()..color = color);
  }

  @override
  bool shouldRepaint(_LiquidPainter old) =>
      old.p != p || old.touch != touch || old.color != color || old.radius != radius;
}

/// Contenedor elástico para tarjetas (resorte al presionar + long press).
class ElasticPress extends StatefulWidget {
  const ElasticPress({super.key, required this.child, this.onTap, this.onLongPress});
  final Widget child;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;

  @override
  State<ElasticPress> createState() => _ElasticPressState();
}

class _ElasticPressState extends State<ElasticPress> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController.unbounded(vsync: this, value: 0);

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  void _down(TapDownDetails _) =>
      _c.animateTo(1, duration: const Duration(milliseconds: 120), curve: Curves.easeOut);

  void _up() => _c.animateWith(SpringSimulation(
        const SpringDescription(mass: 1, stiffness: 240, damping: 10),
        _c.value,
        0,
        0,
      ));

  @override
  Widget build(BuildContext context) {
    final liquid = AppScope.of(context).liquidEnabled;
    return GestureDetector(
      onTapDown: _down,
      onTapUp: (_) => _up(),
      onTapCancel: _up,
      onTap: widget.onTap,
      onLongPress: () {
        HapticFeedback.mediumImpact();
        widget.onLongPress?.call();
      },
      child: AnimatedBuilder(
        animation: _c,
        child: widget.child,
        builder: (context, child) {
          final v = _c.value;
          final sx = liquid ? 1 - 0.035 * v : 1 - 0.05 * v;
          final sy = liquid ? 1 - 0.06 * v : 1 - 0.05 * v;
          return Transform(
            alignment: Alignment.center,
            transform: Matrix4.diagonal3Values(sx, sy, 1),
            child: child,
          );
        },
      ),
    );
  }
}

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

Future<void> showServersSheet(BuildContext context, Anime anime, List<VideoServer> servers) {
  final state = AppScope.of(context);
  final groups = <String, List<VideoServer>>{};
  for (final s in servers) {
    groups.putIfAbsent(s.language, () => []).add(s);
  }
  return showCupertinoModalPopup<void>(
    context: context,
    builder: (ctx) => CupertinoPopupSurface(
      child: SafeArea(
        top: false,
        child: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(ctx).height * 0.7),
          child: ListView(
            shrinkWrap: true,
            physics: const BouncingScrollPhysics(),
            padding: const EdgeInsets.fromLTRB(20, 20, 20, 12),
            children: [
              oxText(anime.title, size: 20, weight: FontWeight.w800),
              const SizedBox(height: 2),
              oxText('Servidores disponibles', size: 13, color: OxyyColors.textSecondary),
              for (final e in groups.entries) ...[
                const SizedBox(height: 18),
                oxText(e.key.toUpperCase(),
                    size: 12, weight: FontWeight.w700, color: OxyyColors.accent, letterSpacing: 1),
                const SizedBox(height: 6),
                for (final s in e.value)
                  CupertinoButton(
                    padding: const EdgeInsets.symmetric(vertical: 10),
                    onPressed: () async {
                      Navigator.pop(ctx);
                      await Clipboard.setData(ClipboardData(text: s.rawUrl));
                      await state.addWatched();
                      if (!context.mounted) return;
                      showCupertinoDialog<void>(
                        context: context,
                        builder: (c) => CupertinoAlertDialog(
                          title: const Text('URL lista'),
                          content: Text(
                            '${s.name} · ${s.quality}\n\nLa URL cruda se copió al portapapeles. '
                            'Conéctala a tu reproductor (video_player / media_kit).',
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
                    child: Row(
                      children: [
                        const Icon(CupertinoIcons.play_circle_fill,
                            color: OxyyColors.accent, size: 28),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              oxText(s.name, size: 16, weight: FontWeight.w600),
                              oxText(s.rawUrl,
                                  size: 11, color: OxyyColors.textSecondary, maxLines: 1),
                            ],
                          ),
                        ),
                        oxText(s.quality, size: 13, color: OxyyColors.textSecondary),
                      ],
                    ),
                  ),
              ],
            ],
          ),
        ),
      ),
    ),
  );
}

/// Menú contextual convexo (long press).
void showConvexMenu(BuildContext context, Anime anime) {
  final state = AppScope.of(context);
  showCupertinoModalPopup<void>(
    context: context,
    builder: (ctx) => CupertinoActionSheet(
      title: Text(anime.title),
      message: anime.genre.isEmpty ? null : Text(anime.genre),
      actions: [
        CupertinoActionSheetAction(
          onPressed: () {
            Navigator.pop(ctx);
            runScraperFlow(context, anime);
          },
          child: const Text('Ver ahora'),
        ),
        CupertinoActionSheetAction(
          onPressed: () {
            Navigator.pop(ctx);
            runScraperFlow(context, anime);
          },
          child: const Text('Buscar otras fuentes'),
        ),
        CupertinoActionSheetAction(
          onPressed: () {
            Navigator.pop(ctx);
            state.addWatched();
          },
          child: const Text('Marcar episodio como visto'),
        ),
      ],
      cancelButton: CupertinoActionSheetAction(
        isDefaultAction: true,
        onPressed: () => Navigator.pop(ctx),
        child: const Text('Cancelar'),
      ),
    ),
  );
}

// ════════════════════════════════════════════════════════════════════════════
// 6. APP + RAÍZ
// ════════════════════════════════════════════════════════════════════════════

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  SystemChrome.setSystemUIOverlayStyle(const SystemUiOverlayStyle(
    statusBarColor: CupertinoColors.transparent,
    statusBarIconBrightness: Brightness.light,
    systemNavigationBarColor: OxyyColors.bg,
    systemNavigationBarIconBrightness: Brightness.light,
  ));
  final state = AppState();
  runApp(OxyyApp(state: state));
  state.load();
  unawaited(DownloadManager.instance.init());
}

class OxyyApp extends StatelessWidget {
  const OxyyApp({super.key, required this.state});
  final AppState state;

  @override
  Widget build(BuildContext context) {
    return AppScope(
      state: state,
      child: const CupertinoApp(
        title: 'Oxyy',
        debugShowCheckedModeBanner: false,
        theme: CupertinoThemeData(
          brightness: Brightness.dark,
          primaryColor: OxyyColors.accent,
          scaffoldBackgroundColor: OxyyColors.bg,
          barBackgroundColor: Color(0xF00A0A0C),
        ),
        home: _Root(),
      ),
    );
  }
}

class _Root extends StatelessWidget {
  const _Root();

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    if (!s.loaded) {
      return const CupertinoPageScaffold(
        backgroundColor: OxyyColors.bg,
        child: SizedBox.expand(),
      );
    }
    return AnimatedSwitcher(
      duration: const Duration(milliseconds: 450),
      child: s.registered
          ? const MainShell(key: ValueKey('shell'))
          : const OnboardingScreen(key: ValueKey('onboarding')),
    );
  }
}

// ════════════════════════════════════════════════════════════════════════════
// 7. ONBOARDING
// ════════════════════════════════════════════════════════════════════════════

class _PageFx extends StatelessWidget {
  const _PageFx({required this.controller, required this.index, required this.child});
  final PageController controller;
  final int index;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: controller,
      child: child,
      builder: (context, child) {
        final page = controller.hasClients && controller.position.haveDimensions
            ? (controller.page ?? controller.initialPage.toDouble())
            : controller.initialPage.toDouble();
        final d = (page - index).abs().clamp(0.0, 1.0).toDouble();
        return Opacity(
          opacity: 1 - 0.5 * d,
          child: Transform.scale(scale: 1 - 0.06 * d, child: child),
        );
      },
    );
  }
}

class OnboardingScreen extends StatefulWidget {
  const OnboardingScreen({super.key});
  @override
  State<OnboardingScreen> createState() => _OnboardingScreenState();
}

class _OnboardingScreenState extends State<OnboardingScreen> {
  final _pc = PageController();
  final _user = TextEditingController();
  final _nick = TextEditingController();
  final _mail = TextEditingController();
  int _page = 0;
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    _pc.dispose();
    _user.dispose();
    _nick.dispose();
    _mail.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final u = _user.text.trim();
    final n = _nick.text.trim();
    final e = _mail.text.trim();
    String? err;
    if (u.length < 3) {
      err = 'El nombre de usuario debe tener al menos 3 caracteres.';
    } else if (n.isEmpty) {
      err = 'Elige un nickname.';
    } else if (!RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(e)) {
      err = 'Introduce un correo electrónico válido.';
    }
    if (err != null) {
      HapticFeedback.heavyImpact();
      setState(() => _error = err);
      return;
    }
    setState(() {
      _error = null;
      _saving = true;
    });
    await AppScope.of(context).register(username: u, nickname: n, email: e);
  }

  Widget _wordmark() => Row(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          oxText('oxyy', size: 48, weight: FontWeight.w900, letterSpacing: -1.5),
          oxText('.', size: 48, weight: FontWeight.w900, color: OxyyColors.accent),
        ],
      );

  Widget _field(TextEditingController c, String hint, IconData icon,
      {TextInputType? type, TextInputAction action = TextInputAction.next, bool last = false}) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: CupertinoTextField(
        controller: c,
        placeholder: hint,
        keyboardType: type,
        textInputAction: action,
        autocorrect: false,
        keyboardAppearance: Brightness.dark,
        cursorColor: OxyyColors.accent,
        style: const TextStyle(color: OxyyColors.textPrimary, fontSize: 16),
        placeholderStyle: const TextStyle(color: OxyyColors.textSecondary, fontSize: 16),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 16),
        prefix: Padding(
          padding: const EdgeInsets.only(left: 14),
          child: Icon(icon, size: 20, color: OxyyColors.textSecondary),
        ),
        decoration: BoxDecoration(
          color: OxyyColors.surface,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: OxyyColors.separator),
        ),
        onSubmitted: last ? (_) => _submit() : null,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    return CupertinoPageScaffold(
      backgroundColor: OxyyColors.bg,
      child: SafeArea(
        child: Column(
          children: [
            const SizedBox(height: 16),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                for (var i = 0; i < 2; i++)
                  AnimatedContainer(
                    duration: const Duration(milliseconds: 300),
                    curve: Curves.easeOutCubic,
                    margin: const EdgeInsets.symmetric(horizontal: 3),
                    width: _page == i ? 22 : 7,
                    height: 7,
                    decoration: BoxDecoration(
                      color: _page == i ? OxyyColors.accent : OxyyColors.separator,
                      borderRadius: BorderRadius.circular(4),
                    ),
                  ),
              ],
            ),
            Expanded(
              child: PageView(
                controller: _pc,
                // Arrastre con snap de página + rebote en los bordes, como iOS.
                physics: const PageScrollPhysics(parent: BouncingScrollPhysics()),
                onPageChanged: (i) {
                  FocusScope.of(context).unfocus();
                  setState(() => _page = i);
                },
                children: [
                  // ── Tarjeta 1: Liquid Class ──
                  _PageFx(
                    controller: _pc,
                    index: 0,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 24),
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          _wordmark(),
                          const SizedBox(height: 10),
                          oxText('Anime, sin ruido.',
                              size: 20, color: OxyyColors.textSecondary, weight: FontWeight.w500),
                          const SizedBox(height: 36),
                          Container(
                            padding: const EdgeInsets.all(18),
                            decoration: BoxDecoration(
                              color: OxyyColors.surface,
                              borderRadius: BorderRadius.circular(22),
                              border: Border.all(color: OxyyColors.separator),
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    Expanded(
                                      child: oxText('Liquid Class',
                                          size: 20, weight: FontWeight.w800),
                                    ),
                                    CupertinoSwitch(
                                      value: state.liquidEnabled,
                                      activeColor: OxyyColors.accent,
                                      onChanged: (v) {
                                        HapticFeedback.lightImpact();
                                        state.setLiquid(v);
                                      },
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 8),
                                oxText(
                                  'Botones y tarjetas con físicas elásticas, deformación '
                                  'líquida y aberración cromática. Puedes cambiarlo luego en tu perfil.',
                                  size: 14,
                                  color: OxyyColors.textSecondary,
                                  height: 1.4,
                                ),
                                const SizedBox(height: 18),
                                Center(
                                  child: LiquidButton(
                                    onPressed: () {},
                                    color: OxyyColors.surfaceHigh,
                                    child: const Text('Prueba el efecto'),
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(height: 28),
                          LiquidButton(
                            expand: true,
                            onPressed: () => _pc.nextPage(
                              duration: const Duration(milliseconds: 550),
                              curve: Curves.easeInOutCubicEmphasized,
                            ),
                            child: const Text('Continuar'),
                          ),
                        ],
                      ),
                    ),
                  ),
                  // ── Tarjeta 2: Registro ──
                  _PageFx(
                    controller: _pc,
                    index: 1,
                    child: GestureDetector(
                      behavior: HitTestBehavior.translucent,
                      onTap: () => FocusScope.of(context).unfocus(),
                      child: SingleChildScrollView(
                        physics: const BouncingScrollPhysics(),
                        padding: const EdgeInsets.fromLTRB(24, 32, 24, 24),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            oxText('Crea tu cuenta', size: 32, weight: FontWeight.w800),
                            const SizedBox(height: 6),
                            oxText('Se guarda solo en este dispositivo.',
                                size: 15, color: OxyyColors.textSecondary),
                            const SizedBox(height: 28),
                            _field(_user, 'Nombre de usuario', CupertinoIcons.person),
                            _field(_nick, 'Nickname', CupertinoIcons.at),
                            _field(_mail, 'Correo electrónico', CupertinoIcons.mail,
                                type: TextInputType.emailAddress,
                                action: TextInputAction.done,
                                last: true),
                            AnimatedSize(
                              duration: const Duration(milliseconds: 250),
                              curve: Curves.easeOutCubic,
                              child: _error == null
                                  ? const SizedBox(width: double.infinity)
                                  : Padding(
                                      padding: const EdgeInsets.only(bottom: 12),
                                      child: oxText(_error!,
                                          size: 13, color: const Color(0xFFFF453A)),
                                    ),
                            ),
                            const SizedBox(height: 8),
                            LiquidButton(
                              expand: true,
                              onPressed: _saving ? null : _submit,
                              child: _saving
                                  ? const CupertinoActivityIndicator(color: CupertinoColors.white)
                                  : const Text('Entrar a Oxyy'),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// ════════════════════════════════════════════════════════════════════════════
// 8. SHELL DE NAVEGACIÓN
// ════════════════════════════════════════════════════════════════════════════

class MainShell extends StatefulWidget {
  const MainShell({super.key});
  @override
  State<MainShell> createState() => _MainShellState();
}

class _MainShellState extends State<MainShell> {
  int _i = 0;
  static const _pages = <Widget>[
    HomeScreen(),
    SearchScreen(),
    DownloadsScreen(),
    ProfileScreen(),
  ];

  @override
  Widget build(BuildContext context) {
    final keyboard = MediaQuery.viewInsetsOf(context).bottom > 0;
    return CupertinoPageScaffold(
      backgroundColor: OxyyColors.bg,
      child: Column(
        children: [
          Expanded(
            child: AnimatedSwitcher(
              duration: const Duration(milliseconds: 300),
              switchInCurve: Curves.easeOutCubic,
              transitionBuilder: (child, anim) => FadeTransition(
                opacity: anim,
                child: SlideTransition(
                  position: Tween<Offset>(begin: const Offset(0, 0.02), end: Offset.zero)
                      .animate(anim),
                  child: child,
                ),
              ),
              child: KeyedSubtree(key: ValueKey(_i), child: _pages[_i]),
            ),
          ),
          if (!keyboard)
            CupertinoTabBar(
              currentIndex: _i,
              backgroundColor: const Color(0xF20A0A0C),
              activeColor: OxyyColors.accent,
              inactiveColor: OxyyColors.textSecondary,
              border: const Border(top: BorderSide(color: OxyyColors.separator, width: 0.5)),
              onTap: (i) {
                if (i != _i) HapticFeedback.selectionClick();
                setState(() => _i = i);
              },
              items: const [
                BottomNavigationBarItem(icon: Icon(CupertinoIcons.house_fill), label: 'Inicio'),
                BottomNavigationBarItem(icon: Icon(CupertinoIcons.search), label: 'Buscar'),
                BottomNavigationBarItem(
                    icon: Icon(CupertinoIcons.arrow_down_to_line), label: 'Descargas'),
                BottomNavigationBarItem(
                    icon: Icon(CupertinoIcons.person_crop_circle), label: 'Perfil'),
              ],
            ),
        ],
      ),
    );
  }
}

// ════════════════════════════════════════════════════════════════════════════
// 9. TARJETA DE ANIME
// ════════════════════════════════════════════════════════════════════════════

class AnimeCard extends StatelessWidget {
  const AnimeCard({super.key, required this.anime});
  final Anime anime;

  @override
  Widget build(BuildContext context) {
    return ElasticPress(
      onTap: () => showSourcePicker(
        context,
        title: anime.title,
        pageUrl: anime.url,
        posterUrl: anime.cover,
      ),
      onLongPress: () => showConvexMenu(context, anime),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(20),
        child: Container(
          color: anime.tone,
          child: Stack(
            fit: StackFit.expand,
            children: [
              if (anime.cover != null)
                Image.network(anime.cover!,
                    fit: BoxFit.cover, errorBuilder: (_, __, ___) => const SizedBox())
              else
                Center(
                  child: oxText(
                    anime.title.characters.first.toUpperCase(),
                    size: 72,
                    weight: FontWeight.w900,
                    color: const Color(0x14FFFFFF),
                  ),
                ),
              Positioned(
                left: 0,
                right: 0,
                bottom: 0,
                child: Container(
                  color: const Color(0xA6000000),
                  padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      oxText(anime.title, size: 14, weight: FontWeight.w700, maxLines: 1),
                      if (anime.genre.isNotEmpty) ...[
                        const SizedBox(height: 2),
                        oxText(anime.genre,
                            size: 12, color: OxyyColors.textSecondary, maxLines: 1),
                      ],
                      if (anime.progress > 0) ...[
                        const SizedBox(height: 8),
                        ClipRRect(
                          borderRadius: BorderRadius.circular(2),
                          child: Stack(
                            children: [
                              Container(height: 3, color: const Color(0x33FFFFFF)),
                              FractionallySizedBox(
                                widthFactor: anime.progress,
                                child: Container(height: 3, color: OxyyColors.accent),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// ════════════════════════════════════════════════════════════════════════════
// 10. HOME
// ════════════════════════════════════════════════════════════════════════════

class HomeScreen extends StatelessWidget {
  const HomeScreen({super.key});

  Widget _title(String t) => SliverToBoxAdapter(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 26, 20, 12),
          child: oxText(t, size: 22, weight: FontWeight.w800),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    return SafeArea(
      bottom: false,
      child: CustomScrollView(
        physics: const BouncingScrollPhysics(parent: AlwaysScrollableScrollPhysics()),
        slivers: [
          CupertinoSliverRefreshControl(
            onRefresh: () => Future.delayed(const Duration(milliseconds: 700)),
          ),
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 12, 20, 0),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  oxText('Hola, ${s.nickname}', size: 14, color: OxyyColors.textSecondary),
                  const SizedBox(height: 4),
                  oxText('Descubre', size: 34, weight: FontWeight.w800, letterSpacing: -0.5),
                ],
              ),
            ),
          ),
          _title('Continuar viendo'),
          SliverToBoxAdapter(
            child: SizedBox(
              height: 170,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                physics: const BouncingScrollPhysics(),
                padding: const EdgeInsets.symmetric(horizontal: 20),
                itemCount: kContinue.length,
                separatorBuilder: (_, __) => const SizedBox(width: 14),
                itemBuilder: (_, i) => SizedBox(width: 260, child: AnimeCard(anime: kContinue[i])),
              ),
            ),
          ),
          _title('Tendencias'),
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
            sliver: SliverGrid(
              delegate: SliverChildBuilderDelegate(
                (_, i) => AnimeCard(anime: kTrending[i]),
                childCount: kTrending.length,
              ),
              gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: 2,
                mainAxisSpacing: 14,
                crossAxisSpacing: 14,
                childAspectRatio: 0.72,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

// ════════════════════════════════════════════════════════════════════════════
// 11. SEARCH
// ════════════════════════════════════════════════════════════════════════════

class SearchScreen extends StatefulWidget {
  const SearchScreen({super.key});
  @override
  State<SearchScreen> createState() => _SearchScreenState();
}

class _SearchScreenState extends State<SearchScreen> {
  final _ctrl = TextEditingController();
  Timer? _debounce;
  String _query = '';
  bool _loading = false;
  String? _error;
  List<Anime> _results = [];

  @override
  void dispose() {
    _debounce?.cancel();
    _ctrl.dispose();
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
      final r = await XuperScraperEngine().search(q);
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
            // La cabecera se oculta con animación al empezar a escribir.
            AnimatedSize(
              duration: const Duration(milliseconds: 280),
              curve: Curves.easeOutCubic,
              child: typing
                  ? const SizedBox(width: double.infinity)
                  : Padding(
                      padding: const EdgeInsets.only(top: 12, bottom: 14),
                      child: oxText('Buscar', size: 34, weight: FontWeight.w800, letterSpacing: -0.5),
                    ),
            ),
            Padding(
              padding: EdgeInsets.only(top: typing ? 12 : 0),
              child: CupertinoSearchTextField(
                controller: _ctrl,
                placeholder: 'Anime, géneros…',
                style: const TextStyle(color: OxyyColors.textPrimary),
                placeholderStyle: const TextStyle(color: OxyyColors.textSecondary),
                backgroundColor: OxyyColors.surface,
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
      return Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          for (final g in ['Shonen', 'Isekai', 'Romance', 'Mecha', 'Terror'])
            ElasticPress(
              onTap: () {
                _ctrl.text = g;
                _onChanged(g);
              },
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
                decoration: BoxDecoration(
                  color: OxyyColors.surface,
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(color: OxyyColors.separator),
                ),
                child: oxText(g, size: 14, weight: FontWeight.w600),
              ),
            ),
        ],
      );
    }
    if (_loading) return const Center(child: CupertinoActivityIndicator(radius: 14));
    if (_error != null) {
      return Center(child: oxText(_error!, color: OxyyColors.textSecondary, align: TextAlign.center));
    }
    if (_results.isEmpty) {
      return Center(child: oxText('Sin resultados', color: OxyyColors.textSecondary));
    }
    return GridView.builder(
      physics: const BouncingScrollPhysics(),
      padding: const EdgeInsets.only(bottom: 24),
      itemCount: _results.length,
      gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: 2,
        mainAxisSpacing: 14,
        crossAxisSpacing: 14,
        childAspectRatio: 0.72,
      ),
      itemBuilder: (_, i) => AnimeCard(anime: _results[i]),
    );
  }
}

// ════════════════════════════════════════════════════════════════════════════
// 12. PERFIL
// ════════════════════════════════════════════════════════════════════════════

class ProfileScreen extends StatelessWidget {
  const ProfileScreen({super.key});

  Widget _row(String label, String value, {bool last = false}) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        decoration: BoxDecoration(
          border: last ? null : const Border(bottom: BorderSide(color: OxyyColors.separator)),
        ),
        child: Row(
          children: [
            oxText(label, size: 15, color: OxyyColors.textSecondary),
            const SizedBox(width: 16),
            Expanded(child: oxText(value, size: 15, align: TextAlign.right, maxLines: 1)),
          ],
        ),
      );

  Widget _card(List<Widget> children) => Container(
        decoration: BoxDecoration(
          color: OxyyColors.surface,
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: OxyyColors.separator),
        ),
        child: Column(children: children),
      );

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final initial = (s.nickname.isNotEmpty ? s.nickname : s.username).isEmpty
        ? '?'
        : (s.nickname.isNotEmpty ? s.nickname : s.username).characters.first.toUpperCase();
    final unlocked = kBadges.where((b) => s.watched >= b.goal).length;

    return CustomScrollView(
      physics: const BouncingScrollPhysics(parent: AlwaysScrollableScrollPhysics()),
      slivers: [
        // Banner + avatar superpuesto
        SliverToBoxAdapter(
          child: SizedBox(
            height: 210,
            child: Stack(
              clipBehavior: Clip.none,
              children: [
                Positioned(
                  top: 0,
                  left: 0,
                  right: 0,
                  height: 170,
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 400),
                    color: kBanners[s.bannerIndex % kBanners.length],
                  ),
                ),
                Positioned(
                  top: MediaQuery.paddingOf(context).top + 8,
                  right: 16,
                  child: LiquidButton(
                    radius: 14,
                    color: const Color(0x99000000),
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
                    onPressed: s.cycleBanner,
                    child: const Text('Cambiar banner', style: TextStyle(fontSize: 13)),
                  ),
                ),
                Positioned(
                  left: 20,
                  bottom: 0,
                  child: Container(
                    width: 88,
                    height: 88,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: OxyyColors.accent,
                      shape: BoxShape.circle,
                      border: Border.all(color: OxyyColors.bg, width: 5),
                    ),
                    child: oxText(initial, size: 38, weight: FontWeight.w800),
                  ),
                ),
              ],
            ),
          ),
        ),
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(20, 14, 20, 40),
          sliver: SliverList(
            delegate: SliverChildListDelegate([
              oxText(s.username, size: 26, weight: FontWeight.w800),
              const SizedBox(height: 2),
              oxText('@${s.nickname}', size: 15, color: OxyyColors.textSecondary),
              const SizedBox(height: 24),
              oxText('Mis datos', size: 18, weight: FontWeight.w800),
              const SizedBox(height: 10),
              _card([
                _row('Usuario', s.username),
                _row('Nickname', s.nickname),
                _row('Correo', s.email, last: true),
              ]),
              const SizedBox(height: 24),
              Row(
                children: [
                  Expanded(child: oxText('Insignias y Premios', size: 18, weight: FontWeight.w800)),
                  oxText('$unlocked/${kBadges.length}',
                      size: 14, color: OxyyColors.accent, weight: FontWeight.w700),
                ],
              ),
              const SizedBox(height: 4),
              oxText('Episodios vistos: ${s.watched}', size: 13, color: OxyyColors.textSecondary),
              const SizedBox(height: 12),
              Wrap(
                spacing: 12,
                runSpacing: 12,
                children: [
                  for (final b in kBadges) _BadgeTile(badge: b, unlocked: s.watched >= b.goal),
                ],
              ),
              const SizedBox(height: 24),
              oxText('Ajustes', size: 18, weight: FontWeight.w800),
              const SizedBox(height: 10),
              _card([
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                  child: Row(
                    children: [
                      Expanded(child: oxText('Liquid Class', size: 15)),
                      CupertinoSwitch(
                        value: s.liquidEnabled,
                        activeColor: OxyyColors.accent,
                        onChanged: s.setLiquid,
                      ),
                    ],
                  ),
                ),
              ]),
              const SizedBox(height: 20),
              LiquidButton(
                expand: true,
                color: OxyyColors.surfaceHigh,
                onPressed: () => showCupertinoDialog<void>(
                  context: context,
                  builder: (c) => CupertinoAlertDialog(
                    title: const Text('Cerrar sesión'),
                    content: const Text('Se borrarán los datos locales de tu cuenta.'),
                    actions: [
                      CupertinoDialogAction(
                        onPressed: () => Navigator.pop(c),
                        child: const Text('Cancelar'),
                      ),
                      CupertinoDialogAction(
                        isDestructiveAction: true,
                        onPressed: () {
                          Navigator.pop(c);
                          s.logout();
                        },
                        child: const Text('Cerrar sesión'),
                      ),
                    ],
                  ),
                ),
                child: const Text('Cerrar sesión'),
              ),
            ]),
          ),
        ),
      ],
    );
  }
}

class _BadgeTile extends StatelessWidget {
  const _BadgeTile({required this.badge, required this.unlocked});
  final AchievementBadge badge;
  final bool unlocked;

  @override
  Widget build(BuildContext context) {
    final w = (MediaQuery.sizeOf(context).width - 40 - 24) / 3;
    return Container(
      width: w,
      padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 6),
      decoration: BoxDecoration(
        color: OxyyColors.surface,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: unlocked ? OxyyColors.accent : OxyyColors.separator),
      ),
      child: Opacity(
        opacity: unlocked ? 1 : 0.45,
        child: Column(
          children: [
            Container(
              width: 46,
              height: 46,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: unlocked ? OxyyColors.accent : OxyyColors.surfaceHigh,
              ),
              child: Icon(unlocked ? badge.icon : CupertinoIcons.lock_fill,
                  size: 22, color: CupertinoColors.white),
            ),
            const SizedBox(height: 8),
            oxText(badge.title, size: 12, weight: FontWeight.w700, align: TextAlign.center, maxLines: 1),
            const SizedBox(height: 2),
            oxText(badge.desc, size: 10, color: OxyyColors.textSecondary, align: TextAlign.center, maxLines: 1),
          ],
        ),
      ),
    );
  }
}

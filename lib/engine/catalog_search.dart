// OXYY · Búsqueda del catálogo HTML configurable.
// La búsqueda permanece separada del flujo de reproducción: seleccionar un
// resultado siempre pasa por ProviderRegistry y el selector de fuentes.

import 'dart:convert';

import 'package:html/parser.dart' as html_parser;
import 'package:http/http.dart' as http;

import '../data/catalog.dart';
import '../data/models.dart';

class CatalogSearchConfig {
  const CatalogSearchConfig._();

  static const baseUrl =
      String.fromEnvironment('CATALOG_BASE', defaultValue: '');
  static const searchPath =
      String.fromEnvironment('CATALOG_SEARCH', defaultValue: '/?s=');
  static const resultSelector = String.fromEnvironment(
    'CATALOG_RESULT_SELECTOR',
    defaultValue: 'article a[href], .anime-card a[href], .item a[href]',
  );
  static const userAgent =
      'Mozilla/5.0 (Linux; Android 14; Pixel 8) AppleWebKit/537.36 '
      '(KHTML, like Gecko) Chrome/126.0.0.0 Mobile Safari/537.36';

  static bool get isConfigured => baseUrl.isNotEmpty;
}

class CatalogSearchService {
  CatalogSearchService({http.Client? client}) : _client = client ?? http.Client();

  final http.Client _client;

  void close() => _client.close();

  Future<List<Anime>> search(String query) async {
    final q = query.trim();
    if (q.isEmpty) return const <Anime>[];

    // El catálogo local se conserva como modo de demostración de búsqueda;
    // no se utiliza como fuente de reproducción. La reproducción real siempre
    // se resuelve posteriormente mediante ProviderRegistry.
    if (!CatalogSearchConfig.isConfigured) {
      await Future<void>.delayed(const Duration(milliseconds: 250));
      final low = q.toLowerCase();
      final seen = <String>{};
      return <Anime>[
        for (final anime in <Anime>[...kTrending, ...kContinue])
          if (anime.title.toLowerCase().contains(low) && seen.add(anime.id)) anime,
      ];
    }

    final base = Uri.parse(CatalogSearchConfig.baseUrl);
    final searchUri = Uri.parse(
      '${CatalogSearchConfig.baseUrl}${CatalogSearchConfig.searchPath}'
      '${Uri.encodeQueryComponent(q)}',
    );
    final response = await _client
        .get(
          searchUri,
          headers: const <String, String>{
            'User-Agent': CatalogSearchConfig.userAgent,
            'Accept': 'text/html,application/xhtml+xml,application/xml;q=0.9,*/*;q=0.8',
            'Accept-Language': 'es-ES,es;q=0.9,en;q=0.7',
          },
        )
        .timeout(const Duration(seconds: 18));
    if (response.statusCode != 200) {
      throw CatalogSearchException('HTTP ${response.statusCode} en ${base.host}');
    }

    final body = utf8.decode(response.bodyBytes, allowMalformed: true);
    final doc = html_parser.parse(body);
    final seen = <String>{};
    final results = <Anime>[];
    for (final anchor in doc.querySelectorAll(CatalogSearchConfig.resultSelector)) {
      final href = anchor.attributes['href'];
      if (href == null || href.trim().isEmpty) continue;
      final url = base.resolve(href).toString();
      if (!seen.add(url)) continue;

      final image = anchor.querySelector('img');
      final title = (anchor.attributes['title'] ??
              image?.attributes['alt'] ??
              anchor.text)
          .trim();
      if (title.isEmpty) continue;
      final cover = image?.attributes['data-src'] ?? image?.attributes['src'];
      results.add(Anime(
        title: title,
        url: url,
        cover: cover == null ? null : base.resolve(cover).toString(),
      ));
    }
    return results;
  }
}

class CatalogSearchException implements Exception {
  const CatalogSearchException(this.message);
  final String message;

  @override
  String toString() => message;
}

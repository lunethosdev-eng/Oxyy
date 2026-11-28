// OXYY — Catálogo real de anime mediante Jikan API (datos de MyAnimeList).
// Este servicio solo proporciona metadatos. Nunca fabrica URLs de vídeo.
import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import '../data/models.dart';

class CatalogSearchConfig {
  const CatalogSearchConfig._();
  static const apiBase = 'https://api.jikan.moe/v4';
  static bool get isConfigured => true;
}

class CatalogSearchService {
  CatalogSearchService({http.Client? client}) : _client = client ?? http.Client();
  final http.Client _client;
  static Future<void> _requestQueue = Future<void>.value();
  static DateTime? _lastRequestAt;
  void close() => _client.close();

  Future<List<Anime>> search(String query) async {
    final q = query.trim();
    if (q.isEmpty) return const [];
    final json = await _get('/anime', {
      'q': q,
      'limit': '24',
      'sfw': 'true',
      'order_by': 'popularity',
      'sort': 'asc',
    });
    return _animeList(json['data']);
  }

  Future<List<Anime>> searchGenre(String genre) async {
    const ids = <String, String>{'Shonen': '27', 'Isekai': '62', 'Romance': '22', 'Mecha': '18', 'Terror': '14', 'Fantasía': '10', 'Comedia': '4', 'Deportes': '30'};
    final id = ids[genre];
    if (id == null) return search(genre);
    final json = await _get('/anime', {'genres': id, 'limit': '24', 'sfw': 'true', 'order_by': 'popularity', 'sort': 'asc'});
    return _animeList(json['data']);
  }

  Future<List<Anime>> popular({int limit = 18}) async {
    final json = await _get('/top/anime', {
      'filter': 'bypopularity',
      'limit': '$limit',
    });
    return _animeList(json['data']);
  }

  Future<AnimeCatalogDetail> details(Anime anime) async {
    final id = anime.malId;
    if (id == null) throw const CatalogSearchException('El título no tiene un ID de catálogo válido.');
    final json = await _get('/anime/$id/full');
    final data = _map(json['data']);
    return AnimeCatalogDetail.fromJson(data, fallback: anime);
  }

  Future<List<CatalogEpisode>> episodes(int malId, {int page = 1}) async {
    final json = await _get('/anime/$malId/episodes', {'page': '$page'});
    final data = json['data'];
    if (data is! List) return const [];
    return data.whereType<Map>().map((e) => CatalogEpisode.fromJson(Map<String, dynamic>.from(e))).toList();
  }

  Future<Map<String, dynamic>> _get(String path, [Map<String, String>? query]) async {
    final release = Completer<void>();
    final previous = _requestQueue;
    _requestQueue = release.future;
    await previous;
    try {
      final last = _lastRequestAt;
      if (last != null) {
        final wait = 750 - DateTime.now().difference(last).inMilliseconds;
        if (wait > 0) await Future<void>.delayed(Duration(milliseconds: wait));
      }
      _lastRequestAt = DateTime.now();
      final uri = Uri.parse('${CatalogSearchConfig.apiBase}$path').replace(queryParameters: query);
      http.Response response;
      try {
        response = await _client.get(uri, headers: const {
          'Accept': 'application/json',
          'User-Agent': 'Oxyy/1.0 (anime catalog client)',
        }).timeout(const Duration(seconds: 35));
        if (response.statusCode == 429) {
          await Future<void>.delayed(const Duration(seconds: 2));
          response = await _client.get(uri, headers: const {'Accept': 'application/json', 'User-Agent': 'Oxyy/1.0'}).timeout(const Duration(seconds: 35));
        }
      } on TimeoutException {
        throw const CatalogSearchException('El catálogo está tardando en responder. Comprueba tu conexión e inténtalo de nuevo.');
      }
      if (response.statusCode == 429) throw const CatalogSearchException('El catálogo está ocupado. Espera unos segundos e inténtalo de nuevo.');
      if (response.statusCode != 200) {
        throw CatalogSearchException('Catálogo no disponible (HTTP ${response.statusCode}).');
      }
      final decoded = jsonDecode(utf8.decode(response.bodyBytes));
      if (decoded is! Map<String, dynamic>) throw const CatalogSearchException('Respuesta inválida del catálogo.');
      return decoded;
    } finally {
      release.complete();
    }
  }

  List<Anime> _animeList(dynamic value) {
    if (value is! List) return const [];
    return value.whereType<Map>().map((e) => Anime.fromCatalog(Map<String, dynamic>.from(e))).toList();
  }

  Map<String, dynamic> _map(dynamic value) => value is Map<String, dynamic> ? value : <String, dynamic>{};
}

class AnimeCatalogDetail {
  const AnimeCatalogDetail({required this.anime, required this.synopsis, required this.score, required this.rank, required this.status, required this.season, required this.studios, required this.genres, required this.relations, required this.episodesTotal, required this.year});
  final Anime anime;
  final String synopsis;
  final double? score;
  final int? rank;
  final String status;
  final String season;
  final List<String> studios;
  final List<String> genres;
  final List<CatalogRelation> relations;
  final int? episodesTotal;
  final int? year;

  factory AnimeCatalogDetail.fromJson(Map<String, dynamic> j, {required Anime fallback}) {
    List<String> names(dynamic v) => v is List ? v.whereType<Map>().map((e) => '${e['name'] ?? ''}').where((s) => s.isNotEmpty).toList() : const [];
    final relations = <CatalogRelation>[];
    if (j['relations'] is List) {
      for (final r in j['relations'] as List) {
        if (r is! Map) continue;
        final entries = r['entry'];
        if (entries is List) for (final e in entries.whereType<Map>()) {
          if (e['type'] != 'anime') continue;
          final id = (e['mal_id'] as num?)?.toInt();
          if (id != null) relations.add(CatalogRelation(id: id, title: '${e['name'] ?? 'Título relacionado'}', relation: '${r['relation'] ?? 'Relacionado'}', url: e['url']?.toString()));
        }
      }
    }
    final aired = j['aired'] is Map ? j['aired'] as Map : const {};
    final season = [j['season'], j['year']].where((v) => v != null).join(' ');
    return AnimeCatalogDetail(
      anime: Anime.fromCatalog(j).copyWith(url: fallback.url),
      synopsis: (j['synopsis'] ?? '').toString(),
      score: (j['score'] as num?)?.toDouble(),
      rank: (j['rank'] as num?)?.toInt(),
      status: (j['status'] ?? 'Estado no informado').toString(),
      season: season.isEmpty ? 'Temporada no informada' : season,
      studios: names(j['studios']),
      genres: [...names(j['genres']), ...names(j['themes'])].toSet().toList(),
      relations: relations,
      episodesTotal: (j['episodes'] as num?)?.toInt(),
      year: (aired['prop'] is Map && aired['prop']['from'] is Map) ? (aired['prop']['from']['year'] as num?)?.toInt() : (j['year'] as num?)?.toInt(),
    );
  }
}

class CatalogEpisode {
  const CatalogEpisode({required this.number, required this.title, this.titleJapanese, this.titleRomanji, this.aired});
  final int number;
  final String title;
  final String? titleJapanese;
  final String? titleRomanji;
  final String? aired;
  factory CatalogEpisode.fromJson(Map<String, dynamic> j) => CatalogEpisode(
    number: (j['mal_id'] as num?)?.toInt() ?? 0,
    title: (j['title'] ?? 'Episodio ${j['mal_id'] ?? ''}').toString(),
    titleJapanese: j['title_japanese']?.toString(),
    titleRomanji: j['title_romanji']?.toString(),
    aired: j['aired']?.toString(),
  );
}

class CatalogRelation {
  const CatalogRelation({required this.id, required this.title, required this.relation, this.url});
  final int id;
  final String title;
  final String relation;
  final String? url;
}

class CatalogSearchException implements Exception {
  const CatalogSearchException(this.message);
  final String message;
  @override
  String toString() => message;
}

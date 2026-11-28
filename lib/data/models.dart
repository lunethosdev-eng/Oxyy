// OXYY — Modelos de dominio.
import 'package:flutter/cupertino.dart';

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
    this.studio = '',
    this.episodeLabel = '',
    this.malId,
    this.year,
    this.episodes,
    this.synopsis = '',
    this.score,
    this.status = '',
  });

  final String title;
  final String genre;
  final String? cover;
  final String? url;
  final String studio;
  final String episodeLabel;
  final int? malId;
  final int? year;
  final int? episodes;
  final String synopsis;
  final double? score;
  final String status;

  /// Identificador estable para listas, historial y matches.
  String get id => malId == null ? title.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]'), '-') : 'mal:$malId';

  Color get tone => _kTones[title.hashCode.abs() % _kTones.length];

  factory Anime.fromCatalog(Map<String, dynamic> j) {
    final images = j['images'] is Map ? j['images'] as Map : const {};
    final jpg = images['jpg'] is Map ? images['jpg'] as Map : const {};
    final image = (jpg['large_image_url'] ?? jpg['image_url'] ?? '').toString();
    final genres = j['genres'] is List ? (j['genres'] as List).whereType<Map>().map((e) => '${e['name'] ?? ''}').where((e) => e.isNotEmpty).take(2).join(' · ') : '';
    final studios = j['studios'] is List ? (j['studios'] as List).whereType<Map>().map((e) => '${e['name'] ?? ''}').where((e) => e.isNotEmpty).join(', ') : '';
    return Anime(title: (j['title'] ?? j['title_english'] ?? 'Anime').toString(), genre: genres, cover: image.isEmpty ? null : image, url: j['url']?.toString(), studio: studios, malId: (j['mal_id'] as num?)?.toInt(), year: (j['year'] as num?)?.toInt(), episodes: (j['episodes'] as num?)?.toInt(), synopsis: (j['synopsis'] ?? '').toString(), score: (j['score'] as num?)?.toDouble(), status: (j['status'] ?? '').toString());
  }

  Anime copyWith({
    String? genre,
    String? cover,
    String? url,
    String? episodeLabel,
    int? malId,
    int? year,
    int? episodes,
    String? synopsis,
    double? score,
    String? status,
  }) =>
      Anime(
        title: title,
        genre: genre ?? this.genre,
        cover: cover ?? this.cover,
        url: url ?? this.url,
        studio: studio,
        episodeLabel: episodeLabel ?? this.episodeLabel,
        malId: malId ?? this.malId,
        year: year ?? this.year,
        episodes: episodes ?? this.episodes,
        synopsis: synopsis ?? this.synopsis,
        score: score ?? this.score,
        status: status ?? this.status,
      );
}

class AchievementBadge {
  const AchievementBadge(this.title, this.desc, this.icon, this.goal);
  final String title;
  final String desc;
  final IconData icon;
  final int goal;
}

/// Una entrada del historial de visualización. Alimenta las estadísticas.
class WatchEntry {
  const WatchEntry({
    required this.animeId,
    required this.title,
    required this.genre,
    required this.studio,
    required this.minutes,
    required this.watchedAt,
    this.episode = 1,
    this.sessionId,
    this.watchedSeconds,
    this.completed = false,
  });

  final String animeId;
  final String title;
  final String genre;
  final String studio;
  final int minutes;
  final DateTime watchedAt;
  final int episode;
  final String? sessionId;
  final int? watchedSeconds;
  final bool completed;

  Map<String, dynamic> toJson() => {
        'animeId': animeId,
        'title': title,
        'genre': genre,
        'studio': studio,
        'minutes': minutes,
        'watchedAt': watchedAt.toIso8601String(),
        'episode': episode,
        'sessionId': sessionId,
        'watchedSeconds': watchedSeconds,
        'completed': completed,
      };

  static WatchEntry fromJson(Map<String, dynamic> j) => WatchEntry(
        animeId: '${j['animeId']}',
        title: '${j['title']}',
        genre: '${j['genre']}',
        studio: '${j['studio']}',
        minutes: (j['minutes'] as num?)?.toInt() ?? 0,
        watchedAt: DateTime.tryParse('${j['watchedAt']}') ??
            DateTime.fromMillisecondsSinceEpoch(0),
        episode: (j['episode'] as num?)?.toInt() ?? 1,
        sessionId: j['sessionId']?.toString(),
        watchedSeconds: (j['watchedSeconds'] as num?)?.toInt(),
        completed: j['completed'] == true,
      );
}

/// Agregado de estadísticas de visualización.
class WatchStats {
  const WatchStats({
    required this.totalMinutes,
    required this.episodes,
    required this.uniqueTitles,
    required this.byGenre,
    required this.byStudio,
    required this.byDay,
    required this.streak,
    required this.longestStreak,
    required this.favoriteTitle,
    required this.favoriteGenre,
    required this.busiestDay,
  });

  final int totalMinutes;
  final int episodes;
  final int uniqueTitles;
  final List<MapEntry<String, int>> byGenre;
  final List<MapEntry<String, int>> byStudio;

  /// Minutos por día de la última semana (7 entradas, la última = hoy).
  final List<int> byDay;
  final int streak;
  final int longestStreak;
  final String favoriteTitle;
  final String favoriteGenre;
  final String busiestDay;

  double get hours => totalMinutes / 60.0;
  String get hoursLabel =>
      hours >= 10 ? hours.toStringAsFixed(0) : hours.toStringAsFixed(1);

  static const empty = WatchStats(
    totalMinutes: 0,
    episodes: 0,
    uniqueTitles: 0,
    byGenre: [],
    byStudio: [],
    byDay: [0, 0, 0, 0, 0, 0, 0],
    streak: 0,
    longestStreak: 0,
    favoriteTitle: '—',
    favoriteGenre: '—',
    busiestDay: '—',
  );
}

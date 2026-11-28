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
    this.progress = 0,
    this.studio = '',
    this.year = 2024,
    this.episodes = 12,
    this.minutesPerEpisode = 24,
    this.episodeLabel = '',
  });

  final String title;
  final String genre;
  final String? cover;
  final String? url;
  final double progress;
  final String studio;
  final int year;
  final int episodes;
  final int minutesPerEpisode;
  final String episodeLabel;

  /// Identificador estable para listas, historial y matches.
  String get id => title.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]'), '-');

  Color get tone => _kTones[title.hashCode.abs() % _kTones.length];

  Anime copyWith({
    String? genre,
    String? cover,
    String? url,
    double? progress,
    String? episodeLabel,
  }) =>
      Anime(
        title: title,
        genre: genre ?? this.genre,
        cover: cover ?? this.cover,
        url: url ?? this.url,
        progress: progress ?? this.progress,
        studio: studio,
        year: year,
        episodes: episodes,
        minutesPerEpisode: minutesPerEpisode,
        episodeLabel: episodeLabel ?? this.episodeLabel,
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
  });

  final String animeId;
  final String title;
  final String genre;
  final String studio;
  final int minutes;
  final DateTime watchedAt;
  final int episode;

  Map<String, dynamic> toJson() => {
        'animeId': animeId,
        'title': title,
        'genre': genre,
        'studio': studio,
        'minutes': minutes,
        'watchedAt': watchedAt.toIso8601String(),
        'episode': episode,
      };

  static WatchEntry fromJson(Map<String, dynamic> j) => WatchEntry(
        animeId: '${j['animeId']}',
        title: '${j['title']}',
        genre: '${j['genre']}',
        studio: '${j['studio']}',
        minutes: (j['minutes'] as num?)?.toInt() ?? 0,
        watchedAt: DateTime.tryParse('${j['watchedAt']}') ?? DateTime.now(),
        episode: (j['episode'] as num?)?.toInt() ?? 1,
      );
}

/// Perfil de un amigo/pareja con el que se calcula el "Match".
class FriendProfile {
  const FriendProfile({
    required this.code,
    required this.name,
    required this.avatarIndex,
    required this.pending,
    required this.watched,
  });

  final String code;
  final String name;
  final int avatarIndex;

  /// Títulos en su lista pendiente.
  final List<String> pending;

  /// Títulos ya vistos por él/ella.
  final List<String> watched;
}

/// Resultado del cruce entre dos listas pendientes.
class CatalogMatch {
  const CatalogMatch({
    required this.friend,
    required this.shared,
    required this.onlyMine,
    required this.onlyTheirs,
    required this.score,
  });

  final FriendProfile friend;
  final List<String> shared;
  final List<String> onlyMine;
  final List<String> onlyTheirs;

  /// 0..1 — proporción de solapamiento sobre la unión.
  final double score;

  int get percent => (score * 100).round();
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

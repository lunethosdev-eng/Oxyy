// OXYY — Metadatos de interfaz y cálculo de estadísticas.
// No contiene títulos, tendencias ni actividad precargada.
import 'package:flutter/cupertino.dart';

import 'asset_packs.dart';
import 'models.dart';

// Los avatares y banners se derivan del registro de packs por anime
// (`lib/data/asset_packs.dart`). Para agregar un anime nuevo basta con crear un
// `AssetPack` ahí: ninguna pantalla necesita cambios.
export 'asset_packs.dart' show kAvatars, kBanners, kAssetPacks, AssetPack;

const kGenres = [
  'Shonen',
  'Isekai',
  'Romance',
  'Mecha',
  'Terror',
  'Fantasía',
  'Comedia',
  'Deportes',
];

const kBadges = [
  AchievementBadge('Primer paso', '1 episodio', CupertinoIcons.play_fill, 1),
  AchievementBadge('Maratonista', '10 episodios', CupertinoIcons.flame_fill, 10),
  AchievementBadge('Otaku', '50 episodios', CupertinoIcons.star_fill, 50),
  AchievementBadge('Senpai', '100 episodios', CupertinoIcons.shield_fill, 100),
  AchievementBadge('Leyenda', '500 episodios', CupertinoIcons.bolt_fill, 500),
];

/// Calcula las estadísticas de visualización a partir del historial real.
WatchStats computeStats(List<WatchEntry> history) {
  if (history.isEmpty) return WatchStats.empty;

  var totalSeconds = 0;
  final genres = <String, int>{};
  final studios = <String, int>{};
  final perTitleMinutes = <String, int>{};
  final days = <String, int>{};
  final unique = <String>{};

  for (final e in history) {
    final seconds = e.watchedSeconds ?? (e.minutes * 60);
    totalSeconds += seconds;
    genres[e.genre] = (genres[e.genre] ?? 0) + seconds;
    studios[e.studio] = (studios[e.studio] ?? 0) + seconds;
    perTitleMinutes[e.title] = (perTitleMinutes[e.title] ?? 0) + seconds;
    unique.add(e.animeId);
    final key = '${e.watchedAt.year}-${e.watchedAt.month}-${e.watchedAt.day}';
    days[key] = (days[key] ?? 0) + seconds;
  }

  List<MapEntry<String, int>> sorted(Map<String, int> m) {
    final l = m.entries.toList()..sort((a, b) => b.value.compareTo(a.value));
    return l;
  }

  // Últimos 7 días, del más antiguo a hoy.
  final now = DateTime.now();
  final byDay = <int>[];
  for (var i = 6; i >= 0; i--) {
    final d = now.subtract(Duration(days: i));
    byDay.add(((days['${d.year}-${d.month}-${d.day}'] ?? 0) / 60).floor());
  }

  // Racha actual: días consecutivos con actividad terminando hoy o ayer.
  final activeDays = days.keys.toSet();
  var streak = 0;
  var cursor = DateTime(now.year, now.month, now.day);
  if (!activeDays.contains('${cursor.year}-${cursor.month}-${cursor.day}')) {
    cursor = cursor.subtract(const Duration(days: 1));
  }
  while (activeDays.contains('${cursor.year}-${cursor.month}-${cursor.day}')) {
    streak++;
    cursor = cursor.subtract(const Duration(days: 1));
  }

  // Racha más larga de todo el historial.
  final ordered = activeDays.map(DateTime.parse).toList()..sort();
  var longest = ordered.isEmpty ? 0 : 1;
  var run = 1;
  for (var i = 1; i < ordered.length; i++) {
    final diff = ordered[i].difference(ordered[i - 1]).inDays;
    if (diff == 1) {
      run++;
      if (run > longest) longest = run;
    } else if (diff > 1) {
      run = 1;
    }
  }

  final favoriteTitle = perTitleMinutes.entries
      .reduce((a, b) => a.value >= b.value ? a : b)
      .key;
  final genreEntries = sorted(genres);
  final busiest = days.entries.isEmpty
      ? null
      : days.entries.reduce((a, b) => a.value >= b.value ? a : b);

  return WatchStats(
    totalMinutes: totalSeconds ~/ 60,
    episodes: history.where((e) => e.completed).map((e) => '${e.animeId}::${e.episode}').toSet().length,
    uniqueTitles: unique.length,
    byGenre: genreEntries.map((e) => MapEntry(e.key, e.value ~/ 60)).toList(),
    byStudio: sorted(studios).map((e) => MapEntry(e.key, e.value ~/ 60)).toList(),
    byDay: byDay,
    streak: streak,
    longestStreak: longest,
    favoriteTitle: favoriteTitle,
    favoriteGenre: genreEntries.isEmpty ? '—' : genreEntries.first.key,
    busiestDay: busiest == null ? '—' : _prettyDate(DateTime.parse(busiest.key)),
  );
}

String _prettyDate(DateTime d) {
  const names = [
    'lunes',
    'martes',
    'miércoles',
    'jueves',
    'viernes',
    'sábado',
    'domingo',
  ];
  return names[(d.weekday - 1) % 7];
}

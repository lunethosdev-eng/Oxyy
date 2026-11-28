// OXYY — Datos de catálogo local (modo demo) y assets.
import 'package:flutter/cupertino.dart';

import 'models.dart';

/// Banners de perfil empaquetados como assets.
const kBanners = [
  'assets/banners/banner1.jpg',
  'assets/banners/banner2.jpg',
  'assets/banners/banner3.jpg',
  'assets/banners/banner4.jpg',
  'assets/banners/banner5.jpg',
  'assets/banners/banner6.jpg',
  'assets/banners/banner7.jpg',
  'assets/banners/banner8.jpg',
  'assets/banners/banner9.jpg',
];

/// Avatares empaquetados como assets.
const kAvatars = [
  'assets/avatars/avatar1.jpg',
  'assets/avatars/avatar2.jpg',
  'assets/avatars/avatar3.jpg',
  'assets/avatars/avatar4.jpg',
  'assets/avatars/avatar5.jpg',
  'assets/avatars/avatar6.jpg',
  'assets/avatars/avatar7.jpg',
];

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

const kTrending = [
  Anime(title: 'Sousou no Frieren', genre: 'Fantasía', studio: 'Madhouse', year: 2023, episodes: 28),
  Anime(title: 'Jujutsu Kaisen', genre: 'Acción', studio: 'MAPPA', year: 2020, episodes: 47),
  Anime(title: 'Solo Leveling', genre: 'Acción', studio: 'A-1 Pictures', year: 2024, episodes: 25),
  Anime(title: 'Kimetsu no Yaiba', genre: 'Shonen', studio: 'ufotable', year: 2019, episodes: 63),
  Anime(title: 'Chainsaw Man', genre: 'Horror', studio: 'MAPPA', year: 2022, episodes: 12),
  Anime(title: 'Dandadan', genre: 'Sobrenatural', studio: 'Science SARU', year: 2024, episodes: 12),
  Anime(title: 'Spy x Family', genre: 'Comedia', studio: 'Wit Studio', year: 2022, episodes: 37),
  Anime(title: 'Vinland Saga', genre: 'Histórico', studio: 'Wit Studio', year: 2019, episodes: 48),
];

const kContinue = [
  Anime(
    title: 'Jujutsu Kaisen',
    genre: 'T2 · Ep. 14',
    progress: 0.62,
    studio: 'MAPPA',
    episodeLabel: 'T2 · Ep. 14',
  ),
  Anime(
    title: 'Dandadan',
    genre: 'T1 · Ep. 7',
    progress: 0.25,
    studio: 'Science SARU',
    episodeLabel: 'T1 · Ep. 7',
  ),
  Anime(
    title: 'Vinland Saga',
    genre: 'T2 · Ep. 3',
    progress: 0.9,
    studio: 'Wit Studio',
    episodeLabel: 'T2 · Ep. 3',
  ),
];

const kBadges = [
  AchievementBadge('Primer paso', '1 episodio', CupertinoIcons.play_fill, 1),
  AchievementBadge('Maratonista', '10 episodios', CupertinoIcons.flame_fill, 10),
  AchievementBadge('Otaku', '50 episodios', CupertinoIcons.star_fill, 50),
  AchievementBadge('Senpai', '100 episodios', CupertinoIcons.shield_fill, 100),
  AchievementBadge('Leyenda', '500 episodios', CupertinoIcons.bolt_fill, 500),
];

/// Catálogo completo para búsquedas locales en modo demo.
const kCatalog = [...kTrending, ...kContinue];

/// Historial de ejemplo: hace que Estadísticas y Match tengan contenido real
/// desde el primer arranque, sin inventar cifras en tiempo de render.
List<WatchEntry> seedHistory() {
  final now = DateTime.now();
  final out = <WatchEntry>[];
  const plan = [
    ('Jujutsu Kaisen', 'Acción', 'MAPPA', 13, 24),
    ('Dandadan', 'Sobrenatural', 'Science SARU', 6, 24),
    ('Sousou no Frieren', 'Fantasía', 'Madhouse', 11, 24),
    ('Vinland Saga', 'Histórico', 'Wit Studio', 9, 25),
    ('Chainsaw Man', 'Horror', 'MAPPA', 5, 24),
    ('Kimetsu no Yaiba', 'Shonen', 'ufotable', 7, 24),
    ('Solo Leveling', 'Acción', 'A-1 Pictures', 4, 24),
    ('Spy x Family', 'Comedia', 'Wit Studio', 3, 24),
  ];
  var day = 0;
  for (final p in plan) {
    for (var e = 1; e <= p.$4; e++) {
      // Distribuye el historial en los últimos 40 días, con rachas.
      day = (day + (e % 3 == 0 ? 1 : 0)) % 40;
      out.add(WatchEntry(
        animeId: p.$1.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]'), '-'),
        title: p.$1,
        genre: p.$2,
        studio: p.$3,
        minutes: p.$5,
        episode: e,
        watchedAt: now.subtract(Duration(days: day, hours: e % 12)),
      ));
    }
  }
  return out;
}

/// Genera un perfil de amigo determinista a partir de un código de invitación.
/// Así el "Match" funciona sin backend: el mismo código siempre devuelve el
/// mismo amigo y la misma lista pendiente.
FriendProfile friendFromCode(String rawCode) {
  final code = rawCode.trim().toUpperCase();
  var h = 7;
  for (final c in code.codeUnits) {
    h = (h * 31 + c) & 0x7FFFFFFF;
  }
  const names = [
    'luna',
    'kai',
    'mika',
    'ren',
    'sora',
    'yui',
    'axel',
    'nina',
    'tofu',
    'hana',
  ];
  final name = names[h % names.length];
  final pool = <String>[
    for (final a in kCatalog) a.title,
    'Bleach',
    'One Piece',
    'Naruto',
    'Attack on Titan',
    'Mob Psycho 100',
    'Oshi no Ko',
    'Blue Lock',
    'Haikyuu!!',
    'Made in Abyss',
  ];
  final pending = <String>[];
  final watched = <String>[];
  for (var i = 0; i < pool.length; i++) {
    final v = (h >> (i % 16)) ^ (i * 2654435761);
    if (v % 3 == 0) {
      pending.add(pool[i]);
    } else if (v % 5 == 0) {
      watched.add(pool[i]);
    }
  }
  return FriendProfile(
    code: code,
    name: name,
    avatarIndex: h % kAvatars.length,
    pending: pending,
    watched: watched,
  );
}

/// Cruza la lista pendiente propia con la del amigo.
CatalogMatch computeMatch(FriendProfile friend, List<String> mine) {
  final a = mine.map((e) => e.toLowerCase()).toSet();
  final b = friend.pending.map((e) => e.toLowerCase()).toSet();
  final shared = a.intersection(b).toList()..sort();
  final onlyMine = a.difference(b).toList()..sort();
  final onlyTheirs = b.difference(a).toList()..sort();
  final union = a.union(b).length;
  return CatalogMatch(
    friend: friend,
    shared: shared,
    onlyMine: onlyMine,
    onlyTheirs: onlyTheirs,
    score: union == 0 ? 0 : shared.length / union,
  );
}

/// Calcula las estadísticas de visualización a partir del historial real.
WatchStats computeStats(List<WatchEntry> history) {
  if (history.isEmpty) return WatchStats.empty;

  var totalMinutes = 0;
  final genres = <String, int>{};
  final studios = <String, int>{};
  final perTitleMinutes = <String, int>{};
  final days = <String, int>{};
  final unique = <String>{};

  for (final e in history) {
    totalMinutes += e.minutes;
    genres[e.genre] = (genres[e.genre] ?? 0) + e.minutes;
    studios[e.studio] = (studios[e.studio] ?? 0) + e.minutes;
    perTitleMinutes[e.title] = (perTitleMinutes[e.title] ?? 0) + e.minutes;
    unique.add(e.animeId);
    final key = '${e.watchedAt.year}-${e.watchedAt.month}-${e.watchedAt.day}';
    days[key] = (days[key] ?? 0) + e.minutes;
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
    byDay.add(days['${d.year}-${d.month}-${d.day}'] ?? 0);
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
    totalMinutes: totalMinutes,
    episodes: history.length,
    uniqueTitles: unique.length,
    byGenre: genreEntries,
    byStudio: sorted(studios),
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

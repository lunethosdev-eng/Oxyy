// OXYY — pruebas de humo del dominio (sin red ni almacenamiento).
//
// Cubren las tres piezas nuevas: Match de catálogo, Estadísticas de
// visualización y la generación determinista de perfiles por código.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:oxyy/data/asset_packs.dart';
import 'package:oxyy/data/catalog.dart';
import 'package:oxyy/data/models.dart';

void main() {
  group('friendFromCode', () {
    test('es determinista para el mismo código', () {
      final a = friendFromCode('ABC123');
      final b = friendFromCode('ABC123');
      expect(a.name, b.name);
      expect(a.avatarIndex, b.avatarIndex);
      expect(a.pending, b.pending);
    });

    test('normaliza mayúsculas y espacios', () {
      expect(friendFromCode(' abc123 ').name, friendFromCode('ABC123').name);
    });

    test('códigos distintos producen perfiles distintos', () {
      final a = friendFromCode('AAAAAA');
      final b = friendFromCode('ZZZZZZ');
      expect(a.pending.join(',') == b.pending.join(','), isFalse);
    });
  });

  group('computeMatch', () {
    test('detecta títulos en común y calcula porcentaje', () {
      final friend = FriendProfile(
        code: 'TEST01',
        name: 'Ana',
        avatarIndex: 0,
        pending: const <String>['Naruto', 'Bleach', 'Monster'],
        watched: const <String>['Naruto'],
      );
      final match =
          computeMatch(friend, const <String>['Bleach', 'Monster', 'Gantz']);
      // La comparación normaliza a minúsculas.
      expect(match.shared, containsAll(<String>['bleach', 'monster']));
      expect(match.onlyMine, contains('gantz'));
      expect(match.onlyTheirs, contains('naruto'));
      expect(match.percent, greaterThan(0));
      expect(match.percent, lessThanOrEqualTo(100));
    });

    test('sin intersección el porcentaje es cero', () {
      final friend = FriendProfile(
        code: 'TEST02',
        name: 'Luis',
        avatarIndex: 1,
        pending: const <String>['A'],
        watched: const <String>[],
      );
      final match = computeMatch(friend, const <String>['B']);
      expect(match.shared, isEmpty);
      expect(match.percent, 0);
    });
  });

  group('computeStats', () {
    test('agrega minutos, episodios y rachas', () {
      final now = DateTime.now();
      final history = <WatchEntry>[
        WatchEntry(
          animeId: 'naruto',
          title: 'Naruto',
          genre: 'Acción',
          studio: 'Pierrot',
          minutes: 24,
          watchedAt: now,
          episode: 1,
        ),
        WatchEntry(
          animeId: 'naruto',
          title: 'Naruto',
          genre: 'Acción',
          studio: 'Pierrot',
          minutes: 24,
          watchedAt: now.subtract(const Duration(days: 1)),
          episode: 2,
        ),
        WatchEntry(
          animeId: 'monster',
          title: 'Monster',
          genre: 'Suspenso',
          studio: 'Madhouse',
          minutes: 30,
          watchedAt: now.subtract(const Duration(days: 1)),
          episode: 1,
        ),
      ];
      final s = computeStats(history);
      expect(s.totalMinutes, 78);
      expect(s.episodes, 3);
      expect(s.uniqueTitles, 2);
      expect(s.byGenre.first.key, 'Acción');
      expect(s.byGenre.first.value, 48);
      expect(s.byStudio.first.key, 'Pierrot');
      expect(s.byStudio.first.value, 48);
      expect(s.streak, greaterThanOrEqualTo(1));
      expect(s.hoursLabel, isNotEmpty);
    });

    test('historial vacío no rompe', () {
      final s = computeStats(const <WatchEntry>[]);
      expect(s.totalMinutes, 0);
      expect(s.episodes, 0);
      expect(s.favoriteGenre, isNotNull);
    });
  });

  test('el catálogo semilla es consistente', () {
    expect(kCatalog, isNotEmpty);
    expect(kBanners, isNotEmpty);
    expect(kAvatars, isNotEmpty);
    expect(kBadges, isNotEmpty);
    expect(seedHistory(), isNotEmpty);
  });

  group('packs de assets', () {
    test('kAvatars y kBanners se aplanan desde kAssetPacks', () {
      final avatars = <String>[
        for (final p in kAssetPacks) ...p.avatars,
      ];
      final banners = <String>[
        for (final p in kAssetPacks) ...p.banners,
      ];
      expect(kAvatars, avatars);
      expect(kBanners, banners);
    });

    test('cada asset registrado existe en disco', () {
      for (final pack in kAssetPacks) {
        expect(pack.id, isNotEmpty);
        expect(pack.anime, isNotEmpty);
        expect(pack.avatars, isNotEmpty);
        expect(pack.banners, isNotEmpty);
        for (final path in <String>[...pack.avatars, ...pack.banners]) {
          expect(File(path).existsSync(), isTrue, reason: 'falta $path');
        }
      }
    });

    test('los packs tienen ids únicos y no comparten rutas', () {
      final ids = kAssetPacks.map((p) => p.id).toList();
      expect(ids.toSet().length, ids.length);
      final all = <String>[
        for (final p in kAssetPacks) ...p.avatars,
        for (final p in kAssetPacks) ...p.banners,
      ];
      expect(all.toSet().length, all.length);
    });

    test('assetPackOf resuelve el anime de un avatar', () {
      final first = kAssetPacks.first;
      expect(assetPackOf(first.avatars.first)?.anime, first.anime);
      expect(assetPackOf('assets/nope.jpg'), isNull);
      expect(avatarPackLabel(0), first.anime);
    });
  });
}

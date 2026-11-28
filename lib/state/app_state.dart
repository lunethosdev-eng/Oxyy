// OXYY — Estado global persistido en shared_preferences.
import 'dart:convert';

import 'package:flutter/cupertino.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../data/catalog.dart';
import '../data/models.dart';

class AppState extends ChangeNotifier {
  SharedPreferences? _p;
  bool loaded = false;

  // Preferencias visuales.
  bool liquidEnabled = true;
  bool glassEnabled = true;
  bool reduceMotion = false;

  // Cuenta local.
  bool registered = false;
  String username = '';
  String nickname = '';
  String email = '';

  // Personalización.
  int bannerIndex = 0;
  int avatarIndex = 0;

  // Actividad.
  List<WatchEntry> history = [];
  List<String> watchlist = [];

  int get watched => history.length;

  WatchStats get stats => computeStats(history);

  Future<void> load() async {
    _p = await SharedPreferences.getInstance();
    liquidEnabled = _p!.getBool('liquid') ?? true;
    glassEnabled = _p!.getBool('glass') ?? true;
    reduceMotion = _p!.getBool('reduceMotion') ?? false;
    registered = _p!.getBool('registered') ?? false;
    username = _p!.getString('username') ?? '';
    nickname = _p!.getString('nickname') ?? '';
    email = _p!.getString('email') ?? '';
    bannerIndex = _p!.getInt('banner') ?? 0;
    avatarIndex = _p!.getInt('avatar') ?? 0;
    watchlist = _p!.getStringList('watchlist') ?? [];

    // Migración única: las versiones anteriores precargaban historial,
    // progreso, pendientes y amigos generados localmente. Ninguno procedía
    // de una reproducción o cuenta real, así que se eliminan al actualizar.
    const cleanupKey = 'oxyy_phase2_demo_data_cleaned';
    if (!(_p!.getBool(cleanupKey) ?? false)) {
      await _p!.remove('history');
      await _p!.remove('watched');
      await _p!.remove('friends');
      const seededTitles = <String>{
        'sousou no frieren',
        'jujutsu kaisen',
        'solo leveling',
        'kimetsu no yaiba',
        'chainsaw man',
        'dandadan',
      };
      watchlist = watchlist
          .where((title) => !seededTitles.contains(title.toLowerCase()))
          .toList(growable: true);
      await _p!.setStringList('watchlist', watchlist);
      await _p!.setBool(cleanupKey, true);
    }

    final rawHistory = _p!.getString('history');
    if (rawHistory != null && rawHistory.isNotEmpty) {
      try {
        history = (jsonDecode(rawHistory) as List)
            .map((e) => WatchEntry.fromJson(e as Map<String, dynamic>))
            .toList();
      } catch (_) {
        history = [];
      }
    }
    loaded = true;
    notifyListeners();
  }

  // ── Preferencias ──────────────────────────────────────────────────────────
  Future<void> setLiquid(bool v) async {
    liquidEnabled = v;
    notifyListeners();
    await _p?.setBool('liquid', v);
  }

  Future<void> setGlass(bool v) async {
    glassEnabled = v;
    notifyListeners();
    await _p?.setBool('glass', v);
  }

  Future<void> setReduceMotion(bool v) async {
    reduceMotion = v;
    notifyListeners();
    await _p?.setBool('reduceMotion', v);
  }

  // ── Cuenta ────────────────────────────────────────────────────────────────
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

  Future<void> setAvatar(int i) async {
    avatarIndex = i % kAvatars.length;
    notifyListeners();
    await _p?.setInt('avatar', avatarIndex);
  }

  String get avatarAsset => kAvatars[avatarIndex % kAvatars.length];
  String get bannerAsset => kBanners[bannerIndex % kBanners.length];

  String get displayName => nickname.isNotEmpty ? nickname : username;

  // ── Actividad ─────────────────────────────────────────────────────────────
  /// Registra un episodio únicamente cuando el reproductor confirme que
  /// terminó. No se incrementan contadores sin una entrada verificable.
  Future<void> recordWatchedEpisode({
    required Anime anime,
    required int episode,
    required Duration watchedDuration,
  }) async {
    final minutes = watchedDuration.inMinutes;
    if (episode < 1 || minutes < 1) return;
    history = [
      ...history,
      WatchEntry(
        animeId: anime.id,
        title: anime.title,
        genre: anime.genre.isEmpty ? 'General' : anime.genre,
        studio: anime.studio.isEmpty ? 'Independiente' : anime.studio,
        minutes: minutes,
        episode: episode,
        watchedAt: DateTime.now(),
      ),
    ];
    notifyListeners();
    await _persistHistory();
  }

  Future<void> _persistHistory() async {
    await _p?.setString(
      'history',
      jsonEncode(history.map((e) => e.toJson()).toList()),
    );
  }

  Future<void> clearHistory() async {
    history = [];
    notifyListeners();
    await _persistHistory();
  }

  bool isPending(String title) =>
      watchlist.any((e) => e.toLowerCase() == title.toLowerCase());

  Future<void> toggleWatchlist(String title) async {
    final lower = title.toLowerCase();
    if (watchlist.any((e) => e.toLowerCase() == lower)) {
      watchlist = watchlist.where((e) => e.toLowerCase() != lower).toList();
    } else {
      watchlist = [...watchlist, title];
    }
    notifyListeners();
    await _p?.setStringList('watchlist', watchlist);
  }


  Future<void> logout() async {
    for (final k in [
      'registered',
      'username',
      'nickname',
      'email',
      'banner',
      'avatar',
      'history',
      'watchlist',
    ]) {
      await _p?.remove(k);
    }
    registered = false;
    username = nickname = email = '';
    bannerIndex = 0;
    avatarIndex = 0;
    history = [];
    watchlist = [];
    notifyListeners();
  }
}

class AppScope extends InheritedNotifier<AppState> {
  const AppScope({super.key, required AppState state, required super.child})
      : super(notifier: state);

  static AppState of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<AppScope>()!.notifier!;
}

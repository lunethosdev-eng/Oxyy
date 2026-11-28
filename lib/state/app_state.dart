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
  int watched = 0;
  List<WatchEntry> history = [];
  List<String> watchlist = [];
  List<String> friendCodes = [];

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
    watched = _p!.getInt('watched') ?? 0;
    watchlist = _p!.getStringList('watchlist') ?? [];
    friendCodes = _p!.getStringList('friends') ?? [];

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
    if (history.isEmpty) {
      // Primer arranque: historial de ejemplo para que las estadísticas tengan
      // sustancia. Se puede vaciar desde Perfil → Ajustes.
      history = seedHistory();
      watched = history.length;
      await _persistHistory();
    }
    if (watchlist.isEmpty) {
      watchlist = kCatalog.take(6).map((a) => a.title).toList();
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
  Future<void> addWatched([Anime? anime]) async {
    watched++;
    if (anime != null) {
      history = [
        ...history,
        WatchEntry(
          animeId: anime.id,
          title: anime.title,
          genre: anime.genre.isEmpty ? 'General' : anime.genre,
          studio: anime.studio.isEmpty ? 'Independiente' : anime.studio,
          minutes: anime.minutesPerEpisode,
          episode: anime.episodes,
          watchedAt: DateTime.now(),
        ),
      ];
    }
    notifyListeners();
    await _p?.setInt('watched', watched);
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
    watched = 0;
    notifyListeners();
    await _p?.setInt('watched', 0);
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

  // ── Amigos / Match ────────────────────────────────────────────────────────
  List<FriendProfile> get friends =>
      friendCodes.map(friendFromCode).toList(growable: false);

  Future<void> addFriend(String code) async {
    final c = code.trim().toUpperCase();
    if (c.isEmpty || friendCodes.contains(c)) return;
    friendCodes = [...friendCodes, c];
    notifyListeners();
    await _p?.setStringList('friends', friendCodes);
  }

  Future<void> removeFriend(String code) async {
    friendCodes = friendCodes.where((e) => e != code).toList();
    notifyListeners();
    await _p?.setStringList('friends', friendCodes);
  }

  CatalogMatch matchWith(FriendProfile f) => computeMatch(f, watchlist);

  /// Mejor match entre los amigos guardados (para la fila automática del home).
  CatalogMatch? get bestMatch {
    if (friendCodes.isEmpty) return null;
    final all = friends.map((f) => computeMatch(f, watchlist)).toList()
      ..sort((a, b) => b.score.compareTo(a.score));
    return all.first;
  }

  /// Código propio para que otros se vinculen.
  String get myCode {
    final seed = '${username.isEmpty ? 'oxyy' : username}:$nickname';
    var h = 17;
    for (final c in seed.codeUnits) {
      h = (h * 33 + c) & 0x7FFFFFFF;
    }
    const alphabet = 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';
    final buf = StringBuffer();
    for (var i = 0; i < 6; i++) {
      buf.write(alphabet[(h >> (i * 5)) % alphabet.length]);
    }
    return buf.toString();
  }

  Future<void> logout() async {
    for (final k in [
      'registered',
      'username',
      'nickname',
      'email',
      'banner',
      'avatar',
      'watched',
      'history',
      'watchlist',
      'friends',
    ]) {
      await _p?.remove(k);
    }
    registered = false;
    username = nickname = email = '';
    bannerIndex = 0;
    avatarIndex = 0;
    watched = 0;
    history = [];
    watchlist = [];
    friendCodes = [];
    notifyListeners();
  }
}

class AppScope extends InheritedNotifier<AppState> {
  const AppScope({super.key, required AppState state, required super.child})
      : super(notifier: state);

  static AppState of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<AppScope>()!.notifier!;
}

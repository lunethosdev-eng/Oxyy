// OXYY — estado de app + autenticación y sincronización remota.
import 'dart:async';

import 'package:flutter/cupertino.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../data/catalog.dart';
import '../data/models.dart';
import '../engine/oxyy_backend.dart';

class AppState extends ChangeNotifier {
  SharedPreferences? _p;
  bool loaded = false;
  bool syncing = false;
  bool passwordRecoveryRequired = false;
  StreamSubscription<AuthState>? _authSubscription;
  RealtimeChannel? _presenceChannel;
  Set<String> onlineUserIds = {};
  String? backendError;

  bool liquidEnabled = true;
  bool glassEnabled = true;
  bool reduceMotion = false;

  bool registered = false;
  String username = '';
  String nickname = '';
  String email = '';
  String? avatarUrl;
  String? bannerUrl;
  String? get currentUserId => OxyyBackend.userId;

  int bannerIndex = 0;
  int avatarIndex = 0;
  List<WatchEntry> history = [];
  List<String> watchlist = [];
  Set<String> favorites = {};
  List<Map<String, dynamic>> friends = [];
  List<Map<String, dynamic>> incomingRequests = [];

  int get watched => history.length;
  WatchStats get stats => computeStats(history);

  Future<void> load() async {
    _authSubscription ??= OxyyBackend.client.auth.onAuthStateChange.listen((event) async {
      if (event.event == AuthChangeEvent.passwordRecovery) {
        passwordRecoveryRequired = true;
        notifyListeners();
      }
      if (event.event == AuthChangeEvent.signedIn && event.session?.user != null) {
        registered = true;
        _startPresence();
        await _loadRemoteAccount();
      } else if (event.event == AuthChangeEvent.signedOut) {
        _stopPresence();
        registered = false;
        username = nickname = email = '';
        avatarUrl = bannerUrl = null;
        history = []; watchlist = []; favorites = {}; friends = []; incomingRequests = [];
        notifyListeners();
      }
    });
    _p = await SharedPreferences.getInstance();
    liquidEnabled = _p!.getBool('liquid') ?? true;
    glassEnabled = _p!.getBool('glass') ?? true;
    reduceMotion = _p!.getBool('reduceMotion') ?? false;
    bannerIndex = _p!.getInt('banner') ?? 0;
    avatarIndex = _p!.getInt('avatar') ?? 0;
    // Las credenciales y el estado de sesión nunca se guardan en preferencias.
    registered = OxyyBackend.user != null;
    if (registered) {
      _startPresence();
      await _loadRemoteAccount();
    } else {
      username = nickname = email = '';
      avatarUrl = bannerUrl = null;
      watchlist = [];
      favorites = {};
      history = [];
    }
    loaded = true;
    notifyListeners();
  }

  void _startPresence() {
    if (_presenceChannel != null || currentUserId == null) return;
    final channel = OxyyBackend.client.channel('oxyy:online')
      .onPresenceSync((_) {
        final ids = <String>{};
        for (final entries in channel.presenceState().values) {
          for (final item in entries) {
            try {
              final dynamic presence = item;
              final payload = presence.payload;
              if (payload is Map && payload['user_id'] != null) ids.add(payload['user_id'].toString());
            } catch (_) {}
          }
        }
        onlineUserIds = ids;
        notifyListeners();
      })
      .subscribe((status, error) async {
        if (status == RealtimeSubscribeStatus.subscribed) {
          await channel.track({
            'user_id': currentUserId,
            'username': username.isNotEmpty ? username : (OxyyBackend.user?.userMetadata?['oxyy_username'] ?? OxyyBackend.user?.email?.split('@').first ?? 'usuario'),
            'online_at': DateTime.now().toUtc().toIso8601String(),
          });
        }
      });
    _presenceChannel = channel;
  }

  void _stopPresence() {
    final channel = _presenceChannel;
    _presenceChannel = null;
    onlineUserIds = {};
    if (channel != null) OxyyBackend.client.removeChannel(channel);
  }

  Future<void> _loadRemoteAccount() async {
    final user = OxyyBackend.user;
    if (user == null) return;
    syncing = true;
    notifyListeners();
    try {
      final db = OxyyBackend.client;
      final profile = await db.from('oxyy_profiles').select().eq('id', user.id).maybeSingle();
      username = (profile?['username'] ?? user.userMetadata?['oxyy_username'] ?? user.email?.split('@').first ?? '').toString();
      nickname = (profile?['display_name'] ?? user.userMetadata?['oxyy_display_name'] ?? username).toString();
      email = user.email ?? '';
      avatarUrl = profile?['avatar_url']?.toString();
      bannerUrl = profile?['banner_url']?.toString();
      if (profile == null) {
        await db.from('oxyy_profiles').upsert({'id': user.id, 'username': username, 'display_name': nickname});
      }
      final favRows = await db.from('oxyy_favorites').select('anime_id').eq('user_id', user.id);
      favorites = favRows.map((e) => e['anime_id'].toString()).toSet();
      final listRows = await db.from('oxyy_watchlist').select('title').eq('user_id', user.id).order('created_at');
      watchlist = listRows.map((e) => e['title'].toString()).toList();
      final historyRows = await db.from('oxyy_watch_history').select().eq('user_id', user.id).order('watched_at', ascending: false).limit(500);
      history = historyRows.map((e) => WatchEntry(
        animeId: e['anime_id'].toString(), title: e['title'].toString(), genre: 'General', studio: '',
        minutes: (e['watched_minutes'] as num?)?.toInt() ?? 0,
        episode: (e['episode_number'] as num?)?.toInt() ?? 1,
        watchedAt: DateTime.tryParse(e['watched_at'].toString()) ?? DateTime.fromMillisecondsSinceEpoch(0),
      )).toList();
      await refreshSocial();
      backendError = null;
    } catch (e) {
      backendError = _friendlyError(e);
    } finally {
      syncing = false;
      notifyListeners();
    }
  }

  String _friendlyError(Object e) => e is AuthException || e is PostgrestException ? e.toString() : 'No se pudo sincronizar con Supabase: $e';

  Future<void> setLiquid(bool v) async { liquidEnabled = v; notifyListeners(); await _p?.setBool('liquid', v); }
  Future<void> setGlass(bool v) async { glassEnabled = v; notifyListeners(); await _p?.setBool('glass', v); }
  Future<void> setReduceMotion(bool v) async { reduceMotion = v; notifyListeners(); await _p?.setBool('reduceMotion', v); }

  Future<void> register({required String username, required String nickname, required String email, required String password}) async {
    final normalized = username.trim().toLowerCase();
    final response = await OxyyBackend.client.auth.signUp(
      email: email.trim(), password: password,
      data: {'oxyy_username': normalized, 'oxyy_display_name': nickname.trim()},
    );
    if (response.session == null) {
      throw const AuthException('Revisa tu correo para confirmar la cuenta y después inicia sesión.');
    }
    await _ensureOwnProfile(normalized, nickname.trim());
    registered = true;
    await _loadRemoteAccount();
  }

  Future<void> signInWithProvider(OAuthProvider provider) async {
    await OxyyBackend.client.auth.signInWithOAuth(
      provider,
      redirectTo: 'io.supabase.oxyy://login-callback/',
    );
  }

  Future<void> sendPasswordRecovery(String targetEmail) async {
    await OxyyBackend.client.auth.resetPasswordForEmail(
      targetEmail.trim(),
      redirectTo: 'io.supabase.oxyy://reset-callback/',
    );
  }

  Future<void> updatePassword(String newPassword) async {
    if (newPassword.length < 8) throw const AuthException('La contraseña debe tener al menos 8 caracteres.');
    await OxyyBackend.client.auth.updateUser(UserAttributes(password: newPassword));
    passwordRecoveryRequired = false;
    notifyListeners();
  }

  Future<void> signIn({required String email, required String password}) async {
    await OxyyBackend.client.auth.signInWithPassword(email: email.trim(), password: password);
    final user = OxyyBackend.user!;
    final profile = await OxyyBackend.client.from('oxyy_profiles').select('username,display_name').eq('id', user.id).maybeSingle();
    final fallback = user.email?.split('@').first ?? 'usuario';
    await _ensureOwnProfile((profile?['username'] ?? fallback).toString(), (profile?['display_name'] ?? fallback).toString());
    registered = true;
    await _loadRemoteAccount();
  }

  Future<void> _ensureOwnProfile(String userName, String displayName) async {
    final user = OxyyBackend.user!;
    await OxyyBackend.client.from('oxyy_profiles').upsert({
      'id': user.id, 'username': userName.toLowerCase(), 'display_name': displayName,
    }, onConflict: 'id');
  }

  Future<void> updateProfile({String? displayName, String? username}) async {
    final id = currentUserId;
    if (id == null) return;
    final values = <String, dynamic>{'updated_at': DateTime.now().toUtc().toIso8601String()};
    if (displayName != null) values['display_name'] = displayName.trim();
    if (username != null) values['username'] = username.trim().toLowerCase();
    await OxyyBackend.client.from('oxyy_profiles').update(values).eq('id', id);
    if (displayName != null) nickname = displayName.trim();
    if (username != null) this.username = username.trim().toLowerCase();
    notifyListeners();
  }

  Future<void> cycleBanner() async {
    bannerIndex = (bannerIndex + 1) % kBanners.length;
    notifyListeners(); await _p?.setInt('banner', bannerIndex);
  }
  Future<void> setAvatar(int i) async { avatarIndex = i % kAvatars.length; notifyListeners(); await _p?.setInt('avatar', avatarIndex); }
  String get avatarAsset => kAvatars[avatarIndex % kAvatars.length];
  String get bannerAsset => kBanners[bannerIndex % kBanners.length];
  String get displayName => nickname.isNotEmpty ? nickname : username;

  Future<void> toggleFavorite(Anime anime) async {
    final id = currentUserId;
    if (id == null) throw AuthException('Inicia sesión para guardar favoritos.');
    if (favorites.contains(anime.id)) {
      await OxyyBackend.client.from('oxyy_favorites').delete().eq('user_id', id).eq('anime_id', anime.id);
      favorites.remove(anime.id);
    } else {
      await OxyyBackend.client.from('oxyy_favorites').insert({'user_id': id, 'anime_id': anime.id, 'title': anime.title, 'poster_url': anime.cover, 'anime_url': anime.url});
      favorites.add(anime.id);
    }
    notifyListeners();
  }

  Future<void> recordWatchedEpisode({required Anime anime, required int episode, required Duration watchedDuration}) async {
    final minutes = watchedDuration.inMinutes;
    if (episode < 1 || minutes < 1) return;
    final id = currentUserId;
    if (id == null) return;
    final now = DateTime.now();
    await OxyyBackend.client.from('oxyy_watch_history').insert({
      'user_id': id, 'anime_id': anime.id, 'title': anime.title,
      'episode_number': episode, 'watched_minutes': minutes, 'watched_at': now.toUtc().toIso8601String(),
      'completed': true,
    });
    history = [WatchEntry(animeId: anime.id, title: anime.title, genre: anime.genre, studio: anime.studio, minutes: minutes, episode: episode, watchedAt: now), ...history];
    notifyListeners();
  }

  Future<void> clearHistory() async {
    final id = currentUserId;
    if (id != null) await OxyyBackend.client.from('oxyy_watch_history').delete().eq('user_id', id);
    history = []; notifyListeners();
  }
  bool isPending(String title) => watchlist.any((e) => e.toLowerCase() == title.toLowerCase());
  Future<void> toggleWatchlist(String title, {String? animeId, String? posterUrl, String? animeUrl}) async {
    final id = currentUserId;
    if (id == null) throw AuthException('Inicia sesión para guardar tu lista.');
    final key = animeId ?? title.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]'), '-');
    final existing = watchlist.any((e) => e.toLowerCase() == title.toLowerCase());
    if (existing) {
      await OxyyBackend.client.from('oxyy_watchlist').delete().eq('user_id', id).eq('title', title);
      watchlist.removeWhere((e) => e.toLowerCase() == title.toLowerCase());
    } else {
      await OxyyBackend.client.from('oxyy_watchlist').insert({'user_id': id, 'anime_id': key, 'title': title, 'poster_url': posterUrl, 'anime_url': animeUrl});
      watchlist.add(title);
    }
    notifyListeners();
  }

  Future<List<Map<String, dynamic>>> searchUsers(String query) async {
    if (currentUserId == null) return [];
    final q = query.trim().replaceAll(',', '');
    if (q.length < 2) return [];
    return await OxyyBackend.client.from('oxyy_profiles').select('id,username,display_name,avatar_url,banner_url').ilike('username', '%$q%').neq('id', currentUserId!).limit(20);
  }
  Future<void> sendFriendRequest(String targetId) async {
    final id = currentUserId; if (id == null || id == targetId) return;
    await OxyyBackend.client.from('oxyy_friend_requests').insert({'from_user_id': id, 'to_user_id': targetId});
    await refreshSocial();
  }
  Future<void> respondFriendRequest(String requestId, bool accept) async {
    await OxyyBackend.client.from('oxyy_friend_requests').update({'status': accept ? 'accepted' : 'rejected'}).eq('id', requestId);
    await refreshSocial();
  }
  Future<void> refreshSocial() async {
    final id = currentUserId; if (id == null) return;
    final db = OxyyBackend.client;
    final requests = await db.from('oxyy_friend_requests').select('id,from_user_id,created_at').eq('to_user_id', id).eq('status', 'pending').order('created_at', ascending: false);
    incomingRequests = List<Map<String, dynamic>>.from(requests);
    if (incomingRequests.isNotEmpty) {
      final senderIds = incomingRequests.map((e) => e['from_user_id'].toString()).toList();
      final senders = await db.from('oxyy_profiles').select('id,username,display_name,avatar_url').inFilter('id', senderIds);
      final byId = {for (final row in senders) row['id'].toString(): row};
      incomingRequests = incomingRequests.map((r) => {...r, 'sender': byId[r['from_user_id'].toString()]}).toList();
    }
    final links = await db.from('oxyy_friendships').select('user_low_id,user_high_id').or('user_low_id.eq.$id,user_high_id.eq.$id');
    final friendIds = links.map<String>((e) => e['user_low_id'] == id ? e['user_high_id'].toString() : e['user_low_id'].toString()).toList();
    if (friendIds.isEmpty) { friends = []; notifyListeners(); return; }
    final profiles = await db.from('oxyy_profiles').select('id,username,display_name,avatar_url').inFilter('id', friendIds);
    friends = List<Map<String, dynamic>>.from(profiles);
    notifyListeners();
  }

  Future<void> logout() async {
    await OxyyBackend.client.auth.signOut();
    registered = false; username = nickname = email = ''; avatarUrl = bannerUrl = null;
    history = []; watchlist = []; favorites = {}; friends = []; incomingRequests = [];
    notifyListeners();
  }

  @override
  void dispose() {
    _authSubscription?.cancel();
    _stopPresence();
    super.dispose();
  }
}

class AppScope extends InheritedNotifier<AppState> {
  const AppScope({super.key, required AppState state, required super.child}) : super(notifier: state);
  static AppState of(BuildContext context) => context.dependOnInheritedWidgetOfExactType<AppScope>()!.notifier!;
}

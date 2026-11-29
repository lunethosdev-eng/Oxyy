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
  final Map<String, Map<String, dynamic>> playbackProgress = {};
  int get totalPlaybackMinutes => history.fold<int>(0, (sum, e) => sum + e.minutes);
  String _progressKey(String animeId, int episode) => '$animeId::$episode';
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
        history = []; playbackProgress.clear(); watchlist = []; favorites = {}; friends = []; incomingRequests = [];
        notifyListeners();
      }
    });
    _p = await SharedPreferences.getInstance();
    liquidEnabled = _p!.getBool('liquid') ?? true;
    glassEnabled = liquidEnabled;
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
      playbackProgress.clear();
    }
    loaded = true;
    notifyListeners();
  }

  void _startPresence() {
    if (_presenceChannel != null || currentUserId == null) return;

    // Declare the channel before registering callbacks that capture it.
    late final RealtimeChannel channel;
    channel = OxyyBackend.client.channel('oxyy:online')
      .onPresenceSync((_) {
        final ids = <String>{};

        // supabase_flutter 2.x returns a List<SinglePresenceState>,
        // not a Map, from presenceState().
        for (final clientState in channel.presenceState()) {
          for (final presence in clientState.presences) {
            final dynamic payload = presence.payload;
            if (payload is Map && payload['user_id'] != null) {
              ids.add(payload['user_id'].toString());
            }
          }
        }

        onlineUserIds = ids;
        notifyListeners();
      })
      .subscribe((status, error) async {
        if (status == RealtimeSubscribeStatus.subscribed) {
          await channel.track({
            'user_id': currentUserId,
            'username': username.isNotEmpty
                ? username
                : (OxyyBackend.user?.userMetadata?['oxyy_username'] ??
                    OxyyBackend.user?.email?.split('@').first ??
                    'usuario'),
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
      final remoteAvatarIndex = avatarUrl == null ? -1 : kAvatars.indexOf(avatarUrl!);
      final remoteBannerIndex = bannerUrl == null ? -1 : kBanners.indexOf(bannerUrl!);
      if (remoteAvatarIndex >= 0) { avatarIndex = remoteAvatarIndex; await _p?.setInt('avatar', avatarIndex); }
      if (remoteBannerIndex >= 0) { bannerIndex = remoteBannerIndex; await _p?.setInt('banner', bannerIndex); }
      if (profile == null) {
        await db.from('oxyy_profiles').upsert({'id': user.id, 'username': username, 'display_name': nickname});
      }
      // Si el perfil aún no tiene imágenes, sincroniza la selección local del onboarding.
      final profileImages = <String, dynamic>{};
      if (avatarUrl == null || avatarUrl!.isEmpty) profileImages['avatar_url'] = avatarAsset;
      if (bannerUrl == null || bannerUrl!.isEmpty) profileImages['banner_url'] = bannerAsset;
      if (profileImages.isNotEmpty) {
        await db.from('oxyy_profiles').update(profileImages).eq('id', user.id);
        if (profileImages.containsKey('avatar_url')) avatarUrl = profileImages['avatar_url']?.toString();
        if (profileImages.containsKey('banner_url')) bannerUrl = profileImages['banner_url']?.toString();
      }
      final favRows = await db.from('oxyy_favorites').select('anime_id').eq('user_id', user.id);
      favorites = favRows.map((e) => e['anime_id'].toString()).toSet();
      final listRows = await db.from('oxyy_watchlist').select('title').eq('user_id', user.id).order('created_at');
      watchlist = listRows.map((e) => e['title'].toString()).toList();
      final historyRows = await db.from('oxyy_watch_history').select().eq('user_id', user.id).order('watched_at', ascending: false).limit(500);
      final sessionRows = await db.from('oxyy_playback_sessions').select().eq('user_id', user.id).order('updated_at', ascending: false).limit(500);
      final progressRows = await db.from('oxyy_playback_progress').select().eq('user_id', user.id);
      playbackProgress.clear();
      for (final row in progressRows) { playbackProgress[_progressKey(row['anime_id'].toString(), (row['episode_number'] as num).toInt())] = Map<String, dynamic>.from(row); }
      history = [...historyRows.map((e) => WatchEntry(
        animeId: e['anime_id'].toString(), title: e['title'].toString(), genre: 'General', studio: '',
        minutes: (e['watched_minutes'] as num?)?.toInt() ?? 0,
        episode: (e['episode_number'] as num?)?.toInt() ?? 1,
        completed: e['completed'] == true,
        watchedAt: DateTime.tryParse(e['watched_at'].toString()) ?? DateTime.fromMillisecondsSinceEpoch(0),
      )), ...sessionRows.map((e) => WatchEntry(
        animeId: e['anime_id'].toString(), title: e['title'].toString(), genre: 'General', studio: '',
        minutes: ((e['watched_seconds'] as num?)?.toInt() ?? 0) ~/ 60,
        watchedSeconds: (e['watched_seconds'] as num?)?.toInt() ?? 0,
        sessionId: e['session_id']?.toString(),
        completed: e['completed'] == true,
        episode: (e['episode_number'] as num?)?.toInt() ?? 1,
        watchedAt: DateTime.tryParse((e['updated_at'] ?? e['started_at']).toString()) ?? DateTime.fromMillisecondsSinceEpoch(0),
      ))].where((e) => (e.watchedSeconds ?? (e.minutes * 60)) > 0).toList()..sort((a,b) => b.watchedAt.compareTo(a.watchedAt));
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

  Future<void> setLiquid(bool v) async { liquidEnabled = v; glassEnabled = v; notifyListeners(); await _p?.setBool('liquid', v); await _p?.setBool('glass', v); }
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
    await OxyyBackend.client.from('oxyy_profiles').update({'avatar_url': avatarUrl ?? avatarAsset, 'banner_url': bannerUrl ?? bannerAsset}).eq('id', response.user!.id);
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
    bannerUrl = null;
    notifyListeners();
    await _p?.setInt('banner', bannerIndex);
    final id = currentUserId;
    if (id != null) await OxyyBackend.client.from('oxyy_profiles').update({'banner_url': kBanners[bannerIndex]}).eq('id', id);
  }
  Future<void> setBanner(int i) async {
    bannerIndex = i % kBanners.length; bannerUrl = kBanners[bannerIndex]; notifyListeners();
    await _p?.setInt('banner', bannerIndex);
    final id = currentUserId; if (id != null) await OxyyBackend.client.from('oxyy_profiles').update({'banner_url': bannerUrl}).eq('id', id);
  }
  Future<void> setAvatar(int i) async {
    avatarIndex = i % kAvatars.length; avatarUrl = kAvatars[avatarIndex]; notifyListeners();
    await _p?.setInt('avatar', avatarIndex);
    final id = currentUserId; if (id != null) await OxyyBackend.client.from('oxyy_profiles').update({'avatar_url': avatarUrl}).eq('id', id);
  }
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

  Duration watchedDuration(String animeId, int episode) {
    final row = playbackProgress[_progressKey(animeId, episode)];
    return Duration(seconds: (row?['watched_seconds'] as num?)?.toInt() ?? 0);
  }

  Duration resumePosition(String animeId, int episode) {
    final row = playbackProgress[_progressKey(animeId, episode)];
    final position = (row?['position_ms'] as num?)?.toInt() ?? 0;
    final duration = (row?['duration_ms'] as num?)?.toInt() ?? 0;
    if (position <= 0 || (duration > 0 && position >= duration - 15000) || row?['completed'] == true) return Duration.zero;
    return Duration(milliseconds: position);
  }

  Future<void> savePlayback({
    required String sessionId, required Anime anime, required int episode,
    required Duration position, required Duration duration,
    required Duration watchedDelta, required bool completed, String? animeIdOverride,
  }) async {
    final id = currentUserId;
    if (id == null || episode < 1) return;
    final deltaSeconds = watchedDelta.inSeconds;
    if (deltaSeconds <= 0 && !completed) return;
    final animeId = (animeIdOverride == null || animeIdOverride.isEmpty) ? anime.id : animeIdOverride;
    final now = DateTime.now().toUtc().toIso8601String();
    final progressKey = _progressKey(animeId, episode);
    final previous = playbackProgress[progressKey];
    final totalSeconds = ((previous?['watched_seconds'] as num?)?.toInt() ?? 0) + deltaSeconds;
    final isEpisodeCompleted = completed || previous?['completed'] == true;
    final progressRow = <String, dynamic>{
      'user_id': id, 'anime_id': animeId, 'title': anime.title,
      'episode_number': episode, 'position_ms': position.inMilliseconds,
      'duration_ms': duration.inMilliseconds, 'watched_seconds': totalSeconds,
      'completed': isEpisodeCompleted, 'updated_at': now,
    };
    await OxyyBackend.client.from('oxyy_playback_progress').upsert(progressRow, onConflict: 'user_id,anime_id,episode_number');
    playbackProgress[progressKey] = progressRow;
    final priorSession = await OxyyBackend.client.from('oxyy_playback_sessions').select('watched_seconds,completed').eq('user_id', id).eq('session_id', sessionId).maybeSingle();
    final sessionSeconds = ((priorSession?['watched_seconds'] as num?)?.toInt() ?? 0) + deltaSeconds;
    final sessionRow = <String, dynamic>{
      'user_id': id, 'session_id': sessionId, 'anime_id': animeId,
      'title': anime.title, 'episode_number': episode, 'watched_seconds': sessionSeconds,
      'position_ms': position.inMilliseconds, 'duration_ms': duration.inMilliseconds,
      'completed': completed || priorSession?['completed'] == true, 'updated_at': now,
    };
    await OxyyBackend.client.from('oxyy_playback_sessions').upsert(sessionRow, onConflict: 'user_id,session_id');

    history.removeWhere((e) => e.sessionId == sessionId);
    if (sessionSeconds >= 5) {
      history = [WatchEntry(animeId: animeId, title: anime.title, genre: anime.genre, studio: anime.studio,
        minutes: sessionSeconds ~/ 60, watchedSeconds: sessionSeconds, episode: episode, sessionId: sessionId, completed: completed || priorSession?['completed'] == true, watchedAt: DateTime.now()), ...history];
    }
    notifyListeners();
  }

  Future<void> clearHistory() async {
    final id = currentUserId;
    if (id != null) {
      await OxyyBackend.client.from('oxyy_watch_history').delete().eq('user_id', id);
      await OxyyBackend.client.from('oxyy_playback_sessions').delete().eq('user_id', id);
      await OxyyBackend.client.from('oxyy_playback_progress').delete().eq('user_id', id);
    }
    history = []; playbackProgress.clear(); notifyListeners();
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
    history = []; playbackProgress.clear(); watchlist = []; favorites = {}; friends = []; incomingRequests = [];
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

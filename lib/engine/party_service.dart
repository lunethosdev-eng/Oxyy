import 'package:supabase_flutter/supabase_flutter.dart';

import 'oxyy_backend.dart';

class PartyService {
  PartyService._();
  static final PartyService instance = PartyService._();

  SupabaseClient get _db => OxyyBackend.client;

  Future<Map<String, dynamic>> createRoom({required String title, String? animeId, String? posterUrl, int episode = 1}) async {
    final result = await _db.rpc('oxyy_create_party_room', params: {
      'p_title': title.trim(),
      'p_anime_id': animeId,
      'p_poster_url': posterUrl,
      'p_episode_number': episode,
    });
    return Map<String, dynamic>.from(result as Map);
  }

  Future<Map<String, dynamic>> joinRoom(String code) async {
    final result = await _db.rpc('oxyy_join_party_room', params: {'p_invite_code': code.trim().toUpperCase()});
    return Map<String, dynamic>.from(result as Map);
  }

  Future<Map<String, dynamic>> loadRoom(String id) async {
    final row = await _db.from('oxyy_party_rooms').select().eq('id', id).single();
    return Map<String, dynamic>.from(row);
  }

  Future<List<Map<String, dynamic>>> loadParticipants(String roomId) async {
    final rows = await _db.from('oxyy_party_participants').select('user_id,joined_at,last_seen_at').eq('room_id', roomId).order('joined_at');
    final participants = List<Map<String, dynamic>>.from(rows);
    if (participants.isEmpty) return participants;
    final ids = participants.map((e) => e['user_id'].toString()).toList();
    final profiles = await _db.from('oxyy_profiles').select('id,username,display_name,avatar_url').inFilter('id', ids);
    final byId = {for (final p in profiles) p['id'].toString(): p};
    return participants.map((p) => {...p, 'profile': byId[p['user_id'].toString()]}).toList();
  }

  Future<List<Map<String, dynamic>>> loadMessages(String roomId) async {
    final rows = await _db.from('oxyy_party_messages').select('id,sender_id,body,created_at').eq('room_id', roomId).order('created_at').limit(150);
    final messages = List<Map<String, dynamic>>.from(rows);
    if (messages.isEmpty) return messages;
    final ids = messages.map((e) => e['sender_id'].toString()).toSet().toList();
    final profiles = await _db.from('oxyy_profiles').select('id,username,display_name,avatar_url').inFilter('id', ids);
    final byId = {for (final p in profiles) p['id'].toString(): p};
    return messages.map((m) => {...m, 'profile': byId[m['sender_id'].toString()]}).toList();
  }

  Future<void> sendMessage(String roomId, String body) async {
    final text = body.trim();
    if (text.isEmpty) return;
    await _db.from('oxyy_party_messages').insert({'room_id': roomId, 'sender_id': OxyyBackend.userId, 'body': text});
  }

  Future<void> updatePlayback({required String roomId, required bool playing, required int positionMs, required int durationMs}) async {
    await _db.from('oxyy_party_rooms').update({
      'is_playing': playing,
      'position_ms': positionMs < 0 ? 0 : positionMs,
      'duration_ms': durationMs < 0 ? 0 : durationMs,
      'playback_updated_at': DateTime.now().toUtc().toIso8601String(),
    }).eq('id', roomId).eq('host_id', OxyyBackend.userId!);
  }

  Future<void> updateEpisode(String roomId, int episode) async {
    await _db.from('oxyy_party_rooms').update({'episode_number': episode, 'position_ms': 0, 'is_playing': false, 'playback_updated_at': DateTime.now().toUtc().toIso8601String()}).eq('id', roomId).eq('host_id', OxyyBackend.userId!);
  }

  Future<void> leaveRoom(String roomId) async {
    await _db.from('oxyy_party_participants').delete().eq('room_id', roomId).eq('user_id', OxyyBackend.userId!);
  }

  Future<void> endRoom(String roomId) async {
    await _db.from('oxyy_party_rooms').update({'status': 'ended', 'ended_at': DateTime.now().toUtc().toIso8601String(), 'is_playing': false}).eq('id', roomId).eq('host_id', OxyyBackend.userId!);
  }

  RealtimeChannel subscribeRoom({
    required String roomId,
    required void Function(Map<String, dynamic>) onRoom,
    required void Function() onParticipants,
    required void Function() onMessages,
    required void Function(List<Map<String, dynamic>>) onPresence,
  }) {
    final channel = _db.channel('oxyy:party:$roomId');
    channel
      .onPostgresChanges(event: PostgresChangeEvent.update, schema: 'public', table: 'oxyy_party_rooms', filter: PostgresChangeFilter(type: PostgresChangeFilterType.eq, column: 'id', value: roomId), callback: (payload) => onRoom(Map<String, dynamic>.from(payload.newRecord)))
      .onPostgresChanges(event: PostgresChangeEvent.all, schema: 'public', table: 'oxyy_party_participants', filter: PostgresChangeFilter(type: PostgresChangeFilterType.eq, column: 'room_id', value: roomId), callback: (_) => onParticipants())
      .onPostgresChanges(event: PostgresChangeEvent.insert, schema: 'public', table: 'oxyy_party_messages', filter: PostgresChangeFilter(type: PostgresChangeFilterType.eq, column: 'room_id', value: roomId), callback: (_) => onMessages())
      .onPresenceSync((_) {
        final state = channel.presenceState();
        final online = <Map<String, dynamic>>[];
        for (final entries in state.values) {
          for (final entry in entries) {
            final dynamic payload = entry;
            try { online.add(Map<String, dynamic>.from(payload.payload as Map)); } catch (_) {}
          }
        }
        onPresence(online);
      })
      .subscribe((status, error) async {
        if (status == RealtimeSubscribeStatus.subscribed) {
          await channel.track({'user_id': OxyyBackend.userId, 'username': OxyyBackend.user?.userMetadata?['oxyy_username'] ?? OxyyBackend.user?.email?.split('@').first, 'joined_at': DateTime.now().toUtc().toIso8601String()});
        }
      });
    return channel;
  }
}

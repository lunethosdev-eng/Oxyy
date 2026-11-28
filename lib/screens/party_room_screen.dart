import 'dart:async';

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart' show CircleAvatar, Colors, NetworkImage;
import 'package:flutter/services.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../engine/oxyy_backend.dart';
import '../data/models.dart';
import '../state/app_state.dart';
import '../engine/party_service.dart';
import '../theme/oxyy_colors.dart';
import '../ui/source_picker.dart';
import '../widgets/liquid_button.dart';
import '../widgets/liquid_glass.dart';

class PartyRoomScreen extends StatefulWidget {
  const PartyRoomScreen({super.key, required this.initialRoom});
  final Map<String, dynamic> initialRoom;
  @override
  State<PartyRoomScreen> createState() => _PartyRoomScreenState();
}

class _PartyRoomScreenState extends State<PartyRoomScreen> {
  final _message = TextEditingController();
  Map<String, dynamic> _room = {};
  List<Map<String, dynamic>> _participants = [];
  List<Map<String, dynamic>> _messages = [];
  List<Map<String, dynamic>> _online = [];
  RealtimeChannel? _channel;
  Timer? _refreshTimer;
  bool _sending = false;
  String? _error;
  String get _id => (_room['id'] ?? widget.initialRoom['id']).toString();
  bool get _isHost => _room['host_id']?.toString() == OxyyBackend.userId;

  @override
  void initState() {
    super.initState();
    _room = Map<String, dynamic>.from(widget.initialRoom);
    _refresh();
    _channel = PartyService.instance.subscribeRoom(
      roomId: _id,
      onRoom: (row) { if (mounted) setState(() => _room = {..._room, ...row}); },
      onParticipants: _loadParticipants,
      onMessages: _loadMessages,
      onPresence: (users) { if (mounted) setState(() => _online = users); },
    );
    _refreshTimer = Timer.periodic(const Duration(seconds: 20), (_) => _heartbeat());
  }

  Future<void> _refresh() async { await Future.wait([_loadRoom(), _loadParticipants(), _loadMessages()]); }
  Future<void> _loadRoom() async { try { final row = await PartyService.instance.loadRoom(_id); if (mounted) setState(() => _room = row); } catch (_) {} }
  Future<void> _loadParticipants() async { try { final rows = await PartyService.instance.loadParticipants(_id); if (mounted) setState(() => _participants = rows); } catch (e) { if (mounted) setState(() => _error = e.toString()); } }
  Future<void> _loadMessages() async { try { final rows = await PartyService.instance.loadMessages(_id); if (mounted) setState(() => _messages = rows); } catch (_) {} }
  Future<void> _heartbeat() async { try { await OxyyBackend.client.from('oxyy_party_participants').update({'last_seen_at': DateTime.now().toUtc().toIso8601String()}).eq('room_id', _id).eq('user_id', OxyyBackend.userId!); } catch (_) {} }

  Future<void> _send() async {
    final body = _message.text.trim(); if (body.isEmpty || _sending) return;
    setState(() => _sending = true);
    try { await PartyService.instance.sendMessage(_id, body); _message.clear(); await _loadMessages(); }
    catch (e) { if (mounted) setState(() => _error = e.toString()); }
    finally { if (mounted) setState(() => _sending = false); }
  }

  Future<void> _leave() async {
    try { if (_isHost) { await PartyService.instance.endRoom(_id); } else { await PartyService.instance.leaveRoom(_id); } }
    catch (_) {}
    if (mounted) Navigator.of(context).pop();
  }

  @override
  void dispose() {
    _refreshTimer?.cancel(); _message.dispose();
    final c = _channel; if (c != null) OxyyBackend.client.removeChannel(c);
    super.dispose();
  }

  Widget _person(Map<String, dynamic> row) {
    final p = row['profile'] is Map ? Map<String, dynamic>.from(row['profile']) : <String, dynamic>{};
    final id = row['user_id']?.toString() ?? '';
    final online = _online.any((e) => e['user_id']?.toString() == id);
    final name = (p['display_name'] ?? p['username'] ?? id).toString();
    return Padding(padding: const EdgeInsets.only(right: 12), child: Column(children: [
      Stack(children: [
        CircleAvatar(radius: 22, backgroundColor: OxyyColors.surfaceHigh, backgroundImage: (p['avatar_url'] is String && (p['avatar_url'] as String).isNotEmpty) ? NetworkImage(p['avatar_url']) : null, child: p['avatar_url'] == null ? const Icon(CupertinoIcons.person_fill, color: OxyyColors.textSecondary) : null),
        Positioned(right: 0, bottom: 0, child: Container(width: 11, height: 11, decoration: BoxDecoration(color: online ? const Color(0xFF39C77A) : OxyyColors.textSecondary, shape: BoxShape.circle, border: Border.all(color: OxyyColors.bg, width: 2)))),
      ]),
      const SizedBox(height: 5), SizedBox(width: 60, child: Text(name, maxLines: 1, overflow: TextOverflow.ellipsis, textAlign: TextAlign.center, style: const TextStyle(color: OxyyColors.textSecondary, fontSize: 10))),
    ]));
  }

  Widget _chatMessage(Map<String, dynamic> m) {
    final mine = m['sender_id']?.toString() == OxyyBackend.userId;
    final p = m['profile'] is Map ? Map<String, dynamic>.from(m['profile']) : <String, dynamic>{};
    final name = (p['display_name'] ?? p['username'] ?? 'Usuario').toString();
    return Align(alignment: mine ? Alignment.centerRight : Alignment.centerLeft, child: Container(
      constraints: const BoxConstraints(maxWidth: 300), margin: const EdgeInsets.symmetric(vertical: 4), padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
      decoration: BoxDecoration(color: mine ? OxyyColors.accent.withOpacity(.22) : Colors.white.withOpacity(.07), borderRadius: BorderRadius.circular(14)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [if (!mine) Text(name, style: const TextStyle(color: OxyyColors.accentSoft, fontSize: 10, fontWeight: FontWeight.w700)), Text(m['body']?.toString() ?? '', style: const TextStyle(color: OxyyColors.textPrimary, fontSize: 12.5)),]),
    ));
  }

  @override
  Widget build(BuildContext context) {
    final title = (_room['title'] ?? 'Watch Party').toString();
    final code = (_room['invite_code'] ?? '').toString();
    final ended = _room['status'] == 'ended';
    return CupertinoPageScaffold(backgroundColor: OxyyColors.bg, child: SafeArea(child: Column(children: [
      Padding(padding: const EdgeInsets.fromLTRB(16, 8, 16, 12), child: Row(children: [
        CupertinoButton(padding: EdgeInsets.zero, onPressed: _leave, child: const Icon(CupertinoIcons.chevron_left, color: OxyyColors.textPrimary)),
        const SizedBox(width: 8), Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text(title, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: OxyyColors.textPrimary, fontSize: 17, fontWeight: FontWeight.w800)), Text(ended ? 'Sala finalizada' : 'Código: $code', style: const TextStyle(color: OxyyColors.textSecondary, fontSize: 11))])),
        CupertinoButton(padding: EdgeInsets.zero, onPressed: () async { await Clipboard.setData(ClipboardData(text: code)); if (mounted) showCupertinoDialog<void>(context: context, builder: (_) => CupertinoAlertDialog(title: const Text('Código copiado'), content: Text(code), actions: [CupertinoDialogAction(onPressed: () => Navigator.pop(context), child: const Text('OK'))])); }, child: const Icon(CupertinoIcons.doc_on_doc, color: OxyyColors.accentSoft)),
        CupertinoButton(padding: EdgeInsets.zero, onPressed: _leave, child: const Icon(CupertinoIcons.xmark, color: OxyyColors.textSecondary)),
      ])),
      if (!ended) Padding(padding: const EdgeInsets.symmetric(horizontal: 18), child: LiquidButton(expand: true, onPressed: () {
        final episode = (_room['episode_number'] as num?)?.toInt() ?? 1;
        final rawAnimeId = (_room['anime_id'] ?? '').toString();
        final malMatch = RegExp(r'^mal:(\d+)$').firstMatch(rawAnimeId);
        final anime = Anime(title: title, cover: _room['poster_url']?.toString(), malId: malMatch == null ? null : int.tryParse(malMatch.group(1)!));
        final app = AppScope.of(context);
        showSourcePicker(context, title: title, posterUrl: _room['poster_url']?.toString(), episodeLabel: 'Episodio $episode', searchQuery: '$title episodio $episode', animeId: rawAnimeId.isEmpty ? anime.id : rawAnimeId, episodeNumber: episode, partyRoomId: _id, partyHost: _isHost,
          resumeAt: app.resumePosition(rawAnimeId.isEmpty ? anime.id : rawAnimeId, episode), initialWatched: app.watchedDuration(rawAnimeId.isEmpty ? anime.id : rawAnimeId, episode),
          onProgress: (sessionId, position, duration, watchedDelta, completed) => app.savePlayback(sessionId: sessionId, anime: anime, episode: episode, position: position, duration: duration, watchedDelta: watchedDelta, completed: completed, animeIdOverride: rawAnimeId));
      }, child: const Center(child: Text('Abrir reproductor sincronizado', style: TextStyle(color: Colors.white, fontWeight: FontWeight.w700))))),
      const SizedBox(height: 12),
      SizedBox(height: 76, child: ListView(scrollDirection: Axis.horizontal, padding: const EdgeInsets.symmetric(horizontal: 18), children: [for (final p in _participants) _person(p)])),
      if (_error != null) Padding(padding: const EdgeInsets.symmetric(horizontal: 18), child: Text(_error!, style: const TextStyle(color: OxyyColors.danger, fontSize: 10))),
      Expanded(child: LiquidGlass(borderRadius: BorderRadius.circular(22), blur: 12, opacity: .045, padding: const EdgeInsets.fromLTRB(14, 12, 14, 8), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const Text('Chat de la sala', style: TextStyle(color: OxyyColors.textPrimary, fontWeight: FontWeight.w700)),
        const SizedBox(height: 8),
        Expanded(child: _messages.isEmpty ? const Center(child: Text('Todavía no hay mensajes.', style: TextStyle(color: OxyyColors.textSecondary, fontSize: 12))) : ListView(children: [for (final m in _messages) _chatMessage(m)])),
        Row(children: [Expanded(child: CupertinoTextField(controller: _message, placeholder: 'Escribe al grupo…', minLines: 1, maxLines: 3, padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11), style: const TextStyle(color: OxyyColors.textPrimary), placeholderStyle: const TextStyle(color: OxyyColors.textSecondary), decoration: BoxDecoration(color: Colors.white.withOpacity(.06), borderRadius: BorderRadius.circular(14)))), const SizedBox(width: 8), CupertinoButton(padding: const EdgeInsets.all(10), onPressed: _sending ? null : _send, child: const Icon(CupertinoIcons.arrow_up_circle_fill, color: OxyyColors.accent, size: 28))]),
      ]))),
      const SizedBox(height: 12),
    ])));
  }
}

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart' show CircleAvatar, Colors, NetworkImage;
import 'package:supabase_flutter/supabase_flutter.dart';

import '../engine/oxyy_backend.dart';
import '../state/app_state.dart';
import '../theme/oxyy_colors.dart';
import '../widgets/liquid_glass.dart';
import 'friend_chat_screen.dart';

class FriendsScreen extends StatefulWidget {
  const FriendsScreen({super.key});
  @override
  State<FriendsScreen> createState() => _FriendsScreenState();
}

class _FriendsScreenState extends State<FriendsScreen> {
  final _search = TextEditingController();
  List<Map<String, dynamic>> _results = [];
  RealtimeChannel? _socialChannel;
  bool _searching = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => AppScope.of(context).refreshSocial());
    _socialChannel = OxyyBackend.client.channel('oxyy:friends:${OxyyBackend.userId}')
      .onPostgresChanges(event: PostgresChangeEvent.all, schema: 'public', table: 'oxyy_friend_requests', callback: (_) { if (mounted) AppScope.of(context).refreshSocial(); })
      .onPostgresChanges(event: PostgresChangeEvent.all, schema: 'public', table: 'oxyy_friendships', callback: (_) { if (mounted) AppScope.of(context).refreshSocial(); })
      .subscribe();
  }

  Future<void> _find() async {
    final q = _search.text.trim(); if (q.length < 2) return;
    setState(() => _searching = true);
    try { final rows = await AppScope.of(context).searchUsers(q); if (mounted) setState(() => _results = rows); }
    catch (_) {} finally { if (mounted) setState(() => _searching = false); }
  }

  @override
  void dispose() { _search.dispose(); final c = _socialChannel; if (c != null) OxyyBackend.client.removeChannel(c); super.dispose(); }

  Widget _profileRow(Map<String, dynamic> user, {required Widget trailing, bool showOnline = false}) {
    final id = user['id']?.toString() ?? '';
    final name = (user['display_name'] ?? user['username'] ?? 'Usuario').toString();
    final avatar = user['avatar_url']?.toString();
    final online = AppScope.of(context).onlineUserIds.contains(id);
    return Padding(padding: const EdgeInsets.symmetric(vertical: 8), child: Row(children: [
      Stack(children: [CircleAvatar(radius: 21, backgroundColor: OxyyColors.surfaceHigh, backgroundImage: avatar != null && avatar.isNotEmpty ? NetworkImage(avatar) : null, child: avatar == null || avatar.isEmpty ? const Icon(CupertinoIcons.person_fill, color: OxyyColors.textSecondary) : null), if (showOnline) Positioned(right: 0, bottom: 0, child: Container(width: 10, height: 10, decoration: BoxDecoration(color: online ? const Color(0xFF39C77A) : OxyyColors.textSecondary, shape: BoxShape.circle, border: Border.all(color: OxyyColors.bg, width: 2))))]),
      const SizedBox(width: 10), Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text(name, style: const TextStyle(color: OxyyColors.textPrimary, fontWeight: FontWeight.w700, fontSize: 13)), Text('@${user['username'] ?? 'usuario'}${showOnline ? (online ? ' · En línea' : ' · Desconectado') : ''}', style: const TextStyle(color: OxyyColors.textSecondary, fontSize: 10))])), trailing,
    ]));
  }

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    return CupertinoPageScaffold(backgroundColor: OxyyColors.bg, child: CustomScrollView(slivers: [
      const CupertinoSliverNavigationBar(backgroundColor: OxyyColors.bg, border: null, largeTitle: Text('Amigos')),
      SliverPadding(padding: const EdgeInsets.fromLTRB(18, 14, 18, 40), sliver: SliverToBoxAdapter(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [Expanded(child: CupertinoTextField(controller: _search, placeholder: 'Buscar por nombre de usuario', padding: const EdgeInsets.all(13), style: const TextStyle(color: OxyyColors.textPrimary), placeholderStyle: const TextStyle(color: OxyyColors.textSecondary), decoration: BoxDecoration(color: Colors.white.withOpacity(.06), borderRadius: BorderRadius.circular(14)))), CupertinoButton(onPressed: _searching ? null : _find, child: const Icon(CupertinoIcons.search, color: OxyyColors.accent))]),
        if (_results.isNotEmpty) ...[const SizedBox(height: 10), LiquidGlass(borderRadius: BorderRadius.circular(18), blur: 12, opacity: .06, padding: const EdgeInsets.symmetric(horizontal: 14), child: Column(children: [for (final u in _results) _profileRow(u, trailing: CupertinoButton(padding: EdgeInsets.zero, onPressed: () async { try { await app.sendFriendRequest(u['id'].toString()); setState(() => _results.removeWhere((e) => e['id'] == u['id'])); } catch (e) { if (mounted) showCupertinoDialog<void>(context: context, builder: (_) => CupertinoAlertDialog(content: Text(e.toString()), actions: [CupertinoDialogAction(onPressed: () => Navigator.pop(context), child: const Text('OK'))])); } }, child: const Icon(CupertinoIcons.person_badge_plus, color: OxyyColors.accent))) ]))],
        const SizedBox(height: 24), const Text('Solicitudes recibidas', style: TextStyle(color: OxyyColors.textPrimary, fontWeight: FontWeight.w800, fontSize: 16)), const SizedBox(height: 8),
        LiquidGlass(borderRadius: BorderRadius.circular(18), blur: 12, opacity: .06, padding: const EdgeInsets.symmetric(horizontal: 14), child: app.incomingRequests.isEmpty ? const Padding(padding: EdgeInsets.all(16), child: Text('No tienes solicitudes pendientes.', style: TextStyle(color: OxyyColors.textSecondary, fontSize: 12))) : Column(children: [for (final r in app.incomingRequests) _profileRow(Map<String, dynamic>.from(r['sender'] ?? {}), trailing: Row(mainAxisSize: MainAxisSize.min, children: [CupertinoButton(padding: EdgeInsets.zero, onPressed: () async { await app.respondFriendRequest(r['id'].toString(), true); }, child: const Icon(CupertinoIcons.check_mark_circled_solid, color: Color(0xFF39C77A))), CupertinoButton(padding: EdgeInsets.zero, onPressed: () => app.respondFriendRequest(r['id'].toString(), false), child: const Icon(CupertinoIcons.xmark_circle, color: OxyyColors.danger))]))])),
        const SizedBox(height: 24), const Text('Mis amigos', style: TextStyle(color: OxyyColors.textPrimary, fontWeight: FontWeight.w800, fontSize: 16)), const SizedBox(height: 8),
        LiquidGlass(borderRadius: BorderRadius.circular(18), blur: 12, opacity: .06, padding: const EdgeInsets.symmetric(horizontal: 14), child: app.friends.isEmpty ? const Padding(padding: EdgeInsets.all(16), child: Text('Cuando aceptes solicitudes, tus amigos aparecerán aquí.', style: TextStyle(color: OxyyColors.textSecondary, fontSize: 12))) : Column(children: [for (final f in app.friends) _profileRow(f, showOnline: true, trailing: CupertinoButton(padding: EdgeInsets.zero, onPressed: () => Navigator.of(context).push(CupertinoPageRoute<void>(builder: (_) => FriendChatScreen(friend: f))), child: const Icon(CupertinoIcons.chat_bubble_text_fill, color: OxyyColors.accent)))])),
      ]))),
    ]));
  }
}

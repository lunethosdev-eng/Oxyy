import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart' show Colors;
import 'package:supabase_flutter/supabase_flutter.dart';

import '../engine/oxyy_backend.dart';
import '../theme/oxyy_colors.dart';

class FriendChatScreen extends StatefulWidget {
  const FriendChatScreen({super.key, required this.friend});
  final Map<String, dynamic> friend;
  @override
  State<FriendChatScreen> createState() => _FriendChatScreenState();
}

class _FriendChatScreenState extends State<FriendChatScreen> {
  final _text = TextEditingController();
  List<Map<String, dynamic>> _messages = [];
  RealtimeChannel? _channel;
  bool _sending = false;
  String get _me => OxyyBackend.userId!;
  String get _other => widget.friend['id'].toString();

  @override
  void initState() {
    super.initState(); _load();
    _channel = OxyyBackend.client.channel('oxyy:dm:$_me:$_other')
      .onPostgresChanges(event: PostgresChangeEvent.insert, schema: 'public', table: 'oxyy_direct_messages', callback: (_) => _load())
      .subscribe();
  }

  Future<void> _load() async {
    try {
      final rows = await OxyyBackend.client.from('oxyy_direct_messages').select('id,sender_id,recipient_id,body,created_at')
        .or('and(sender_id.eq.$_me,recipient_id.eq.$_other),and(sender_id.eq.$_other,recipient_id.eq.$_me)')
        .order('created_at').limit(250);
      if (mounted) setState(() => _messages = List<Map<String, dynamic>>.from(rows));
    } catch (_) {}
  }

  Future<void> _send() async {
    final body = _text.text.trim(); if (body.isEmpty || _sending) return;
    setState(() => _sending = true);
    try {
      await OxyyBackend.client.from('oxyy_direct_messages').insert({'sender_id': _me, 'recipient_id': _other, 'body': body});
      _text.clear(); await _load();
    } catch (e) {
      if (mounted) showCupertinoDialog<void>(context: context, builder: (_) => CupertinoAlertDialog(title: const Text('No se pudo enviar'), content: Text(e.toString()), actions: [CupertinoDialogAction(onPressed: () => Navigator.pop(context), child: const Text('Aceptar'))]));
    } finally { if (mounted) setState(() => _sending = false); }
  }

  @override
  void dispose() { _text.dispose(); final c = _channel; if (c != null) OxyyBackend.client.removeChannel(c); super.dispose(); }

  @override
  Widget build(BuildContext context) {
    final name = (widget.friend['display_name'] ?? widget.friend['username'] ?? 'Amigo').toString();
    return CupertinoPageScaffold(backgroundColor: OxyyColors.bg, child: SafeArea(child: Column(children: [
      Padding(padding: const EdgeInsets.all(14), child: Row(children: [CupertinoButton(padding: EdgeInsets.zero, onPressed: () => Navigator.pop(context), child: const Icon(CupertinoIcons.back, color: OxyyColors.textPrimary)), const SizedBox(width: 8), Expanded(child: Text(name, style: const TextStyle(color: OxyyColors.textPrimary, fontWeight: FontWeight.w800, fontSize: 17)))])),
      Expanded(child: _messages.isEmpty ? const Center(child: Text('Aún no hay mensajes. Saluda 👋', style: TextStyle(color: OxyyColors.textSecondary))) : ListView.builder(padding: const EdgeInsets.all(14), itemCount: _messages.length, itemBuilder: (context, i) {
        final m = _messages[i]; final mine = m['sender_id'] == _me;
        return Align(alignment: mine ? Alignment.centerRight : Alignment.centerLeft, child: Container(constraints: const BoxConstraints(maxWidth: 300), margin: const EdgeInsets.symmetric(vertical: 4), padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 10), decoration: BoxDecoration(color: mine ? OxyyColors.accent.withOpacity(.22) : Colors.white.withOpacity(.07), borderRadius: BorderRadius.circular(15)), child: Text(m['body'].toString(), style: const TextStyle(color: OxyyColors.textPrimary, fontSize: 13))));
      })),
      Padding(padding: const EdgeInsets.fromLTRB(12, 8, 12, 12), child: Row(children: [Expanded(child: CupertinoTextField(controller: _text, placeholder: 'Mensaje…', minLines: 1, maxLines: 4, padding: const EdgeInsets.all(13), style: const TextStyle(color: OxyyColors.textPrimary), placeholderStyle: const TextStyle(color: OxyyColors.textSecondary), decoration: BoxDecoration(color: Colors.white.withOpacity(.07), borderRadius: BorderRadius.circular(15)))), CupertinoButton(onPressed: _sending ? null : _send, child: const Icon(CupertinoIcons.arrow_up_circle_fill, color: OxyyColors.accent, size: 30))])),
    ])));
  }
}

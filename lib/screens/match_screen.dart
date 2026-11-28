// OXYY — Amigos reales vinculados a la cuenta autenticada.
import 'package:flutter/cupertino.dart';

import '../state/app_state.dart';
import '../theme/oxyy_colors.dart';
import '../widgets/liquid_glass.dart';

class MatchScreen extends StatefulWidget {
  const MatchScreen({super.key});
  @override
  State<MatchScreen> createState() => _MatchScreenState();
}

class _MatchScreenState extends State<MatchScreen> {
  final _search = TextEditingController();
  List<Map<String, dynamic>> _results = [];
  bool _loading = false;
  String? _error;

  @override
  void dispose() { _search.dispose(); super.dispose(); }

  Future<void> _find() async {
    setState(() { _loading = true; _error = null; });
    try {
      _results = await AppScope.of(context).searchUsers(_search.text);
    } catch (e) { _error = e.toString(); }
    if (mounted) setState(() => _loading = false);
  }

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    return CupertinoPageScaffold(
      backgroundColor: OxyyColors.bg,
      child: CustomScrollView(physics: const BouncingScrollPhysics(), slivers: [
        CupertinoSliverNavigationBar(backgroundColor: OxyyColors.bg.withOpacity(.86), border: null, largeTitle: const Text('Amigos'), previousPageTitle: 'Perfil'),
        SliverPadding(padding: const EdgeInsets.fromLTRB(20, 16, 20, 40), sliver: SliverList(delegate: SliverChildListDelegate([
          LiquidGlass(borderRadius: BorderRadius.circular(22), blur: 18, opacity: .09, padding: const EdgeInsets.all(16), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            const Text('Buscar personas', style: TextStyle(color: OxyyColors.textPrimary, fontSize: 16, fontWeight: FontWeight.w800)),
            const SizedBox(height: 10),
            Row(children: [Expanded(child: CupertinoTextField(controller: _search, placeholder: 'Nombre de usuario', onSubmitted: (_) => _find(), padding: const EdgeInsets.all(12), style: const TextStyle(color: OxyyColors.textPrimary), placeholderStyle: const TextStyle(color: OxyyColors.textSecondary), decoration: BoxDecoration(color: OxyyColors.surfaceHigh, borderRadius: BorderRadius.circular(12)))), const SizedBox(width: 8), CupertinoButton.filled(padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10), onPressed: _loading ? null : _find, child: const Icon(CupertinoIcons.search, size: 18))]),
            if (_loading) const Padding(padding: EdgeInsets.all(12), child: CupertinoActivityIndicator()),
            if (_error != null) Text(_error!, style: const TextStyle(color: OxyyColors.danger, fontSize: 11)),
            for (final user in _results) _personRow(user, trailing: CupertinoButton(padding: EdgeInsets.zero, onPressed: () async { try { await state.sendFriendRequest(user['id'].toString()); if (mounted) setState(() => _results.removeWhere((e) => e['id'] == user['id'])); } catch (e) { if (mounted) setState(() => _error = e.toString()); } }, child: const Icon(CupertinoIcons.person_add, color: OxyyColors.accentSoft))),
            if (_results.isEmpty && !_loading) const Padding(padding: EdgeInsets.only(top: 8), child: Text('Busca por un nombre de usuario para encontrar cuentas reales.', style: TextStyle(color: OxyyColors.textSecondary, fontSize: 11))),
          ])),
          const SizedBox(height: 22),
          const Text('Solicitudes recibidas', style: TextStyle(color: OxyyColors.textPrimary, fontSize: 16, fontWeight: FontWeight.w800)),
          const SizedBox(height: 8),
          if (state.incomingRequests.isEmpty) _empty('No tienes solicitudes pendientes.'),
          for (final request in state.incomingRequests) _requestRow(request, state),
          const SizedBox(height: 22),
          Row(children: [const Expanded(child: Text('Mis amigos', style: TextStyle(color: OxyyColors.textPrimary, fontSize: 16, fontWeight: FontWeight.w800))), Text('${state.friends.length}', style: const TextStyle(color: OxyyColors.accentSoft, fontWeight: FontWeight.w700))]),
          const SizedBox(height: 8),
          if (state.friends.isEmpty) _empty('Todavía no has agregado amigos.'),
          for (final friend in state.friends) _personRow(friend),
        ]))),
      ]),
    );
  }

  Widget _personRow(Map<String, dynamic> user, {Widget? trailing}) => Padding(padding: const EdgeInsets.only(top: 10), child: Row(children: [
    _avatar(user['avatar_url']?.toString()), const SizedBox(width: 10), Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text((user['display_name'] ?? user['username'] ?? 'Usuario').toString(), style: const TextStyle(color: OxyyColors.textPrimary, fontWeight: FontWeight.w700, fontSize: 13)), Text('@${user['username'] ?? ''}', style: const TextStyle(color: OxyyColors.textSecondary, fontSize: 11))])), if (trailing != null) trailing,
  ]));

  Widget _requestRow(Map<String, dynamic> request, AppState state) => Padding(
    padding: const EdgeInsets.only(top: 8),
    child: Row(children: [
      Expanded(child: Text('Solicitud de @${request['sender']?['username'] ?? 'usuario'}', style: const TextStyle(color: OxyyColors.textSecondary, fontSize: 12))),
      CupertinoButton(padding: EdgeInsets.zero, onPressed: () async { await state.respondFriendRequest(request['id'].toString(), false); }, child: const Icon(CupertinoIcons.xmark_circle, color: OxyyColors.danger)),
      CupertinoButton(padding: EdgeInsets.zero, onPressed: () async { await state.respondFriendRequest(request['id'].toString(), true); }, child: const Icon(CupertinoIcons.checkmark_circle_fill, color: OxyyColors.accentSoft)),
    ]),
  );

  Widget _avatar(String? url) => ClipOval(child: SizedBox(width: 38, height: 38, child: url != null && url.isNotEmpty ? Image.network(url, fit: BoxFit.cover, errorBuilder: (_, __, ___) => const ColoredBox(color: OxyyColors.surfaceHigh, child: Icon(CupertinoIcons.person, color: OxyyColors.textSecondary))) : const ColoredBox(color: OxyyColors.surfaceHigh, child: Icon(CupertinoIcons.person, color: OxyyColors.textSecondary))));
  Widget _empty(String text) => Padding(padding: const EdgeInsets.symmetric(vertical: 12), child: Text(text, style: const TextStyle(color: OxyyColors.textSecondary, fontSize: 12)));
}

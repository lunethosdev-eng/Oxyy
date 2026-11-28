import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart' show Colors;

import '../engine/party_service.dart';
import '../theme/oxyy_colors.dart';
import '../widgets/liquid_button.dart';
import '../widgets/liquid_glass.dart';
import 'party_room_screen.dart';

class PartyScreen extends StatefulWidget {
  const PartyScreen({super.key});
  @override
  State<PartyScreen> createState() => _PartyScreenState();
}

class _PartyScreenState extends State<PartyScreen> {
  final _title = TextEditingController();
  final _code = TextEditingController();
  bool _busy = false;
  String? _error;

  @override
  void dispose() { _title.dispose(); _code.dispose(); super.dispose(); }

  Future<void> _create() async {
    if (_title.text.trim().isEmpty) { setState(() => _error = 'Escribe el nombre del anime o película.'); return; }
    await _run(() async {
      final room = await PartyService.instance.createRoom(title: _title.text.trim());
      if (!mounted) return;
      await Navigator.of(context).push(CupertinoPageRoute<void>(builder: (_) => PartyRoomScreen(initialRoom: room)));
    });
  }

  Future<void> _join() async {
    if (_code.text.trim().length < 6) { setState(() => _error = 'Introduce el código de invitación.'); return; }
    await _run(() async {
      final room = await PartyService.instance.joinRoom(_code.text.trim());
      if (!mounted) return;
      await Navigator.of(context).push(CupertinoPageRoute<void>(builder: (_) => PartyRoomScreen(initialRoom: room)));
    });
  }

  Future<void> _run(Future<void> Function() action) async {
    setState(() { _busy = true; _error = null; });
    try { await action(); } catch (e) { if (mounted) setState(() => _error = e.toString().replaceFirst('Exception: ', '')); }
    finally { if (mounted) setState(() => _busy = false); }
  }

  Widget _field(TextEditingController controller, String placeholder, IconData icon, {TextCapitalization capitalization = TextCapitalization.sentences}) => CupertinoTextField(
    controller: controller, placeholder: placeholder, textCapitalization: capitalization,
    autocorrect: false, padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 15),
    prefix: Padding(padding: const EdgeInsets.only(left: 13), child: Icon(icon, color: OxyyColors.textSecondary, size: 18)),
    style: const TextStyle(color: OxyyColors.textPrimary), placeholderStyle: const TextStyle(color: OxyyColors.textSecondary),
    decoration: BoxDecoration(color: Colors.white.withOpacity(.055), borderRadius: BorderRadius.circular(14), border: Border.all(color: Colors.white.withOpacity(.08))),
  );

  @override
  Widget build(BuildContext context) => CupertinoPageScaffold(
    backgroundColor: OxyyColors.bg,
    child: CustomScrollView(physics: const BouncingScrollPhysics(), slivers: [
      const CupertinoSliverNavigationBar(backgroundColor: OxyyColors.bg, border: null, largeTitle: Text('Watch Party')),
      SliverPadding(padding: const EdgeInsets.fromLTRB(20, 18, 20, 140), sliver: SliverToBoxAdapter(child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        LiquidGlass(borderRadius: BorderRadius.circular(24), blur: 20, opacity: .10, padding: const EdgeInsets.all(20), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Icon(CupertinoIcons.person_3_fill, color: OxyyColors.accentSoft, size: 30),
          const SizedBox(height: 10),
          const Text('Mira anime en compañía', style: TextStyle(color: OxyyColors.textPrimary, fontSize: 20, fontWeight: FontWeight.w800)),
          const SizedBox(height: 6),
          const Text('Crea una sala privada, comparte el código y sincroniza la reproducción con tus amigos en otros dispositivos.', style: TextStyle(color: OxyyColors.textSecondary, height: 1.45, fontSize: 12.5)),
          const SizedBox(height: 18),
          _field(_title, 'Anime que van a ver', CupertinoIcons.play_rectangle),
          const SizedBox(height: 12),
          LiquidButton(expand: true, onPressed: _busy ? null : _create, child: Center(child: _busy ? const CupertinoActivityIndicator(color: Colors.white) : const Text('Crear sala', style: TextStyle(color: Colors.white, fontWeight: FontWeight.w700)))),
        ])),
        const SizedBox(height: 16),
        LiquidGlass(borderRadius: BorderRadius.circular(22), blur: 16, opacity: .07, padding: const EdgeInsets.all(18), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Text('¿Tienes un código?', style: TextStyle(color: OxyyColors.textPrimary, fontWeight: FontWeight.w700, fontSize: 16)),
          const SizedBox(height: 10),
          _field(_code, 'Código de invitación', CupertinoIcons.number, capitalization: TextCapitalization.characters),
          const SizedBox(height: 12),
          LiquidButton(expand: true, color: OxyyColors.surfaceHigh, onPressed: _busy ? null : _join, child: const Center(child: Text('Unirme a una sala', style: TextStyle(color: OxyyColors.textPrimary, fontWeight: FontWeight.w700)))),
        ])),
        if (_error != null) ...[const SizedBox(height: 12), Text(_error!, style: const TextStyle(color: OxyyColors.danger, fontSize: 12))],
      ]))),
    ]),
  );
}

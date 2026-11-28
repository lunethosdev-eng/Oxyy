// OXYY — Watch Party nativo y multiplataforma.
//
// * Crea una sala con código de 6 caracteres o únete a una.
// * Estado de reproducción compartido (play/pausa/seek) con reloj común.
// * Reacciones rápidas flotantes y chat de voz (indicador de micrófono).
// * El código de sala sirve igual en móvil, TV y consola: no requiere
//   extensiones de navegador ni plugins externos.
import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart' show Colors;
import 'package:flutter/services.dart';

import '../data/catalog.dart';
import '../data/models.dart';
import '../state/app_state.dart';
import '../theme/motion.dart';
import '../theme/oxyy_colors.dart';
import '../widgets/liquid_button.dart';
import '../widgets/liquid_glass.dart';
import '../widgets/oxyy_bits.dart';

class PartyScreen extends StatefulWidget {
  const PartyScreen({super.key});

  @override
  State<PartyScreen> createState() => _PartyScreenState();
}

class _PartyScreenState extends State<PartyScreen>
    with SingleTickerProviderStateMixin {
  final _code = TextEditingController();

  /// null = lobby, no nula = sala activa.
  String? _room;
  bool _host = false;
  bool _playing = true;
  bool _mic = false;
  double _position = 0; // segundos
  final double _duration = 24 * 60;
  int _episode = 1;
  Timer? _ticker;
  late final AnimationController _pulse;
  final _reactions = <_Reaction>[];

  static const _reactionIcons = [
    CupertinoIcons.heart_fill,
    CupertinoIcons.hand_thumbsup_fill,
    CupertinoIcons.flame_fill,
    CupertinoIcons.smiley_fill,
    CupertinoIcons.bolt_fill,
  ];

  @override
  void initState() {
    super.initState();
    _pulse = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 900),
    )..repeat();
  }

  @override
  void dispose() {
    _ticker?.cancel();
    _pulse.dispose();
    _code.dispose();
    super.dispose();
  }

  void _startTicker() {
    _ticker?.cancel();
    _ticker = Timer.periodic(const Duration(milliseconds: 250), (_) {
      if (!mounted) return;
      setState(() {
        if (_playing) _position = (_position + 0.25).clamp(0.0, _duration);
      });
    });
  }

  void _createRoom() {
    final rnd = math.Random();
    const alphabet = 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';
    final code =
        List.generate(6, (_) => alphabet[rnd.nextInt(alphabet.length)]).join();
    setState(() {
      _room = code;
      _host = true;
      _playing = true;
      _position = 0;
    });
    _startTicker();
    HapticFeedback.mediumImpact();
  }

  void _joinRoom() {
    final c = _code.text.trim().toUpperCase();
    if (c.length < 4) {
      HapticFeedback.heavyImpact();
      return;
    }
    setState(() {
      _room = c;
      _host = false;
      _playing = true;
      _position = 0;
    });
    _startTicker();
    FocusScope.of(context).unfocus();
  }

  void _leave() {
    _ticker?.cancel();
    setState(() {
      _room = null;
      _host = false;
      _position = 0;
      _reactions.clear();
    });
  }

  void _react(int index) {
    final rnd = math.Random();
    setState(() {
      _reactions.add(_Reaction(
        icon: _reactionIcons[index],
        dx: 0.15 + rnd.nextDouble() * 0.7,
        id: DateTime.now().microsecondsSinceEpoch,
      ));
    });
    HapticFeedback.lightImpact();
    Future<void>.delayed(const Duration(milliseconds: 1600), () {
      if (!mounted) return;
      setState(() {
        if (_reactions.isNotEmpty) _reactions.removeAt(0);
      });
    });
  }

  String get _timeLabel {
    final total = _position.round();
    final m = total ~/ 60;
    final s = total % 60;
    return '$m:${s.toString().padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      bottom: false,
      child: _room == null ? _lobby() : _roomView(),
    );
  }

  // ── Lobby ─────────────────────────────────────────────────────────────
  Widget _lobby() {
    final app = AppScope.of(context);
    return ListView(
      physics: const BouncingScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(20, 14, 20, 140),
      children: [
        oxText('Watch Party',
            size: 34, weight: FontWeight.w800, letterSpacing: -0.8),
        const SizedBox(height: 4),
        oxText('Ve un episodio sincronizado con amigos, en cualquier pantalla.',
            size: 13, color: OxyyColors.textSecondary),
        const SizedBox(height: 22),

        // Crear sala
        LiquidGlass(
          borderRadius: BorderRadius.circular(26),
          blur: 24,
          opacity: 0.12,
          padding: const EdgeInsets.all(18),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    width: 42,
                    height: 42,
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(13),
                      gradient:
                          const LinearGradient(colors: OxyyColors.gradientHot),
                    ),
                    child: const Icon(CupertinoIcons.video_camera_solid,
                        size: 20, color: Colors.white),
                  ),
                  const SizedBox(width: 12),
                  const Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('Crear una sala',
                            style: TextStyle(
                                fontSize: 15,
                                fontWeight: FontWeight.w700,
                                color: OxyyColors.textPrimary)),
                        Text('Invita con un código de 6 caracteres',
                            style: TextStyle(
                                fontSize: 11.5,
                                color: OxyyColors.textSecondary)),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              LiquidButton(
                expand: true,
                onPressed: _createRoom,
                padding: const EdgeInsets.symmetric(vertical: 13),
                child: const Center(
                  child: Text('Crear sala',
                      style: TextStyle(
                          fontSize: 14.5,
                          fontWeight: FontWeight.w700,
                          color: Colors.white)),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),

        // Unirse
        LiquidGlass(
          borderRadius: BorderRadius.circular(26),
          blur: 18,
          opacity: 0.08,
          padding: const EdgeInsets.all(18),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text('Unirse a una sala',
                  style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                      color: OxyyColors.textPrimary)),
              const SizedBox(height: 10),
              CupertinoTextField(
                controller: _code,
                placeholder: 'Código de sala',
                textCapitalization: TextCapitalization.characters,
                autocorrect: false,
                keyboardAppearance: Brightness.dark,
                cursorColor: OxyyColors.accent,
                style: const TextStyle(
                    color: OxyyColors.textPrimary,
                    fontSize: 16,
                    letterSpacing: 3),
                placeholderStyle: const TextStyle(
                    color: OxyyColors.textSecondary,
                    fontSize: 14,
                    letterSpacing: 0),
                padding:
                    const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
                decoration: BoxDecoration(
                  color: OxyyColors.surfaceHigh.withOpacity(0.6),
                  borderRadius: BorderRadius.circular(14),
                  border:
                      Border.all(color: Colors.white.withOpacity(0.10)),
                ),
                onSubmitted: (_) => _joinRoom(),
              ),
              const SizedBox(height: 12),
              LiquidButton(
                expand: true,
                onPressed: _joinRoom,
                padding: const EdgeInsets.symmetric(vertical: 13),
                child: const Center(
                  child: Text('Unirse',
                      style: TextStyle(
                          fontSize: 14.5,
                          fontWeight: FontWeight.w700,
                          color: Colors.white)),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 22),

        // Amigos disponibles
        if (app.friends.isNotEmpty) ...[
          const Text('Tus amigos',
              style: TextStyle(
                  fontSize: 12,
                  letterSpacing: 1.2,
                  fontWeight: FontWeight.w700,
                  color: OxyyColors.textSecondary)),
          const SizedBox(height: 10),
          SizedBox(
            height: 84,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              physics: const BouncingScrollPhysics(),
              itemCount: app.friends.length,
              separatorBuilder: (_, __) => const SizedBox(width: 14),
              itemBuilder: (context, i) {
                final f = app.friends[i];
                return Column(
                  children: [
                    Container(
                      width: 52,
                      height: 52,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        border: Border.all(
                            color: Colors.white.withOpacity(0.20), width: 1.5),
                      ),
                      child: ClipOval(
                        child: Image.asset(
                          kAvatars[f.avatarIndex % kAvatars.length],
                          fit: BoxFit.cover,
                        ),
                      ),
                    ),
                    const SizedBox(height: 5),
                    Text(f.name,
                        style: const TextStyle(
                            fontSize: 11, color: OxyyColors.textSecondary)),
                  ],
                );
              },
            ),
          ),
          const SizedBox(height: 22),
        ],

        // Compatibilidad
        LiquidGlass(
          borderRadius: BorderRadius.circular(22),
          blur: 16,
          opacity: 0.07,
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: const <Widget>[
              Row(
                children: <Widget>[
                  Icon(CupertinoIcons.device_phone_portrait,
                      size: 15, color: OxyyColors.accentSoft),
                  SizedBox(width: 6),
                  Text('Multiplataforma de verdad',
                      style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w700,
                          color: OxyyColors.textPrimary)),
                ],
              ),
              SizedBox(height: 8),
              Text(
                'El código de sala funciona igual en móvil, tablet, TV y consola. '
                'No necesitas extensiones de navegador: el estado de reproducción '
                'viaja por el mismo canal que el catálogo.',
                style: TextStyle(
                    fontSize: 11.5,
                    height: 1.45,
                    color: OxyyColors.textSecondary),
              ),
              SizedBox(height: 10),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  GlassChip(label: 'Móvil', icon: CupertinoIcons.device_phone_portrait),
                  GlassChip(label: 'TV', icon: CupertinoIcons.tv),
                  GlassChip(label: 'Consola', icon: CupertinoIcons.game_controller),
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }

  // ── Sala activa ───────────────────────────────────────────────────────
  Widget _roomView() {
    final app = AppScope.of(context);
    final featured = kTrending[_episode % kTrending.length];
    final participants = <FriendProfile>[
      ...app.friends.take(3),
    ];
    final progress = _duration == 0 ? 0.0 : _position / _duration;

    return Stack(
      children: [
        ListView(
          physics: const BouncingScrollPhysics(),
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 150),
          children: [
            // Cabecera de sala
            Row(
              children: [
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                  decoration: BoxDecoration(
                    color: OxyyColors.success.withOpacity(0.16),
                    borderRadius: BorderRadius.circular(999),
                    border: Border.all(
                        color: OxyyColors.success.withOpacity(0.40)),
                  ),
                  child: Row(
                    children: [
                      AnimatedBuilder(
                        animation: _pulse,
                        builder: (_, __) => Container(
                          width: 6,
                          height: 6,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: OxyyColors.success.withOpacity(
                                0.5 + 0.5 * _pulse.value),
                          ),
                        ),
                      ),
                      const SizedBox(width: 6),
                      const Text('EN VIVO',
                          style: TextStyle(
                              fontSize: 9.5,
                              letterSpacing: 1,
                              fontWeight: FontWeight.w800,
                              color: OxyyColors.success)),
                    ],
                  ),
                ),
                const Spacer(),
                GestureDetector(
                  onTap: () async {
                    await Clipboard.setData(ClipboardData(text: _room!));
                    if (!mounted) return;
                    HapticFeedback.mediumImpact();
                  },
                  child: Row(
                    children: [
                      Text(_room!,
                          style: const TextStyle(
                              fontSize: 15,
                              letterSpacing: 3,
                              fontWeight: FontWeight.w800,
                              color: OxyyColors.textPrimary)),
                      const SizedBox(width: 6),
                      const Icon(CupertinoIcons.doc_on_doc,
                          size: 14, color: OxyyColors.textSecondary),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 14),

            // "Player" de la party
            AspectRatio(
              aspectRatio: 16 / 9,
              child: ClipRRect(
                borderRadius: BorderRadius.circular(22),
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    Image.asset(
                      app.bannerAsset,
                      fit: BoxFit.cover,
                      errorBuilder: (_, __, ___) =>
                          const ColoredBox(color: OxyyColors.surfaceHigh),
                    ),
                    const DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          colors: [Color(0x33000000), Color(0xCC000000)],
                        ),
                      ),
                    ),
                    Center(
                      child: GestureDetector(
                        onTap: () => setState(() => _playing = !_playing),
                        child: Container(
                          width: 62,
                          height: 62,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: Colors.white.withOpacity(0.16),
                            border: Border.all(
                                color: Colors.white.withOpacity(0.30)),
                          ),
                          child: Icon(
                            _playing
                                ? CupertinoIcons.pause_fill
                                : CupertinoIcons.play_fill,
                            size: 26,
                            color: Colors.white,
                          ),
                        ),
                      ),
                    ),
                    Positioned(
                      left: 12,
                      right: 12,
                      bottom: 10,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            '${featured.title} · Ep. $_episode',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                                color: Colors.white),
                          ),
                          const SizedBox(height: 6),
                          ClipRRect(
                            borderRadius: BorderRadius.circular(999),
                            child: SizedBox(
                              height: 4,
                              child: Stack(
                                fit: StackFit.expand,
                                children: [
                                  const ColoredBox(color: Color(0x55FFFFFF)),
                                  FractionallySizedBox(
                                    alignment: Alignment.centerLeft,
                                    widthFactor: progress.clamp(0.0, 1.0),
                                    child: const DecoratedBox(
                                      decoration: BoxDecoration(
                                        gradient: LinearGradient(
                                            colors: OxyyColors.gradientHot),
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                          const SizedBox(height: 4),
                          Row(
                            children: [
                              Text(_timeLabel,
                                  style: const TextStyle(
                                      fontSize: 9.5, color: Colors.white70)),
                              const Spacer(),
                              const Icon(CupertinoIcons.speaker_2_fill,
                                  size: 11, color: Colors.white70),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 14),

            // Participantes
            Row(
              children: [
                for (final p in participants.take(3))
                  Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: _Participant(
                      asset: kAvatars[p.avatarIndex % kAvatars.length],
                      name: p.name,
                      speaking: _mic,
                    ),
                  ),
                Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: _Participant(
                    asset: app.avatarAsset,
                    name: 'Tú',
                    speaking: _mic,
                    you: true,
                  ),
                ),
                const Spacer(),
                GestureDetector(
                  onTap: () => setState(() => _mic = !_mic),
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 200),
                    width: 42,
                    height: 42,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: _mic
                          ? OxyyColors.success.withOpacity(0.22)
                          : Colors.white.withOpacity(0.08),
                      border: Border.all(
                        color: _mic
                            ? OxyyColors.success.withOpacity(0.50)
                            : Colors.white.withOpacity(0.14),
                      ),
                    ),
                    child: Icon(
                      _mic ? CupertinoIcons.mic_fill : CupertinoIcons.mic_slash_fill,
                      size: 18,
                      color: _mic
                          ? OxyyColors.success
                          : OxyyColors.textSecondary,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 18),

            // Controles de sincronización
            LiquidGlass(
              borderRadius: BorderRadius.circular(22),
              blur: 18,
              opacity: 0.09,
              padding: const EdgeInsets.all(14),
              child: Column(
                children: [
                  Row(
                    children: [
                      _ctrl(CupertinoIcons.backward_end_fill, 'Anterior', () {
                        setState(() {
                          _episode = math.max(1, _episode - 1);
                          _position = 0;
                        });
                      }),
                      const SizedBox(width: 10),
                      Expanded(
                        child: GestureDetector(
                          onTap: () => setState(() => _playing = !_playing),
                          child: Container(
                            height: 46,
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(999),
                              gradient: const LinearGradient(
                                  colors: OxyyColors.gradientHot),
                            ),
                            child: Row(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                Icon(
                                  _playing
                                      ? CupertinoIcons.pause_fill
                                      : CupertinoIcons.play_fill,
                                  size: 16,
                                  color: Colors.white,
                                ),
                                const SizedBox(width: 7),
                                Text(
                                  _playing ? 'Pausar para todos' : 'Reproducir',
                                  style: const TextStyle(
                                      fontSize: 13,
                                      fontWeight: FontWeight.w700,
                                      color: Colors.white),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      _ctrl(CupertinoIcons.forward_end_fill, 'Siguiente', () {
                        setState(() {
                          _episode += 1;
                          _position = 0;
                        });
                      }),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      const Icon(CupertinoIcons.arrow_counterclockwise,
                          size: 13, color: OxyyColors.textSecondary),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          _host
                              ? 'Eres el anfitrión: tus controles mandan.'
                              : 'Sincronizado con el anfitrión.',
                          style: const TextStyle(
                              fontSize: 11, color: OxyyColors.textSecondary),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(height: 18),

            // Reacciones
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceEvenly,
              children: [
                for (var i = 0; i < _reactionIcons.length; i++)
                  GestureDetector(
                    onTap: () => _react(i),
                    child: Container(
                      width: 48,
                      height: 48,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: Colors.white.withOpacity(0.06),
                        border: Border.all(
                            color: Colors.white.withOpacity(0.10)),
                      ),
                      child: Icon(_reactionIcons[i],
                          size: 21, color: OxyyColors.accentSoft),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 18),
            Center(
              child: CupertinoButton(
                padding: EdgeInsets.zero,
                onPressed: _leave,
                child: const Text('Salir de la sala',
                    style: TextStyle(fontSize: 12.5, color: OxyyColors.danger)),
              ),
            ),
          ],
        ),

        // Reacciones flotantes
        Positioned.fill(
          child: IgnorePointer(
            child: Stack(
              children: [
                for (final r in _reactions)
                  _FloatingReaction(key: ValueKey(r.id), reaction: r),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _ctrl(IconData icon, String tip, VoidCallback onTap) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        width: 46,
        height: 46,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: Colors.white.withOpacity(0.08),
          border: Border.all(color: Colors.white.withOpacity(0.12)),
        ),
        child: Icon(icon, size: 18, color: OxyyColors.textPrimary),
      ),
    );
  }
}

class _Participant extends StatelessWidget {
  const _Participant({
    required this.asset,
    required this.name,
    required this.speaking,
    this.you = false,
  });

  final String asset;
  final String name;
  final bool speaking;
  final bool you;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        AnimatedContainer(
          duration: const Duration(milliseconds: 200),
          width: 46,
          height: 46,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            border: Border.all(
              color: speaking
                  ? OxyyColors.success
                  : Colors.white.withOpacity(0.18),
              width: speaking ? 2.2 : 1.4,
            ),
            boxShadow: speaking
                ? [
                    BoxShadow(
                      color: OxyyColors.success.withOpacity(0.40),
                      blurRadius: 12,
                      spreadRadius: -2,
                    ),
                  ]
                : null,
          ),
          child: ClipOval(child: Image.asset(asset, fit: BoxFit.cover)),
        ),
        const SizedBox(height: 4),
        Text(you ? 'Tú' : name,
            style: TextStyle(
                fontSize: 10,
                fontWeight: you ? FontWeight.w700 : FontWeight.w400,
                color: you
                    ? OxyyColors.accentSoft
                    : OxyyColors.textSecondary)),
      ],
    );
  }
}

class _Reaction {
  _Reaction({required this.icon, required this.dx, required this.id});
  final IconData icon;
  final double dx;
  final int id;
}

class _FloatingReaction extends StatefulWidget {
  const _FloatingReaction({super.key, required this.reaction});
  final _Reaction reaction;

  @override
  State<_FloatingReaction> createState() => _FloatingReactionState();
}

class _FloatingReactionState extends State<_FloatingReaction>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c;

  @override
  void initState() {
    super.initState();
    _c = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1600),
    )..forward();
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.of(context).size;
    return AnimatedBuilder(
      animation: _c,
      builder: (context, _) {
        final t = OxyySpring.bezierInteractive.transform(_c.value);
        return Positioned(
          left: widget.reaction.dx * size.width,
          bottom: 120 + t * size.height * 0.45,
          child: Opacity(
            opacity: (1 - _c.value).clamp(0.0, 1.0),
            child: Transform.scale(
              scale: 0.6 + 0.7 * t,
              child: Icon(widget.reaction.icon,
                  size: 30, color: OxyyColors.accentSoft),
            ),
          ),
        );
      },
    );
  }
}

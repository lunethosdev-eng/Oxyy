// OXYY — Perfil compartido / "Match" de catálogo.
//
// Vincula tu perfil con el de tu pareja o amigos mediante un código de 6
// caracteres. La app cruza las listas pendientes y genera una fila con lo que
// ambos quieren ver. Todo funciona offline (el perfil del amigo se deriva de
// forma determinista del código, sin backend).
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart' show Colors;
import 'package:flutter/services.dart';

import '../data/catalog.dart';
import '../data/models.dart';
import '../state/app_state.dart';
import '../theme/oxyy_colors.dart';
import '../widgets/liquid_button.dart';
import '../widgets/liquid_glass.dart';
import '../widgets/oxyy_bits.dart';

class MatchScreen extends StatefulWidget {
  const MatchScreen({super.key});

  @override
  State<MatchScreen> createState() => _MatchScreenState();
}

class _MatchScreenState extends State<MatchScreen> {
  final _code = TextEditingController();
  String? _error;

  @override
  void dispose() {
    _code.dispose();
    super.dispose();
  }

  Future<void> _add() async {
    final c = _code.text.trim().toUpperCase();
    if (c.length < 4) {
      setState(() => _error = 'El código debe tener al menos 4 caracteres.');
      return;
    }
    final app = AppScope.of(context);
    if (c == app.myCode) {
      setState(() => _error = 'Ese es tu propio código.');
      return;
    }
    setState(() => _error = null);
    await app.addFriend(c);
    if (!mounted) return;
    _code.clear();
    FocusScope.of(context).unfocus();
  }

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final friends = app.friends;

    return CupertinoPageScaffold(
      backgroundColor: OxyyColors.bg,
      child: CustomScrollView(
        physics: const BouncingScrollPhysics(),
        slivers: [
          CupertinoSliverNavigationBar(
            backgroundColor: OxyyColors.bg.withOpacity(0.86),
            border: null,
            largeTitle: const Text('Match'),
            previousPageTitle: 'Inicio',
          ),
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 40),
            sliver: SliverList(
              delegate: SliverChildListDelegate([
                // ── Tu código ─────────────────────────────────────────
                LiquidGlass(
                  borderRadius: BorderRadius.circular(24),
                  blur: 22,
                  opacity: 0.12,
                  padding: const EdgeInsets.all(18),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text('Tu código',
                          style: TextStyle(
                              fontSize: 12,
                              letterSpacing: 1.2,
                              fontWeight: FontWeight.w700,
                              color: OxyyColors.textSecondary)),
                      const SizedBox(height: 8),
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              app.myCode,
                              style: const TextStyle(
                                fontSize: 30,
                                fontWeight: FontWeight.w900,
                                letterSpacing: 5,
                                color: OxyyColors.textPrimary,
                              ),
                            ),
                          ),
                          CupertinoButton(
                            padding: EdgeInsets.zero,
                            onPressed: () async {
                              await Clipboard.setData(
                                  ClipboardData(text: app.myCode));
                              if (!context.mounted) return;
                              HapticFeedback.mediumImpact();
                            },
                            child: Container(
                              width: 42,
                              height: 42,
                              decoration: BoxDecoration(
                                borderRadius: BorderRadius.circular(12),
                                color: OxyyColors.accent.withOpacity(0.18),
                                border: Border.all(
                                    color:
                                        OxyyColors.accent.withOpacity(0.40)),
                              ),
                              child: const Icon(CupertinoIcons.doc_on_doc,
                                  size: 17, color: OxyyColors.accentSoft),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 6),
                      const Text(
                        'Compártelo con tu pareja o amigos para que se vinculen.',
                        style: TextStyle(
                            fontSize: 11.5, color: OxyyColors.textSecondary),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 16),

                // ── Añadir amigo ──────────────────────────────────────
                LiquidGlass(
                  borderRadius: BorderRadius.circular(24),
                  blur: 18,
                  opacity: 0.08,
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text('Vincular un perfil',
                          style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w700,
                              color: OxyyColors.textPrimary)),
                      const SizedBox(height: 10),
                      CupertinoTextField(
                        controller: _code,
                        placeholder: 'Código de tu amigo',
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
                        padding: const EdgeInsets.symmetric(
                            horizontal: 14, vertical: 14),
                        decoration: BoxDecoration(
                          color: OxyyColors.surfaceHigh.withOpacity(0.6),
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(
                              color: Colors.white.withOpacity(0.10)),
                        ),
                        onSubmitted: (_) => _add(),
                      ),
                      if (_error != null) ...[
                        const SizedBox(height: 6),
                        Text(_error!,
                            style: const TextStyle(
                                fontSize: 11.5, color: OxyyColors.danger)),
                      ],
                      const SizedBox(height: 12),
                      LiquidButton(
                        expand: true,
                        onPressed: _add,
                        padding: const EdgeInsets.symmetric(vertical: 12),
                        child: const Center(
                          child: Text('Vincular',
                              style: TextStyle(
                                  fontSize: 14,
                                  fontWeight: FontWeight.w700,
                                  color: Colors.white)),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 24),

                if (friends.isEmpty)
                  _Empty()
                else ...[
                  const Text('Tus matches',
                      style: TextStyle(
                          fontSize: 12,
                          letterSpacing: 1.2,
                          fontWeight: FontWeight.w700,
                          color: OxyyColors.textSecondary)),
                  const SizedBox(height: 12),
                  for (final f in friends) ...[
                    _FriendCard(
                      match: app.matchWith(f),
                      onRemove: () => app.removeFriend(f.code),
                    ),
                    const SizedBox(height: 14),
                  ],
                ],
              ]),
            ),
          ),
        ],
      ),
    );
  }
}

class _Empty extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 40),
      child: Column(
        children: [
          Icon(CupertinoIcons.person_2,
              size: 40, color: OxyyColors.textSecondary.withOpacity(0.6)),
          const SizedBox(height: 12),
          const Text('Aún no tienes matches',
              style: TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w600,
                  color: OxyyColors.textPrimary)),
          const SizedBox(height: 4),
          const Text('Comparte tu código para empezar.',
              style: TextStyle(
                  fontSize: 12, color: OxyyColors.textSecondary)),
        ],
      ),
    );
  }
}

class _FriendCard extends StatelessWidget {
  const _FriendCard({required this.match, required this.onRemove});
  final CatalogMatch match;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    final f = match.friend;
    return LiquidGlass(
      borderRadius: BorderRadius.circular(24),
      blur: 20,
      opacity: 0.10,
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 46,
                height: 46,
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
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(f.name,
                        style: const TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w700,
                            color: OxyyColors.textPrimary)),
                    Text('${f.pending.length} pendientes · ${f.watched.length} vistas',
                        style: const TextStyle(
                            fontSize: 11, color: OxyyColors.textSecondary)),
                  ],
                ),
              ),
              StatRing(
                value: match.score,
                size: 52,
                stroke: 6,
                colors: OxyyColors.gradientCool,
                center: Text('${match.percent}%',
                    style: const TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w800,
                        color: OxyyColors.textPrimary)),
              ),
            ],
          ),
          const SizedBox(height: 14),
          if (match.shared.isNotEmpty) ...[
            const Text('En común',
                style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 1,
                    color: OxyyColors.accentSoft)),
            const SizedBox(height: 6),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final t in match.shared)
                  Container(
                    padding: const EdgeInsets.symmetric(
                        horizontal: 9, vertical: 4),
                    decoration: BoxDecoration(
                      color: OxyyColors.accent.withOpacity(0.16),
                      borderRadius: BorderRadius.circular(999),
                      border: Border.all(
                          color: OxyyColors.accent.withOpacity(0.32)),
                    ),
                    child: Text(t,
                        style: const TextStyle(
                            fontSize: 10.5, color: OxyyColors.textPrimary)),
                  ),
              ],
            ),
            const SizedBox(height: 12),
          ],
          if (match.onlyTheirs.isNotEmpty) ...[
            const Text('Sólo de tu amigo',
                style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 1,
                    color: OxyyColors.textSecondary)),
            const SizedBox(height: 6),
            Text(
              match.onlyTheirs.take(4).join(' · '),
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                  fontSize: 11.5, color: OxyyColors.textSecondary),
            ),
            const SizedBox(height: 12),
          ],
          Row(
            children: [
              const Icon(CupertinoIcons.person_badge_minus,
                  size: 14, color: OxyyColors.textSecondary),
              const SizedBox(width: 6),
              CupertinoButton(
                padding: EdgeInsets.zero,
                onPressed: onRemove,
                child: const Text('Desvincular',
                    style: TextStyle(
                        fontSize: 11.5, color: OxyyColors.danger)),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

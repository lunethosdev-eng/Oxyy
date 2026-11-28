// OXYY — Watch Party.
// La sala compartida requiere un servicio remoto para sincronizar usuarios,
// reproducción y voz. No se simulan salas locales ni participantes.
import 'package:flutter/cupertino.dart';

import '../theme/oxyy_colors.dart';
import '../widgets/liquid_glass.dart';

class PartyScreen extends StatelessWidget {
  const PartyScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return CupertinoPageScaffold(
      backgroundColor: OxyyColors.bg,
      child: CustomScrollView(
        physics: const BouncingScrollPhysics(),
        slivers: [
          CupertinoSliverNavigationBar(
            backgroundColor: OxyyColors.bg.withOpacity(0.86),
            border: null,
            largeTitle: const Text('Watch Party'),
          ),
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(20, 18, 20, 40),
            sliver: SliverToBoxAdapter(
              child: LiquidGlass(
                borderRadius: BorderRadius.circular(24),
                blur: 20,
                opacity: 0.10,
                padding: const EdgeInsets.all(22),
                child: Column(
                  children: [
                    const Icon(CupertinoIcons.person_2,
                        size: 44, color: OxyyColors.accentSoft),
                    const SizedBox(height: 14),
                    const Text(
                      'Watch Party aún no está conectado',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                          fontSize: 17,
                          fontWeight: FontWeight.w800,
                          color: OxyyColors.textPrimary),
                    ),
                    const SizedBox(height: 8),
                    const Text(
                      'Las salas, participantes, chat de voz y controles sincronizados necesitan un backend en tiempo real. Oxyy no creará códigos de sala ni mostrará actividad simulada mientras esa conexión no exista.',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                          fontSize: 12.5,
                          height: 1.5,
                          color: OxyyColors.textSecondary),
                    ),
                    const SizedBox(height: 16),
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 12, vertical: 8),
                      decoration: BoxDecoration(
                        color: OxyyColors.surfaceHigh.withOpacity(0.65),
                        borderRadius: BorderRadius.circular(999),
                        border: Border.all(
                            color: OxyyColors.separator.withOpacity(0.8)),
                      ),
                      child: const Text(
                        'Esperando conexión del servicio',
                        style: TextStyle(
                            fontSize: 11,
                            color: OxyyColors.textSecondary),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

// OXYY — Match. La vinculación requiere identidades y datos de catálogo
// proporcionados por un backend; no se generan perfiles locales por código.
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart' show Colors;

import '../theme/oxyy_colors.dart';
import '../widgets/liquid_glass.dart';

class MatchScreen extends StatelessWidget {
  const MatchScreen({super.key});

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
            largeTitle: const Text('Match'),
            previousPageTitle: 'Inicio',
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
                        size: 42, color: OxyyColors.accentSoft),
                    const SizedBox(height: 14),
                    const Text(
                      'Conexión social pendiente',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                          fontSize: 17, fontWeight: FontWeight.w800,
                          color: OxyyColors.textPrimary),
                    ),
                    const SizedBox(height: 8),
                    const Text(
                      'Match se activará cuando Oxyy tenga autenticación y un backend para validar códigos, perfiles y listas reales. No se crearán amigos ni porcentajes de compatibilidad ficticios.',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                          fontSize: 12.5, height: 1.5,
                          color: OxyyColors.textSecondary),
                    ),
                    const SizedBox(height: 16),
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 12, vertical: 8),
                      decoration: BoxDecoration(
                        color: Colors.white.withOpacity(0.06),
                        borderRadius: BorderRadius.circular(999),
                        border: Border.all(
                            color: Colors.white.withOpacity(0.10)),
                      ),
                      child: const Text(
                        'Sin perfiles vinculados',
                        style: TextStyle(
                            fontSize: 11, color: OxyyColors.textSecondary),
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

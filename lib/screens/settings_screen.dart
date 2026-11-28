import 'package:flutter/cupertino.dart';
import '../state/app_state.dart';
import '../theme/oxyy_colors.dart';
import '../widgets/glass_toggle.dart';
import '../widgets/liquid_glass.dart';

class SettingsScreen extends StatelessWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    return CupertinoPageScaffold(
      backgroundColor: OxyyColors.bg,
      navigationBar: const CupertinoNavigationBar(
        backgroundColor: Color(0xEE0A0A0C),
        middle: Text('Ajustes', style: TextStyle(color: OxyyColors.textPrimary)),
      ),
      child: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 24, 20, 40),
          children: [
            const Text('Apariencia', style: TextStyle(color: OxyyColors.textPrimary, fontSize: 22, fontWeight: FontWeight.w800)),
            const SizedBox(height: 6),
            const Text('Personaliza la experiencia de Oxyy.', style: TextStyle(color: OxyyColors.textSecondary, fontSize: 13)),
            const SizedBox(height: 20),
            LiquidGlass(
              borderRadius: BorderRadius.circular(18), blur: 16, opacity: 0.07,
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
              child: Column(children: [
                _SettingRow(title: 'Liquid Glass', subtitle: 'Activa una sola capa de cristal translúcido', value: app.liquidEnabled, onChanged: app.setLiquid),
                const SizedBox(
                  height: 1,
                  child: ColoredBox(color: OxyyColors.separator),
                ),
                _SettingRow(title: 'Reducir movimiento', subtitle: 'Reduce los efectos de resorte y transición', value: app.reduceMotion, onChanged: app.setReduceMotion),
              ]),
            ),
          ],
        ),
      ),
    );
  }
}

class _SettingRow extends StatelessWidget {
  const _SettingRow({required this.title, required this.subtitle, required this.value, required this.onChanged});
  final String title; final String subtitle; final bool value; final Future<void> Function(bool) onChanged;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 14),
    child: Row(children: [
      Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(title, style: const TextStyle(color: OxyyColors.textPrimary, fontWeight: FontWeight.w700, fontSize: 14)),
        const SizedBox(height: 3), Text(subtitle, style: const TextStyle(color: OxyyColors.textSecondary, fontSize: 11)),
      ])),
      GlassToggle(value: value, onChanged: (next) { onChanged(next); }),
    ]),
  );
}

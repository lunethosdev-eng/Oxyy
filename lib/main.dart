// OXYY — punto de entrada.
// ----------------------------------------------------------------------------
//  Este archivo es intencionalmente corto: sólo arranca la app, crea el estado
//  global y decide entre onboarding y shell. Toda la UI vive en lib/screens,
//  los widgets reutilizables en lib/widgets y el motor en lib/engine.
// ----------------------------------------------------------------------------
import 'package:flutter/cupertino.dart';
import 'package:flutter/services.dart';

import 'screens/main_shell.dart';
import 'screens/onboarding_screen.dart';
import 'state/app_state.dart';
import 'engine/oxyy_backend.dart';
import 'engine/downloader.dart';
import 'theme/oxyy_colors.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await SystemChrome.setPreferredOrientations(<DeviceOrientation>[
    DeviceOrientation.portraitUp,
  ]);
  SystemChrome.setSystemUIOverlayStyle(const SystemUiOverlayStyle(
    statusBarBrightness: Brightness.dark,
    statusBarIconBrightness: Brightness.light,
    systemNavigationBarColor: OxyyColors.bg,
    systemNavigationBarIconBrightness: Brightness.light,
  ));

  await OxyyBackend.initialize();
  await DownloadManager.instance.init();
  final state = AppState();
  await state.load();

  runApp(OxyyApp(state: state));
}

class OxyyApp extends StatefulWidget {
  const OxyyApp({super.key, required this.state});

  final AppState state;

  @override
  State<OxyyApp> createState() => _OxyyAppState();
}

class _OxyyAppState extends State<OxyyApp> {
  @override
  void dispose() {
    widget.state.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AppScope(
      state: widget.state,
      child: CupertinoApp(
        title: 'Oxyy',
        debugShowCheckedModeBanner: false,
        color: OxyyColors.bg,
        theme: const CupertinoThemeData(
          brightness: Brightness.dark,
          primaryColor: OxyyColors.accent,
          scaffoldBackgroundColor: OxyyColors.bg,
          barBackgroundColor: OxyyColors.bg,
          textTheme: CupertinoTextThemeData(
            textStyle: TextStyle(
              color: OxyyColors.textPrimary,
              fontSize: 15,
              decoration: TextDecoration.none,
            ),
            navLargeTitleTextStyle: TextStyle(
              color: OxyyColors.textPrimary,
              fontSize: 32,
              fontWeight: FontWeight.w800,
              letterSpacing: -0.6,
              decoration: TextDecoration.none,
            ),
            navTitleTextStyle: TextStyle(
              color: OxyyColors.textPrimary,
              fontSize: 17,
              fontWeight: FontWeight.w700,
              decoration: TextDecoration.none,
            ),
          ),
        ),
        home: const _Root(),
      ),
    );
  }
}

/// Decide qué mostrar y hace el cross-fade entre onboarding y shell.
class _Root extends StatelessWidget {
  const _Root();

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    return AnimatedSwitcher(
      duration: const Duration(milliseconds: 450),
      switchInCurve: Curves.easeOutCubic,
      switchOutCurve: Curves.easeInCubic,
      transitionBuilder: (child, animation) => FadeTransition(
        opacity: animation,
        child: ScaleTransition(
          scale: Tween<double>(begin: 0.985, end: 1).animate(animation),
          child: child,
        ),
      ),
      child: app.registered
          ? const MainShell(key: ValueKey<String>('shell'))
          : const OnboardingScreen(key: ValueKey<String>('onboarding')),
    );
  }
}

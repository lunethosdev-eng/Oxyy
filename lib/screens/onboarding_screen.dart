// OXYY — Onboarding rediseñado (2 pasos) con cristal líquido.
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart' show Colors, Divider;
import 'package:flutter/services.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../state/app_state.dart';
import '../data/catalog.dart';
import '../theme/motion.dart';
import '../theme/oxyy_colors.dart';
import '../widgets/liquid_button.dart';
import '../widgets/liquid_glass.dart';

class OnboardingScreen extends StatefulWidget {
  const OnboardingScreen({super.key});

  @override
  State<OnboardingScreen> createState() => _OnboardingScreenState();
}

class _OnboardingScreenState extends State<OnboardingScreen> {
  final _pc = PageController();
  final _user = TextEditingController();
  final _nick = TextEditingController();
  final _mail = TextEditingController();
  final _password = TextEditingController();
  bool _isLogin = false;
  int _page = 0;
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    _pc.dispose();
    _user.dispose();
    _nick.dispose();
    _mail.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final u = _user.text.trim();
    final n = _nick.text.trim();
    final e = _mail.text.trim();
    final password = _password.text;
    String? err;
    if (!_isLogin && u.length < 3) {
      err = 'El nombre de usuario debe tener al menos 3 caracteres.';
    } else if (!_isLogin && n.isEmpty) {
      err = 'Elige un nickname.';
    } else if (!RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(e)) {
      err = 'Introduce un correo electrónico válido.';
    } else if (password.length < 8) {
      err = 'La contraseña debe tener al menos 8 caracteres.';
    }
    if (err != null) {
      HapticFeedback.heavyImpact();
      setState(() => _error = err);
      return;
    }
    setState(() { _error = null; _saving = true; });
    try {
      final state = AppScope.of(context);
      if (_isLogin) {
        await state.signIn(email: e, password: password);
      } else {
        await state.register(username: u, nickname: n, email: e, password: password);
      }
    } catch (e) {
      if (mounted) setState(() => _error = e.toString().replaceFirst('Exception: ', ''));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _oauth(OAuthProvider provider) async {
    setState(() { _saving = true; _error = null; });
    try { await AppScope.of(context).signInWithProvider(provider); }
    catch (e) { if (mounted) setState(() => _error = e.toString()); }
    finally { if (mounted) setState(() => _saving = false); }
  }

  Future<void> _forgotPassword() async {
    final email = _mail.text.trim();
    if (!RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(email)) {
      setState(() => _error = 'Escribe primero tu correo para enviarte el enlace.');
      return;
    }
    setState(() { _saving = true; _error = null; });
    try {
      await AppScope.of(context).sendPasswordRecovery(email);
      if (mounted) setState(() => _error = 'Te enviamos un enlace de recuperación. Revisa tu correo.');
    } catch (e) { if (mounted) setState(() => _error = e.toString()); }
    finally { if (mounted) setState(() => _saving = false); }
  }

  Widget _wordmark() => Row(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          oxText('oxyy', size: 52, weight: FontWeight.w900, letterSpacing: -2),
          oxText('.', size: 52, weight: FontWeight.w900, color: OxyyColors.accent),
        ],
      );

  Widget _field(
    TextEditingController c,
    String hint,
    IconData icon, {
    TextInputType? type,
    TextInputAction action = TextInputAction.next,
    bool last = false,
    bool obscureText = false,
  }) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: CupertinoTextField(
        controller: c,
        placeholder: hint,
        keyboardType: type,
        textInputAction: action,
        autocorrect: false,
        obscureText: obscureText,
        keyboardAppearance: Brightness.dark,
        cursorColor: OxyyColors.accent,
        style: const TextStyle(color: OxyyColors.textPrimary, fontSize: 16),
        placeholderStyle:
            const TextStyle(color: OxyyColors.textSecondary, fontSize: 16),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 16),
        prefix: Padding(
          padding: const EdgeInsets.only(left: 14),
          child: Icon(icon, size: 20, color: OxyyColors.textSecondary),
        ),
        decoration: BoxDecoration(
          color: OxyyColors.surface.withOpacity(0.72),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: Colors.white.withOpacity(0.10)),
        ),
        onSubmitted: last ? (_) => _submit() : null,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return CupertinoPageScaffold(
      backgroundColor: OxyyColors.bg,
      child: Stack(
        children: [
          // Halo de fondo.
          Positioned(
            top: -120,
            left: -80,
            child: _Blob(color: OxyyColors.accent.withOpacity(0.22), size: 320),
          ),
          Positioned(
            bottom: -140,
            right: -90,
            child: _Blob(color: const Color(0xFF7A5CFF).withOpacity(0.18), size: 340),
          ),
          SafeArea(
            child: Column(
              children: [
                const SizedBox(height: 14),
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    for (var i = 0; i < 2; i++)
                      AnimatedContainer(
                        duration: const Duration(milliseconds: 300),
                        curve: Curves.easeOutCubic,
                        margin: const EdgeInsets.symmetric(horizontal: 3),
                        width: _page == i ? 22 : 7,
                        height: 7,
                        decoration: BoxDecoration(
                          color: _page == i
                              ? OxyyColors.accent
                              : OxyyColors.separator,
                          borderRadius: BorderRadius.circular(4),
                        ),
                      ),
                  ],
                ),
                Expanded(
                  child: PageView(
                    controller: _pc,
                    physics:
                        const PageScrollPhysics(parent: BouncingScrollPhysics()),
                    onPageChanged: (i) {
                      FocusScope.of(context).unfocus();
                      setState(() => _page = i);
                    },
                    children: [
                      _pageOne(),
                      _pageTwo(),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _pageOne() {
    return SingleChildScrollView(
      physics: const BouncingScrollPhysics(),
      padding: const EdgeInsets.symmetric(horizontal: 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const SizedBox(height: 40),
          _wordmark(),
          const SizedBox(height: 8),
          oxText('Anime, sin ruido.',
              size: 20,
              color: OxyyColors.textSecondary,
              weight: FontWeight.w500),
          const SizedBox(height: 34),
          LiquidGlass(
            borderRadius: BorderRadius.circular(28),
            blur: 26,
            opacity: 0.10,
            padding: const EdgeInsets.all(20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _feature(CupertinoIcons.sparkles, 'Catálogo curado',
                    'Sin banners de relleno, sin ruido. Sólo lo que importa.'),
                const SizedBox(height: 18),
                _feature(CupertinoIcons.play_rectangle_fill, 'Player Xuper',
                    'Brillo, volumen y seek con gestos. Bloqueo de pantalla incluido.'),
                const SizedBox(height: 18),
                _feature(CupertinoIcons.person_2_fill, 'Watch Party',
                    'Sincroniza episodios con amigos en móvil, TV y consola.'),
              ],
            ),
          ),
          const SizedBox(height: 30),
          LiquidButton(
            expand: true,
            onPressed: () => _pc.animateToPage(1,
                duration: const Duration(milliseconds: 420),
                curve: OxyySpring.bezierSpatial),
            child: const Center(
              child: Text('Continuar',
                  style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w700,
                      color: Colors.white)),
            ),
          ),
          const SizedBox(height: 40),
        ],
      ),
    );
  }

  Widget _pageTwo() {
    return SingleChildScrollView(
      physics: const BouncingScrollPhysics(),
      padding: const EdgeInsets.symmetric(horizontal: 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const SizedBox(height: 34),
          oxText(_isLogin ? 'Bienvenido de vuelta' : 'Crea tu perfil',
              size: 30, weight: FontWeight.w800, letterSpacing: -0.8),
          const SizedBox(height: 6),
          oxText(_isLogin ? 'Inicia sesión con tu cuenta compartida de Pokke.' : 'Usa tu cuenta de Supabase para Oxyy y Pokke.',
              size: 13.5, color: OxyyColors.textSecondary),
          const SizedBox(height: 26),
          if (!_isLogin) _field(_user, 'Nombre de usuario', CupertinoIcons.at),
          if (!_isLogin) _field(_nick, 'Nickname', CupertinoIcons.person),
          _field(_mail, 'Correo electrónico', CupertinoIcons.mail,
              type: TextInputType.emailAddress,
              action: TextInputAction.done,
              last: false),
          _field(_password, 'Contraseña (mínimo 8 caracteres)', CupertinoIcons.lock, action: TextInputAction.done, last: true, obscureText: true),
          if (!_isLogin) ...[
            const SizedBox(height: 10),
            const Text('Personaliza tu perfil', style: TextStyle(color: OxyyColors.textPrimary, fontSize: 14, fontWeight: FontWeight.w700)),
            const SizedBox(height: 5),
            const Text('Pack Mairimashita! Iruma-kun · Puedes cambiarlo después.', style: TextStyle(color: OxyyColors.textSecondary, fontSize: 11)),
            const SizedBox(height: 10),
            SizedBox(height: 64, child: ListView(scrollDirection: Axis.horizontal, children: [
              for (var i = 0; i < kAvatars.length; i++) GestureDetector(onTap: () => AppScope.of(context).setAvatar(i), child: Container(width: 58, height: 58, margin: const EdgeInsets.only(right: 10), decoration: BoxDecoration(shape: BoxShape.circle, border: Border.all(color: AppScope.of(context).avatarIndex == i ? OxyyColors.accent : OxyyColors.separator, width: 2)), child: ClipOval(child: Image.asset(kAvatars[i], fit: BoxFit.cover)))),
            ])),
            const SizedBox(height: 8),
            SizedBox(height: 62, child: ListView(scrollDirection: Axis.horizontal, children: [
              for (var i = 0; i < kBanners.length; i++) GestureDetector(onTap: () => AppScope.of(context).setBanner(i), child: Container(width: 112, height: 58, margin: const EdgeInsets.only(right: 9), decoration: BoxDecoration(borderRadius: BorderRadius.circular(10), border: Border.all(color: AppScope.of(context).bannerIndex == i ? OxyyColors.accent : OxyyColors.separator, width: 2)), child: ClipRRect(borderRadius: BorderRadius.circular(8), child: Image.asset(kBanners[i], fit: BoxFit.cover)))),
            ])),
          ],
          if (_error != null) ...[
            const SizedBox(height: 4),
            Row(
              children: [
                const Icon(CupertinoIcons.exclamationmark_circle,
                    size: 15, color: OxyyColors.danger),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(_error!,
                      style: const TextStyle(
                          fontSize: 12.5, color: OxyyColors.danger)),
                ),
              ],
            ),
          ],
          const SizedBox(height: 22),
          LiquidButton(
            expand: true,
            onPressed: _saving ? null : _submit,
            child: Center(
              child: _saving
                  ? const CupertinoActivityIndicator(color: Colors.white)
                  : Text(_isLogin ? 'Iniciar sesión' : 'Crear cuenta',
                      style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w700,
                          color: Colors.white)),
            ),
          ),
          const SizedBox(height: 10),
          Center(child: CupertinoButton(
            padding: EdgeInsets.zero,
            onPressed: () => setState(() { _isLogin = !_isLogin; _error = null; }),
            child: Text(_isLogin ? '¿No tienes cuenta? Crear una' : 'Ya tengo una cuenta · Iniciar sesión',
              style: const TextStyle(fontSize: 12.5, color: OxyyColors.accentSoft)),
          )),
          if (_isLogin) ...[
            Center(child: CupertinoButton(padding: EdgeInsets.zero, onPressed: _saving ? null : _forgotPassword, child: const Text('¿Olvidaste tu contraseña?', style: TextStyle(fontSize: 12, color: OxyyColors.accentSoft)))),
            const SizedBox(height: 4),
            Row(children: [const Expanded(child: Divider(color: OxyyColors.separator)), Padding(padding: const EdgeInsets.symmetric(horizontal: 10), child: Text('o continúa con', style: TextStyle(color: OxyyColors.textSecondary, fontSize: 10))), const Expanded(child: Divider(color: OxyyColors.separator))]),
            const SizedBox(height: 8),
            Row(children: [
              Expanded(child: CupertinoButton(color: OxyyColors.surfaceHigh, padding: const EdgeInsets.symmetric(vertical: 12), onPressed: _saving ? null : () => _oauth(OAuthProvider.google), child: const Text('Google', style: TextStyle(color: OxyyColors.textPrimary, fontSize: 13, fontWeight: FontWeight.w700)))),
              const SizedBox(width: 10),
              Expanded(child: CupertinoButton(color: OxyyColors.surfaceHigh, padding: const EdgeInsets.symmetric(vertical: 12), onPressed: _saving ? null : () => _oauth(OAuthProvider.apple), child: const Text('Apple', style: TextStyle(color: OxyyColors.textPrimary, fontSize: 13, fontWeight: FontWeight.w700)))),
            ]),
          ],
          const SizedBox(height: 14),
          Center(
            child: CupertinoButton(
              padding: EdgeInsets.zero,
              onPressed: () => _pc.animateToPage(0,
                  duration: const Duration(milliseconds: 380),
                  curve: OxyySpring.bezierSpatial),
              child: const Text('Atrás',
                  style: TextStyle(
                      fontSize: 13, color: OxyyColors.textSecondary)),
            ),
          ),
          const SizedBox(height: 30),
        ],
      ),
    );
  }

  Widget _feature(IconData icon, String title, String desc) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          width: 38,
          height: 38,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(12),
            gradient: const LinearGradient(colors: OxyyColors.gradientHot),
          ),
          child: Icon(icon, size: 19, color: Colors.white),
        ),
        const SizedBox(width: 13),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(title,
                  style: const TextStyle(
                      fontSize: 14.5,
                      fontWeight: FontWeight.w700,
                      color: OxyyColors.textPrimary)),
              const SizedBox(height: 2),
              Text(desc,
                  style: const TextStyle(
                      fontSize: 12,
                      height: 1.35,
                      color: OxyyColors.textSecondary)),
            ],
          ),
        ),
      ],
    );
  }
}

class _Blob extends StatelessWidget {
  const _Blob({required this.color, required this.size});
  final Color color;
  final double size;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        gradient: RadialGradient(colors: [color, color.withOpacity(0)]),
      ),
    );
  }
}

// ============================================================
// ЭКРАН ВХОДА / РЕГИСТРАЦИИ
// ============================================================

import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/services/auth_service.dart';
import '../../../core/services/music_preferences_service.dart';
import '../../../core/presentation/liquid_glass.dart';

class LoginScreen extends ConsumerStatefulWidget {
  final int initialTab;

  const LoginScreen({super.key, this.initialTab = 0});

  @override
  ConsumerState<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends ConsumerState<LoginScreen>
    with SingleTickerProviderStateMixin {
  late final TabController _tabs;
  final _loginEmail = TextEditingController();
  final _loginPass = TextEditingController();
  final _regEmail = TextEditingController();
  final _regName = TextEditingController();
  final _regPass = TextEditingController();
  final _regPass2 = TextEditingController();
  bool _loading = false;
  bool _obscure = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _tabs = TabController(
      length: 2,
      vsync: this,
      initialIndex: widget.initialTab.clamp(0, 1),
    );
    _tabs.addListener(() => setState(() => _error = null));
  }

  @override
  void didUpdateWidget(covariant LoginScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.initialTab != widget.initialTab) {
      _tabs.animateTo(widget.initialTab.clamp(0, 1));
    }
  }

  @override
  void dispose() {
    _tabs.dispose();
    for (final c in [_loginEmail, _loginPass, _regEmail, _regName, _regPass, _regPass2]) {
      c.dispose();
    }
    super.dispose();
  }

  String _getErrorMessage(dynamic data) {
    if (data is Map && data['detail'] != null) {
      return data['detail'].toString();
    }
    if (data is String && data.isNotEmpty) {
      try {
        final decoded = json.decode(data);
        if (decoded is Map && decoded['detail'] != null) {
          return decoded['detail'].toString();
        }
      } catch (_) {}
      return data;
    }
    return 'Ошибка соединения с сервером';
  }

  Future<void> _doLogin() async {
    setState(() { _loading = true; _error = null; });
    try {
      final user = await ref.read(authServiceProvider).login(
        email: _loginEmail.text.trim(),
        password: _loginPass.text,
      );
      final needsOnboarding = await ref
          .read(musicPreferencesServiceProvider)
          .needsOnboarding(userId: user.userId, token: user.token);
      ref.read(needsTasteOnboardingProvider.notifier).state = needsOnboarding;
      ref.read(forcedLogoutReasonProvider.notifier).state = null;
      ref.read(authUserProvider.notifier).state = user;
      if (mounted) {
        context.go(needsOnboarding ? '/taste-onboarding' : '/home');
      }
    } on DioException catch (e) {
      setState(() => _error = _getErrorMessage(e.response?.data));
    } catch (e) {
      setState(() => _error = 'Ошибка входа: $e');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _doRegister() async {
    final cleanEmail = _regEmail.text.trim().toLowerCase();
    if (cleanEmail.isEmpty) {
      setState(() => _error = 'Введите email адрес');
      return;
    }
    if (!RegExp(r'^[a-zA-Z0-9._%+-]+@[a-zA-Z0-9.-]+\.[a-zA-Z]{2,}$').hasMatch(cleanEmail)) {
      setState(() => _error = 'Введите корректный email адрес');
      return;
    }
    final cleanUsername = _regName.text.trim().replaceAll('@', '');
    if (cleanUsername.length < 3 || cleanUsername.length > 20) {
      setState(() => _error = 'Юзернейм должен быть от 3 до 20 символов');
      return;
    }
    if (!RegExp(r'^[a-zA-Z0-9_]+$').hasMatch(cleanUsername)) {
      setState(() => _error = 'Юзернейм может содержать только латинские буквы, цифры и _');
      return;
    }
    if (RegExp(r'^[0-9]+$').hasMatch(cleanUsername)) {
      setState(() => _error = 'Юзернейм должен содержать хотя бы одну букву');
      return;
    }
    if (_regPass.text.length < 6) {
      setState(() => _error = 'Пароль должен быть не менее 6 символов');
      return;
    }
    if (_regPass.text.toLowerCase() == cleanUsername.toLowerCase()) {
      setState(() => _error = 'Пароль не должен совпадать с юзернеймом');
      return;
    }
    if (_regPass.text != _regPass2.text) {
      setState(() => _error = 'Пароли не совпадают');
      return;
    }
    setState(() { _loading = true; _error = null; });
    try {
      final user = await ref.read(authServiceProvider).register(
        email: cleanEmail,
        username: cleanUsername,
        password: _regPass.text,
      );
      ref.read(needsTasteOnboardingProvider.notifier).state = true;
      ref.read(forcedLogoutReasonProvider.notifier).state = null;
      ref.read(authUserProvider.notifier).state = user;
      if (mounted) context.go('/taste-onboarding');
    } on DioException catch (e) {
      setState(() => _error = _getErrorMessage(e.response?.data));
    } catch (e) {
      setState(() => _error = 'Ошибка регистрации: $e');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFF060609),
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        elevation: 0,
        leadingWidth: 140,
        leading: TextButton.icon(
          onPressed: () => context.go('/welcome'),
          icon: const Icon(Icons.arrow_back_rounded, color: Colors.white70, size: 18),
          label: const Text('О сайте', style: TextStyle(color: Colors.white70, fontSize: 13.5)),
        ),
      ),
      body: LiquidBackground(
        child: SafeArea(
          child: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 420),
                child: LiquidGlassContainer(
                  borderRadius: 26,
                  blur: 24,
                  opacity: 0.72,
                  padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 26),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      // Логотип со светящимся градиентным кольцом
                      Container(
                        width: 60,
                        height: 60,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          gradient: const LinearGradient(
                            colors: [Color(0xFF7C4DFF), Color(0xFF00E5FF)],
                            begin: Alignment.topLeft,
                            end: Alignment.bottomRight,
                          ),
                          boxShadow: [
                            BoxShadow(
                              color: const Color(0xFF7C4DFF).withOpacity(0.4),
                              blurRadius: 20,
                              spreadRadius: 2,
                            ),
                          ],
                        ),
                        child: const Icon(Icons.music_note, size: 32, color: Colors.white),
                      ),
                      const SizedBox(height: 12),
                      const Text(
                        'MusicMatch',
                        style: TextStyle(
                          fontSize: 24,
                          fontWeight: FontWeight.bold,
                          color: Colors.white,
                          letterSpacing: 0.5,
                        ),
                      ),
                      const SizedBox(height: 4),
                      const Text(
                        'Музыка объединяет людей',
                        style: TextStyle(color: Colors.white54, fontSize: 13),
                      ),
                      if (ref.watch(forcedLogoutReasonProvider) != null) ...[
                        const SizedBox(height: 12),
                        Container(
                          width: double.infinity,
                          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                          decoration: BoxDecoration(
                            color: Colors.redAccent.withValues(alpha: 0.16),
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(color: Colors.redAccent.withValues(alpha: 0.6)),
                          ),
                          child: Row(
                            children: [
                              const Icon(Icons.gpp_bad_rounded, color: Colors.redAccent, size: 18),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  ref.watch(forcedLogoutReasonProvider)!,
                                  style: const TextStyle(color: Colors.white, fontSize: 12.5),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                      const SizedBox(height: 20),

                      // Вкладки (жидкое стекло)
                      LiquidGlassContainer(
                        height: 44,
                        borderRadius: 14,
                        blur: 16,
                        opacity: 0.5,
                        padding: const EdgeInsets.all(3),
                        child: TabBar(
                          controller: _tabs,
                          indicator: BoxDecoration(
                            borderRadius: BorderRadius.circular(11),
                            gradient: const LinearGradient(
                              colors: [Color(0xFF7C4DFF), Color(0xFF651FFF)],
                            ),
                            boxShadow: [
                              BoxShadow(
                                color: const Color(0xFF7C4DFF).withOpacity(0.35),
                                blurRadius: 10,
                                offset: const Offset(0, 2),
                              ),
                            ],
                          ),
                          indicatorSize: TabBarIndicatorSize.tab,
                          dividerColor: Colors.transparent,
                          labelColor: Colors.white,
                          labelStyle: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
                          unselectedLabelColor: Colors.white54,
                          unselectedLabelStyle: const TextStyle(fontSize: 13),
                          tabs: const [Tab(text: 'Войти'), Tab(text: 'Регистрация')],
                        ),
                      ),
                      const SizedBox(height: 18),

                      // Ошибка
                      if (_error != null)
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                          margin: const EdgeInsets.only(bottom: 14),
                          decoration: BoxDecoration(
                            color: Colors.red.withOpacity(0.15),
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(color: Colors.red.withOpacity(0.4)),
                          ),
                          child: Row(
                            children: [
                              const Icon(Icons.error_outline, color: Colors.redAccent, size: 18),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  _error!,
                                  style: const TextStyle(color: Colors.redAccent, fontSize: 12),
                                ),
                              ),
                            ],
                          ),
                        ),

                      // Формы
                      AnimatedSize(
                        duration: const Duration(milliseconds: 200),
                        child: SizedBox(
                          height: _tabs.index == 0 ? 204 : 388,
                          child: TabBarView(
                            controller: _tabs,
                            children: [
                              _LoginForm(
                                email: _loginEmail,
                                pass: _loginPass,
                                obscure: _obscure,
                                onObscure: () => setState(() => _obscure = !_obscure),
                                loading: _loading,
                                onSubmit: _doLogin,
                              ),
                              _RegisterForm(
                                email: _regEmail,
                                name: _regName,
                                pass: _regPass,
                                pass2: _regPass2,
                                obscure: _obscure,
                                onObscure: () => setState(() => _obscure = !_obscure),
                                loading: _loading,
                                onSubmit: _doRegister,
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

// -----------------------------------------------------------
class _LoginForm extends StatelessWidget {
  final TextEditingController email, pass;
  final bool obscure, loading;
  final VoidCallback onObscure, onSubmit;

  const _LoginForm({
    required this.email, required this.pass,
    required this.obscure, required this.loading,
    required this.onObscure, required this.onSubmit,
  });

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      padding: const EdgeInsets.only(top: 8),
      child: Column(
        children: [
          _Field(controller: email, label: 'Email или @юзернейм', icon: Icons.person_outline),
          const SizedBox(height: 12),
          _Field(controller: pass, label: 'Пароль', icon: Icons.lock_outline,
              obscure: obscure, suffix: IconButton(
                icon: Icon(obscure ? Icons.visibility_off : Icons.visibility, color: Colors.white38, size: 18),
                onPressed: onObscure,
              )),
          const SizedBox(height: 18),
          _SubmitBtn(label: 'Войти', loading: loading, onTap: onSubmit),
        ],
      ),
    );
  }
}

// -----------------------------------------------------------
class _RegisterForm extends StatelessWidget {
  final TextEditingController email, name, pass, pass2;
  final bool obscure, loading;
  final VoidCallback onObscure, onSubmit;

  const _RegisterForm({
    required this.email, required this.name,
    required this.pass, required this.pass2,
    required this.obscure, required this.loading,
    required this.onObscure, required this.onSubmit,
  });

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      padding: const EdgeInsets.only(top: 8),
      child: Column(
        children: [
          _Field(controller: email, label: 'Email', icon: Icons.email_outlined,
              keyboard: TextInputType.emailAddress),
          const SizedBox(height: 12),
          _Field(controller: name, label: 'Уникальный юзернейм (@username)', icon: Icons.alternate_email),
          const SizedBox(height: 12),
          _Field(controller: pass, label: 'Пароль (мин. 6 символов)', icon: Icons.lock_outline,
              obscure: obscure, suffix: IconButton(
                icon: Icon(obscure ? Icons.visibility_off : Icons.visibility, color: Colors.white38, size: 18),
                onPressed: onObscure,
              )),
          const SizedBox(height: 12),
          _Field(controller: pass2, label: 'Повторите пароль', icon: Icons.lock_outline,
              obscure: obscure),
          const SizedBox(height: 18),
          _SubmitBtn(label: 'Создать аккаунт', loading: loading, onTap: onSubmit),
          const SizedBox(height: 12),
          const Text(
            'Регистрируясь, вы соглашаетесь с тем,\nчто ваши сообщения зашифрованы E2E\nи не хранятся на серверах.',
            textAlign: TextAlign.center,
            style: TextStyle(color: Colors.white38, fontSize: 10),
          ),
        ],
      ),
    );
  }
}

// -----------------------------------------------------------
class _Field extends StatelessWidget {
  final TextEditingController controller;
  final String label;
  final IconData icon;
  final bool obscure;
  final TextInputType? keyboard;
  final Widget? suffix;

  const _Field({
    required this.controller,
    required this.label,
    required this.icon,
    this.obscure = false,
    this.keyboard,
    this.suffix,
  });

  @override
  Widget build(BuildContext context) {
    return TextField(
      controller: controller,
      obscureText: obscure,
      keyboardType: keyboard,
      style: const TextStyle(color: Colors.white, fontSize: 13),
      decoration: InputDecoration(
        labelText: label,
        labelStyle: const TextStyle(color: Colors.white60, fontSize: 12),
        prefixIcon: Icon(icon, color: Colors.white54, size: 18),
        suffixIcon: suffix,
        filled: true,
        isDense: true,
        fillColor: Colors.white.withOpacity(0.06),
        contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide(color: Colors.white.withOpacity(0.12)),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide(color: Colors.white.withOpacity(0.12)),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: const BorderSide(color: Color(0xFF00E5FF), width: 1.4),
        ),
      ),
    );
  }
}

// -----------------------------------------------------------
class _SubmitBtn extends StatelessWidget {
  final String label;
  final bool loading;
  final VoidCallback onTap;

  const _SubmitBtn({required this.label, required this.loading, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      height: 44,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(14),
        gradient: const LinearGradient(
          colors: [Color(0xFF7C4DFF), Color(0xFF00E5FF)],
          begin: Alignment.centerLeft,
          end: Alignment.centerRight,
        ),
        boxShadow: [
          BoxShadow(
            color: const Color(0xFF7C4DFF).withOpacity(0.35),
            blurRadius: 16,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(14),
          onTap: loading ? null : onTap,
          child: Center(
            child: loading
                ? const SizedBox(
                    width: 20,
                    height: 20,
                    child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2),
                  )
                : Text(
                    label,
                    style: const TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.bold,
                      color: Colors.white,
                      letterSpacing: 0.3,
                    ),
                  ),
          ),
        ),
      ),
    );
  }
}

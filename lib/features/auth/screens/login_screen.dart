// ============================================================
// ЭКРАН ВХОДА / РЕГИСТРАЦИИ
// ============================================================

import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/services/api_config.dart';
import '../../../core/services/auth_service.dart';
import '../../../core/widgets/server_settings_dialog.dart';

class LoginScreen extends ConsumerStatefulWidget {
  const LoginScreen({super.key});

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
    _tabs = TabController(length: 2, vsync: this);
    _tabs.addListener(() => setState(() => _error = null));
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
      ref.read(authUserProvider.notifier).state = user;
      if (mounted) context.go('/home');
    } on DioException catch (e) {
      setState(() => _error = _getErrorMessage(e.response?.data));
    } catch (e) {
      setState(() => _error = 'Ошибка входа: $e');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _doRegister() async {
    final cleanUsername = _regName.text.trim().replaceAll('@', '');
    if (cleanUsername.length < 3 || cleanUsername.length > 20) {
      setState(() => _error = 'Юзернейм должен быть от 3 до 20 символов');
      return;
    }
    if (!RegExp(r'^[a-zA-Z0-9_]+$').hasMatch(cleanUsername)) {
      setState(() => _error = 'Юзернейм может содержать только латинские буквы, цифры и _');
      return;
    }
    if (_regPass.text != _regPass2.text) {
      setState(() => _error = 'Пароли не совпадают');
      return;
    }
    setState(() { _loading = true; _error = null; });
    try {
      final user = await ref.read(authServiceProvider).register(
        email: _regEmail.text.trim(),
        username: cleanUsername,
        password: _regPass.text,
      );
      ref.read(authUserProvider.notifier).state = user;
      if (mounted) context.go('/home');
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
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        elevation: 0,
        actions: [
          IconButton(
            icon: const Icon(Icons.dns_outlined, size: 20, color: Colors.white60),
            tooltip: 'Подключение к серверу',
            onPressed: () => showServerSettingsDialog(context, ref),
          ),
        ],
      ),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 400),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20),
              child: Column(
                children: [
                  const SizedBox(height: 20),

                  // Логотип
                  const Icon(Icons.music_note, size: 44, color: Color(0xFF7C4DFF)),
                  const SizedBox(height: 4),
                  const Text(
                    'MusicMatch',
                    style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold, color: Colors.white),
                  ),
                  const Text(
                    'Музыка объединяет людей',
                    style: TextStyle(color: Colors.white54, fontSize: 12),
                  ),
                  const SizedBox(height: 18),

                  // Индикатор подключения к серверу
                  Consumer(
                    builder: (context, ref, _) {
                      final serverUrl = ref.watch(apiBaseUrlProvider);
                      final isRemoteHost = kIsWeb &&
                          Uri.base.host.isNotEmpty &&
                          Uri.base.host != 'localhost' &&
                          Uri.base.host != '127.0.0.1';
                      final isLocalUrl =
                          serverUrl.contains('localhost') || serverUrl.contains('127.0.0.1');
                      final needsConfig = isRemoteHost && isLocalUrl;

                      return Container(
                        margin: const EdgeInsets.only(bottom: 12),
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                        decoration: BoxDecoration(
                          color: needsConfig
                              ? Colors.amber.shade900.withValues(alpha: 0.25)
                              : const Color(0xFF7C4DFF).withValues(alpha: 0.12),
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(
                            color: needsConfig
                                ? Colors.amber.shade400
                                : const Color(0xFF7C4DFF).withValues(alpha: 0.3),
                          ),
                        ),
                        child: Row(
                          children: [
                            Icon(
                              needsConfig ? Icons.warning_amber_rounded : Icons.cloud_done_outlined,
                              size: 16,
                              color: needsConfig ? Colors.amber.shade300 : const Color(0xFF03DAC6),
                            ),
                            const SizedBox(width: 6),
                            Expanded(
                              child: Text(
                                needsConfig
                                    ? 'Укажите адрес бэкенда для входа'
                                    : 'Сервер: $serverUrl',
                                style: TextStyle(
                                  fontSize: 11,
                                  color: needsConfig ? Colors.amber.shade200 : Colors.white70,
                                ),
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                            GestureDetector(
                              onTap: () => showServerSettingsDialog(context, ref),
                              child: Text(
                                needsConfig ? 'Настроить' : 'Сменить',
                                style: const TextStyle(
                                  fontSize: 11,
                                  color: Color(0xFF03DAC6),
                                  fontWeight: FontWeight.bold,
                                  decoration: TextDecoration.underline,
                                ),
                              ),
                            ),
                          ],
                        ),
                      );
                    },
                  ),

                  // Вкладки
                  Container(
                    height: 40,
                    decoration: BoxDecoration(
                      color: const Color(0xFF1E1E2E),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: TabBar(
                      controller: _tabs,
                      indicator: BoxDecoration(
                        borderRadius: BorderRadius.circular(8),
                        color: const Color(0xFF7C4DFF),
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
                  const SizedBox(height: 16),

                  // Ошибка
                  if (_error != null)
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                      margin: const EdgeInsets.only(bottom: 12),
                      decoration: BoxDecoration(
                        color: Colors.red.withValues(alpha: 0.15),
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(color: Colors.red.withValues(alpha: 0.4)),
                      ),
                      child: Row(
                        children: [
                          const Icon(Icons.error_outline, color: Colors.red, size: 16),
                          const SizedBox(width: 8),
                          Expanded(child: Text(_error!, style: const TextStyle(color: Colors.red, fontSize: 12))),
                        ],
                      ),
                    ),

                  // Формы
                  Expanded(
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
                ],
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
      child: Column(
        children: [
          _Field(controller: email, label: 'Email или @юзернейм', icon: Icons.person_outline),
          const SizedBox(height: 10),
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
      child: Column(
        children: [
          _Field(controller: email, label: 'Email', icon: Icons.email_outlined,
              keyboard: TextInputType.emailAddress),
          const SizedBox(height: 10),
          _Field(controller: name, label: 'Уникальный юзернейм (@username)', icon: Icons.alternate_email),
          const SizedBox(height: 10),
          _Field(controller: pass, label: 'Пароль (мин. 6 символов)', icon: Icons.lock_outline,
              obscure: obscure, suffix: IconButton(
                icon: Icon(obscure ? Icons.visibility_off : Icons.visibility, color: Colors.white38, size: 18),
                onPressed: onObscure,
              )),
          const SizedBox(height: 10),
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
        labelStyle: const TextStyle(color: Colors.white54, fontSize: 12),
        prefixIcon: Icon(icon, color: Colors.white38, size: 18),
        suffixIcon: suffix,
        filled: true,
        isDense: true,
        fillColor: const Color(0xFF1E1E2E),
        contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(10),
          borderSide: BorderSide.none,
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(10),
          borderSide: const BorderSide(color: Color(0xFF7C4DFF)),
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
    return SizedBox(
      width: double.infinity,
      height: 42,
      child: ElevatedButton(
        onPressed: loading ? null : onTap,
        style: ElevatedButton.styleFrom(
          backgroundColor: const Color(0xFF7C4DFF),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
        ),
        child: loading
            ? const SizedBox(width: 18, height: 18,
                child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2))
            : Text(label, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600)),
      ),
    );
  }
}

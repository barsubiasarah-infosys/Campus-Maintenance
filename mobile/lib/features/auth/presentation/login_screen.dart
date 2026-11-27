import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/config/app_config.dart';
import '../../../../core/network/api_exception.dart';
import '../../../../core/theme/app_tokens.dart';
import '../application/session_controller.dart';
import '../application/session_state.dart';

/// Email and password sign-in screen for CampusFix mobile users.
class LoginScreen extends ConsumerStatefulWidget {
  const LoginScreen({super.key});

  @override
  ConsumerState<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends ConsumerState<LoginScreen> {
  final TextEditingController _emailController = TextEditingController();
  final TextEditingController _passwordController = TextEditingController();

  bool _obscurePassword = true;
  bool _isSubmitting = false;
  String? _emailError;
  String? _passwordError;
  String? _bannerMessage;
  bool _isNetworkFailure = false;

  @override
  void dispose() {
    _emailController.dispose();
    _passwordController.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_isSubmitting) {
      return;
    }

    final normalizedEmail = _emailController.text.trim().toLowerCase();
    final password = _passwordController.text;

    final emailError = normalizedEmail.isEmpty ? 'Email is required.' : null;
    final passwordError = password.isEmpty ? 'Password is required.' : null;

    if (emailError != null || passwordError != null) {
      setState(() {
        _emailError = emailError;
        _passwordError = passwordError;
        _bannerMessage = null;
        _isNetworkFailure = false;
      });
      return;
    }

    setState(() {
      _isSubmitting = true;
      _emailError = null;
      _passwordError = null;
      _bannerMessage = null;
      _isNetworkFailure = false;
    });

    ref.read(sessionControllerProvider.notifier).clearUnauthenticatedMessage();

    try {
      await ref
          .read(sessionControllerProvider.notifier)
          .login(email: normalizedEmail, password: password);
    } on ApiException catch (error) {
      if (!mounted) return;
      final serverEmailError = _firstFieldError(error.details, 'email');
      final serverPasswordError = _firstFieldError(error.details, 'password');
      final nonFieldError = _firstFieldError(error.details, 'non_field_errors');

      setState(() {
        _emailError = serverEmailError;
        _passwordError = serverPasswordError;
        _isNetworkFailure = error.isNetworkError;
        _bannerMessage = nonFieldError ?? error.message;
      });
    } on Object {
      if (!mounted) return;
      setState(() {
        _isNetworkFailure = false;
        _bannerMessage = ApiException.unknownErrorMessage;
      });
    } finally {
      if (mounted) {
        setState(() {
          _isSubmitting = false;
        });
      }
    }
  }

  static String? _firstFieldError(Map<String, dynamic> details, String field) {
    final value = details[field];
    if (value is String && value.trim().isNotEmpty) {
      return value.trim();
    }
    if (value is List) {
      for (final item in value) {
        if (item is String && item.trim().isNotEmpty) {
          return item.trim();
        }
      }
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final sessionState = ref.watch(sessionControllerProvider);
    final sessionNotice = sessionState is SessionUnauthenticated
        ? sessionState.infoMessage
        : null;

    final textTheme = Theme.of(context).textTheme;
    final tokens = context.tokens;

    return Scaffold(
      appBar: AppBar(
        title: const Text(AppConfig.appName),
        bottom: const PreferredSize(
          preferredSize: Size.fromHeight(AppSpacing.hairline),
          child: Divider(height: AppSpacing.hairline),
        ),
      ),
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
            padding: const EdgeInsets.all(AppSpacing.s16),
            child: Card(
              child: Padding(
                padding: const EdgeInsets.all(AppSpacing.s24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Container(
                      padding: const EdgeInsets.all(AppSpacing.s12),
                      decoration: BoxDecoration(
                        color: tokens.accentSoft,
                        borderRadius: BorderRadius.circular(AppRadii.control),
                      ),
                      child: Icon(
                        Icons.handyman_rounded,
                        color: tokens.accent,
                        size: AppSpacing.s24,
                      ),
                    ),
                    const SizedBox(height: AppSpacing.s16),
                    Text(AppConfig.appName, style: textTheme.headlineMedium),
                    const SizedBox(height: AppSpacing.s8),
                    Text(
                      'Campus Facility Maintenance and Service Request Management.',
                      style: textTheme.bodyMedium?.copyWith(
                        color: tokens.muted,
                      ),
                    ),
                    if (sessionNotice != null &&
                        _bannerMessage == null) ...<Widget>[
                      const SizedBox(height: AppSpacing.s16),
                      _InlineAlertBanner(
                        icon: Icons.info_outline_rounded,
                        message: sessionNotice,
                        colors: tokens.alertWarning,
                      ),
                    ],
                    if (_bannerMessage != null) ...<Widget>[
                      const SizedBox(height: AppSpacing.s16),
                      _InlineAlertBanner(
                        icon: _isNetworkFailure
                            ? Icons.wifi_off_rounded
                            : Icons.error_outline_rounded,
                        message: _bannerMessage!,
                        colors: tokens.alertDanger,
                      ),
                    ],
                    const SizedBox(height: AppSpacing.s20),
                    TextField(
                      key: const Key('login_email_field'),
                      controller: _emailController,
                      enabled: !_isSubmitting,
                      keyboardType: TextInputType.emailAddress,
                      textInputAction: TextInputAction.next,
                      autocorrect: false,
                      enableSuggestions: false,
                      onChanged: (_) {
                        if (_emailError != null) {
                          setState(() => _emailError = null);
                        }
                      },
                      decoration: InputDecoration(
                        labelText: 'Email',
                        hintText: 'name@campusfix.test',
                        errorText: _emailError,
                        errorMaxLines: 2,
                      ),
                    ),
                    const SizedBox(height: AppSpacing.s16),
                    TextField(
                      key: const Key('login_password_field'),
                      controller: _passwordController,
                      enabled: !_isSubmitting,
                      obscureText: _obscurePassword,
                      textInputAction: TextInputAction.done,
                      autocorrect: false,
                      enableSuggestions: false,
                      onChanged: (_) {
                        if (_passwordError != null) {
                          setState(() => _passwordError = null);
                        }
                      },
                      onSubmitted: (_) => _submit(),
                      decoration: InputDecoration(
                        labelText: 'Password',
                        errorText: _passwordError,
                        errorMaxLines: 2,
                        suffixIcon: IconButton(
                          key: const Key('login_toggle_password_visibility'),
                          tooltip: _obscurePassword
                              ? 'Show password'
                              : 'Hide password',
                          onPressed: _isSubmitting
                              ? null
                              : () {
                                  setState(() {
                                    _obscurePassword = !_obscurePassword;
                                  });
                                },
                          icon: Icon(
                            _obscurePassword
                                ? Icons.visibility_outlined
                                : Icons.visibility_off_outlined,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: AppSpacing.s24),
                    SizedBox(
                      width: double.infinity,
                      child: FilledButton(
                        key: const Key('login_submit_button'),
                        onPressed: _isSubmitting ? null : _submit,
                        child: _isSubmitting
                            ? Row(
                                mainAxisSize: MainAxisSize.min,
                                children: <Widget>[
                                  SizedBox(
                                    width: AppSpacing.s16,
                                    height: AppSpacing.s16,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2,
                                      color: tokens.surface,
                                    ),
                                  ),
                                  const SizedBox(width: AppSpacing.s8),
                                  const Flexible(child: Text('Signing in...')),
                                ],
                              )
                            : const Text('Sign in'),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _InlineAlertBanner extends StatelessWidget {
  const _InlineAlertBanner({
    required this.icon,
    required this.message,
    required this.colors,
  });

  final IconData icon;
  final String message;
  final TokenColorPair colors;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(AppSpacing.s12),
      decoration: BoxDecoration(
        color: colors.background,
        borderRadius: BorderRadius.circular(AppRadii.control),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Icon(icon, color: colors.foreground, size: AppSpacing.s20),
          const SizedBox(width: AppSpacing.s8),
          Expanded(
            child: Text(
              message,
              style: textTheme.bodyMedium?.copyWith(color: colors.foreground),
            ),
          ),
        ],
      ),
    );
  }
}

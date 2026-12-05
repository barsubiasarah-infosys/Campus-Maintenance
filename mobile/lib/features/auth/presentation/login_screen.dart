import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/config/app_config.dart';
import '../../../../core/network/api_client.dart';
import '../../../../core/network/api_exception.dart';
import '../../../../core/router/app_router.dart';
import '../../../../core/theme/app_tokens.dart';
import '../../../../core/widgets/app_text_field.dart';
import '../../../../core/widgets/offline_banner.dart';
import '../../../../core/widgets/primary_button.dart';
import '../application/session_controller.dart';
import '../application/session_state.dart';
import '../data/server_address_storage.dart';
import 'auth_form_widgets.dart';

/// Email and password sign-in screen for CampusFix mobile users.
class LoginScreen extends ConsumerStatefulWidget {
  const LoginScreen({super.key});

  @override
  ConsumerState<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends ConsumerState<LoginScreen> {
  final TextEditingController _emailController = TextEditingController();
  final TextEditingController _passwordController = TextEditingController();
  final TextEditingController _serverAddressController = TextEditingController(
    text: AppConfig.apiBaseUrl,
  );

  bool _isSubmitting = false;
  bool _serverAddressDirty = false;
  bool _isSavingServerAddress = false;
  String? _emailError;
  String? _passwordError;
  String? _bannerMessage;
  bool _isNetworkFailure = false;
  String? _serverAddressError;
  String? _serverAddressNotice;

  @override
  void initState() {
    super.initState();
    if (kDebugMode) {
      _loadInitialDebugServerAddress();
    }
  }

  Future<void> _loadInitialDebugServerAddress() async {
    if (!kDebugMode) {
      return;
    }
    final debugAllowed = AppConfig.isDebugOverrideActive(
      debugEnabled: ref.read(debugModeEnabledProvider),
    );
    if (!debugAllowed) {
      return;
    }

    final stored = await ref.read(serverAddressStorageProvider).readOverride();
    if (!mounted || _serverAddressDirty) {
      return;
    }
    final parsed = AppConfig.tryParseDebugServerOverride(
      stored,
      debugEnabled: debugAllowed,
    );
    if (parsed != null) {
      _serverAddressController.text = parsed.toString();
    }
  }

  @override
  void dispose() {
    _emailController.dispose();
    _passwordController.dispose();
    _serverAddressController.dispose();
    super.dispose();
  }

  Future<void> _saveDebugServerAddress() async {
    if (!kDebugMode || _isSavingServerAddress) {
      return;
    }
    final raw = _serverAddressController.text;
    final validationError = AppConfig.validateServerAddressInput(raw);
    if (validationError != null) {
      setState(() {
        _serverAddressError = validationError;
        _serverAddressNotice = null;
      });
      return;
    }

    final trimmed = raw.trim();
    setState(() {
      _isSavingServerAddress = true;
      _serverAddressError = null;
      _serverAddressNotice = null;
    });

    try {
      await ref.read(serverAddressStorageProvider).writeOverride(trimmed);
      ref.invalidate(activeApiBaseUrlProvider);
      if (!mounted) return;
      setState(() {
        _serverAddressController.text = trimmed;
        _serverAddressDirty = false;
        _serverAddressError = null;
        _serverAddressNotice = 'Server address saved.';
      });
    } on Object {
      if (!mounted) return;
      setState(() {
        _serverAddressError = 'Unable to save server address.';
        _serverAddressNotice = null;
      });
    } finally {
      if (mounted) {
        setState(() {
          _isSavingServerAddress = false;
        });
      }
    }
  }

  Future<void> _resetDebugServerAddress() async {
    if (!kDebugMode || _isSavingServerAddress) {
      return;
    }
    setState(() {
      _isSavingServerAddress = true;
      _serverAddressError = null;
      _serverAddressNotice = null;
    });

    try {
      await ref.read(serverAddressStorageProvider).clearOverride();
      ref.invalidate(activeApiBaseUrlProvider);
      if (!mounted) return;
      setState(() {
        _serverAddressController.text = AppConfig.apiBaseUrl;
        _serverAddressDirty = false;
        _serverAddressError = null;
        _serverAddressNotice = 'Reset to default server address.';
      });
    } finally {
      if (mounted) {
        setState(() {
          _isSavingServerAddress = false;
        });
      }
    }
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
      final serverEmailError = firstFieldError(error.details, 'email');
      final serverPasswordError = firstFieldError(error.details, 'password');
      final nonFieldError = firstFieldError(error.details, 'non_field_errors');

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

  @override
  Widget build(BuildContext context) {
    final sessionState = ref.watch(sessionControllerProvider);
    final sessionNotice = sessionState is SessionUnauthenticated
        ? sessionState.infoMessage
        : null;
    final showDebugServerField = AppConfig.isDebugOverrideActive(
      debugEnabled: ref.watch(debugModeEnabledProvider),
    );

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
        child: Column(
          children: <Widget>[
            const OfflineBanner(),
            Expanded(
              child: Center(
                child: SingleChildScrollView(
                  keyboardDismissBehavior:
                      ScrollViewKeyboardDismissBehavior.onDrag,
                  padding: const EdgeInsets.all(AppSpacing.s16),
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 520),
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
                                borderRadius: BorderRadius.circular(
                                  AppRadii.control,
                                ),
                              ),
                              child: Icon(
                                Icons.handyman_rounded,
                                color: tokens.accent,
                                size: AppSpacing.s24,
                              ),
                            ),
                            const SizedBox(height: AppSpacing.s16),
                            Text(
                              AppConfig.appName,
                              style: textTheme.headlineMedium,
                            ),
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
                              AuthInlineBanner(
                                icon: Icons.info_outline_rounded,
                                message: sessionNotice,
                                colors: tokens.alertWarning,
                              ),
                            ],
                            if (_bannerMessage != null) ...<Widget>[
                              const SizedBox(height: AppSpacing.s16),
                              AuthInlineBanner(
                                icon: _isNetworkFailure
                                    ? Icons.wifi_off_rounded
                                    : Icons.error_outline_rounded,
                                message: _bannerMessage!,
                                colors: tokens.alertDanger,
                              ),
                            ],
                            const SizedBox(height: AppSpacing.s20),
                            AppTextField(
                              textFieldKey: const Key('login_email_field'),
                              controller: _emailController,
                              enabled: !_isSubmitting,
                              label: 'Email',
                              hint: 'name@campusfix.test',
                              errorText: _emailError,
                              keyboardType: TextInputType.emailAddress,
                              textInputAction: TextInputAction.next,
                              autocorrect: false,
                              enableSuggestions: false,
                              onChanged: (_) {
                                if (_emailError != null) {
                                  setState(() => _emailError = null);
                                }
                              },
                            ),
                            const SizedBox(height: AppSpacing.s16),
                            AppTextField(
                              textFieldKey: const Key('login_password_field'),
                              obscureToggleKey: const Key(
                                'login_toggle_password_visibility',
                              ),
                              controller: _passwordController,
                              enabled: !_isSubmitting,
                              label: 'Password',
                              errorText: _passwordError,
                              obscureText: true,
                              textInputAction: TextInputAction.done,
                              autocorrect: false,
                              enableSuggestions: false,
                              onChanged: (_) {
                                if (_passwordError != null) {
                                  setState(() => _passwordError = null);
                                }
                              },
                              onSubmitted: (_) => _submit(),
                            ),
                            const SizedBox(height: AppSpacing.s24),
                            PrimaryButton(
                              key: const Key('login_submit_button'),
                              label: _isSubmitting
                                  ? 'Signing in...'
                                  : 'Sign in',
                              isLoading: _isSubmitting,
                              onPressed: _submit,
                            ),
                            const SizedBox(height: AppSpacing.s16),
                            Center(
                              child: Wrap(
                                alignment: WrapAlignment.center,
                                crossAxisAlignment: WrapCrossAlignment.center,
                                spacing: AppSpacing.s4,
                                children: <Widget>[
                                  Text(
                                    "Don't have an account?",
                                    style: textTheme.bodyMedium?.copyWith(
                                      color: tokens.muted,
                                    ),
                                  ),
                                  TextButton(
                                    key: const Key(
                                      'login_create_account_button',
                                    ),
                                    onPressed: _isSubmitting
                                        ? null
                                        : () => context.push(AppRoutes.signup),
                                    child: const Text('Create account'),
                                  ),
                                ],
                              ),
                            ),
                            if (kDebugMode && showDebugServerField) ...<Widget>[
                              const SizedBox(height: AppSpacing.s20),
                              const Divider(height: AppSpacing.hairline),
                              const SizedBox(height: AppSpacing.s16),
                              _DebugServerAddressSection(
                                controller: _serverAddressController,
                                enabled:
                                    !_isSubmitting && !_isSavingServerAddress,
                                errorText: _serverAddressError,
                                noticeText: _serverAddressNotice,
                                onChanged: (_) {
                                  _serverAddressDirty = true;
                                  if (_serverAddressError != null ||
                                      _serverAddressNotice != null) {
                                    setState(() {
                                      _serverAddressError = null;
                                      _serverAddressNotice = null;
                                    });
                                  }
                                },
                                onSave: _saveDebugServerAddress,
                                onReset: _resetDebugServerAddress,
                              ),
                            ],
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _DebugServerAddressSection extends StatelessWidget {
  const _DebugServerAddressSection({
    required this.controller,
    required this.enabled,
    required this.errorText,
    required this.noticeText,
    required this.onChanged,
    required this.onSave,
    required this.onReset,
  });

  final TextEditingController controller;
  final bool enabled;
  final String? errorText;
  final String? noticeText;
  final ValueChanged<String> onChanged;
  final VoidCallback onSave;
  final VoidCallback onReset;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final textTheme = Theme.of(context).textTheme;

    return Column(
      key: const Key('debug_server_address_section'),
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        AppTextField(
          textFieldKey: const Key('login_server_address_field'),
          controller: controller,
          enabled: enabled,
          label: 'Server address',
          hint: AppConfig.apiBaseUrl,
          errorText: errorText,
          keyboardType: TextInputType.url,
          textInputAction: TextInputAction.done,
          autocorrect: false,
          enableSuggestions: false,
          onChanged: onChanged,
          onSubmitted: (_) => onSave(),
        ),
        if (noticeText != null) ...<Widget>[
          const SizedBox(height: AppSpacing.s8),
          Text(
            noticeText!,
            style: textTheme.bodySmall?.copyWith(
              color: tokens.alertSuccess.foreground,
            ),
          ),
        ],
        const SizedBox(height: AppSpacing.s8),
        Wrap(
          spacing: AppSpacing.s8,
          runSpacing: AppSpacing.s8,
          children: <Widget>[
            OutlinedButton(
              key: const Key('login_server_address_save_button'),
              onPressed: enabled ? onSave : null,
              child: const Text('Save'),
            ),
            TextButton(
              key: const Key('login_server_address_reset_button'),
              onPressed: enabled ? onReset : null,
              child: const Text('Reset'),
            ),
          ],
        ),
      ],
    );
  }
}

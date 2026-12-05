import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/config/app_config.dart';
import '../../../../core/network/api_exception.dart';
import '../../../../core/router/app_router.dart';
import '../../../../core/theme/app_tokens.dart';
import '../../../../core/widgets/app_text_field.dart';
import '../../../../core/widgets/offline_banner.dart';
import '../../../../core/widgets/primary_button.dart';
import '../application/session_controller.dart';
import 'auth_form_widgets.dart';

/// Self-registration screen for creating a CampusFix requester account.
class SignupScreen extends ConsumerStatefulWidget {
  const SignupScreen({super.key});

  @override
  ConsumerState<SignupScreen> createState() => _SignupScreenState();
}

class _SignupScreenState extends ConsumerState<SignupScreen> {
  static final RegExp _emailPattern = RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$');

  final TextEditingController _firstNameController = TextEditingController();
  final TextEditingController _lastNameController = TextEditingController();
  final TextEditingController _emailController = TextEditingController();
  final TextEditingController _passwordController = TextEditingController();
  final TextEditingController _confirmPasswordController =
      TextEditingController();

  bool _isSubmitting = false;
  String? _firstNameError;
  String? _lastNameError;
  String? _emailError;
  String? _passwordError;
  String? _confirmPasswordError;
  String? _bannerMessage;
  bool _isNetworkFailure = false;

  @override
  void dispose() {
    _firstNameController.dispose();
    _lastNameController.dispose();
    _emailController.dispose();
    _passwordController.dispose();
    _confirmPasswordController.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_isSubmitting) {
      return;
    }

    final firstName = _firstNameController.text.trim();
    final lastName = _lastNameController.text.trim();
    final normalizedEmail = _emailController.text.trim().toLowerCase();
    final password = _passwordController.text;
    final confirmPassword = _confirmPasswordController.text;

    final firstNameError = firstName.isEmpty
        ? 'First name is required.'
        : (firstName.length > 150
              ? 'First name cannot exceed 150 characters.'
              : null);
    final lastNameError = lastName.isEmpty
        ? 'Last name is required.'
        : (lastName.length > 150
              ? 'Last name cannot exceed 150 characters.'
              : null);
    final String? emailError;
    if (normalizedEmail.isEmpty) {
      emailError = 'Email is required.';
    } else if (!_emailPattern.hasMatch(normalizedEmail)) {
      emailError = 'Enter a valid email address.';
    } else {
      emailError = null;
    }

    final String? passwordError;
    if (password.isEmpty) {
      passwordError = 'Password is required.';
    } else if (password.length < 8) {
      passwordError = 'Password must be at least 8 characters.';
    } else {
      passwordError = null;
    }

    final String? confirmPasswordError;
    if (confirmPassword.isEmpty) {
      confirmPasswordError = 'Please confirm your password.';
    } else if (confirmPassword != password) {
      confirmPasswordError = 'Passwords do not match.';
    } else {
      confirmPasswordError = null;
    }

    if (firstNameError != null ||
        lastNameError != null ||
        emailError != null ||
        passwordError != null ||
        confirmPasswordError != null) {
      setState(() {
        _firstNameError = firstNameError;
        _lastNameError = lastNameError;
        _emailError = emailError;
        _passwordError = passwordError;
        _confirmPasswordError = confirmPasswordError;
        _bannerMessage = null;
        _isNetworkFailure = false;
      });
      return;
    }

    setState(() {
      _isSubmitting = true;
      _firstNameError = null;
      _lastNameError = null;
      _emailError = null;
      _passwordError = null;
      _confirmPasswordError = null;
      _bannerMessage = null;
      _isNetworkFailure = false;
    });

    ref.read(sessionControllerProvider.notifier).clearUnauthenticatedMessage();

    try {
      await ref
          .read(sessionControllerProvider.notifier)
          .register(
            firstName: firstName,
            lastName: lastName,
            email: normalizedEmail,
            password: password,
            confirmPassword: confirmPassword,
          );
    } on ApiException catch (error) {
      if (!mounted) return;
      final serverFirstName = firstFieldError(error.details, 'first_name');
      final serverLastName = firstFieldError(error.details, 'last_name');
      final serverEmail = firstFieldError(error.details, 'email');
      final serverPassword = firstFieldError(error.details, 'password');
      final serverConfirmPassword = firstFieldError(
        error.details,
        'confirm_password',
      );
      final nonFieldError = firstFieldError(error.details, 'non_field_errors');

      setState(() {
        _firstNameError = serverFirstName;
        _lastNameError = serverLastName;
        _emailError = serverEmail;
        _passwordError = serverPassword;
        _confirmPasswordError = serverConfirmPassword;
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

  void _goToSignIn() {
    if (context.canPop()) {
      context.pop();
    } else {
      context.go(AppRoutes.login);
    }
  }

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final tokens = context.tokens;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Create account'),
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
                                Icons.person_add_alt_1_rounded,
                                color: tokens.accent,
                                size: AppSpacing.s24,
                              ),
                            ),
                            const SizedBox(height: AppSpacing.s16),
                            Text(
                              'Join ${AppConfig.appName}',
                              style: textTheme.headlineMedium,
                            ),
                            const SizedBox(height: AppSpacing.s8),
                            Text(
                              'Create a requester account to submit and track maintenance requests.',
                              style: textTheme.bodyMedium?.copyWith(
                                color: tokens.muted,
                              ),
                            ),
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
                              textFieldKey: const Key(
                                'signup_first_name_field',
                              ),
                              controller: _firstNameController,
                              enabled: !_isSubmitting,
                              label: 'First name',
                              hint: 'Elena',
                              errorText: _firstNameError,
                              textInputAction: TextInputAction.next,
                              onChanged: (_) {
                                if (_firstNameError != null) {
                                  setState(() => _firstNameError = null);
                                }
                              },
                            ),
                            const SizedBox(height: AppSpacing.s16),
                            AppTextField(
                              textFieldKey: const Key('signup_last_name_field'),
                              controller: _lastNameController,
                              enabled: !_isSubmitting,
                              label: 'Last name',
                              hint: 'Ramos',
                              errorText: _lastNameError,
                              textInputAction: TextInputAction.next,
                              onChanged: (_) {
                                if (_lastNameError != null) {
                                  setState(() => _lastNameError = null);
                                }
                              },
                            ),
                            const SizedBox(height: AppSpacing.s16),
                            AppTextField(
                              textFieldKey: const Key('signup_email_field'),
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
                              textFieldKey: const Key('signup_password_field'),
                              obscureToggleKey: const Key(
                                'signup_toggle_password_visibility',
                              ),
                              controller: _passwordController,
                              enabled: !_isSubmitting,
                              label: 'Password',
                              errorText: _passwordError,
                              obscureText: true,
                              textInputAction: TextInputAction.next,
                              autocorrect: false,
                              enableSuggestions: false,
                              onChanged: (_) {
                                if (_passwordError != null) {
                                  setState(() => _passwordError = null);
                                }
                              },
                            ),
                            const SizedBox(height: AppSpacing.s16),
                            AppTextField(
                              textFieldKey: const Key(
                                'signup_confirm_password_field',
                              ),
                              obscureToggleKey: const Key(
                                'signup_toggle_confirm_password_visibility',
                              ),
                              controller: _confirmPasswordController,
                              enabled: !_isSubmitting,
                              label: 'Confirm password',
                              errorText: _confirmPasswordError,
                              obscureText: true,
                              textInputAction: TextInputAction.done,
                              autocorrect: false,
                              enableSuggestions: false,
                              onChanged: (_) {
                                if (_confirmPasswordError != null) {
                                  setState(() => _confirmPasswordError = null);
                                }
                              },
                              onSubmitted: (_) => _submit(),
                            ),
                            const SizedBox(height: AppSpacing.s24),
                            PrimaryButton(
                              key: const Key('signup_submit_button'),
                              label: _isSubmitting
                                  ? 'Creating account...'
                                  : 'Create account',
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
                                    'Already have an account?',
                                    style: textTheme.bodyMedium?.copyWith(
                                      color: tokens.muted,
                                    ),
                                  ),
                                  TextButton(
                                    key: const Key('signup_sign_in_button'),
                                    onPressed: _isSubmitting
                                        ? null
                                        : _goToSignIn,
                                    child: const Text('Sign in'),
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
              ),
            ),
          ],
        ),
      ),
    );
  }
}

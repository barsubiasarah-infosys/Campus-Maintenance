import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/network/api_exception.dart';
import '../../../core/theme/app_tokens.dart';
import '../../../core/widgets/app_text_field.dart';
import '../../../core/widgets/offline_banner.dart';
import '../../../core/widgets/primary_button.dart';
import '../../auth/application/session_controller.dart';
import '../../auth/data/auth_repository.dart';
import '../../requests/application/requester_action_errors.dart';
import '../../requests/presentation/request_form_widgets.dart';

/// Screen for changing the authenticated user's password and rotating the
/// session token (`POST /api/v1/auth/change-password/`).
class ChangePasswordScreen extends ConsumerStatefulWidget {
  const ChangePasswordScreen({super.key});

  @override
  ConsumerState<ChangePasswordScreen> createState() =>
      _ChangePasswordScreenState();
}

class _ChangePasswordScreenState extends ConsumerState<ChangePasswordScreen> {
  final TextEditingController _oldPasswordController = TextEditingController();
  final TextEditingController _newPasswordController = TextEditingController();
  final TextEditingController _confirmPasswordController =
      TextEditingController();

  bool _isSubmitting = false;
  String? _oldPasswordError;
  String? _newPasswordError;
  String? _confirmPasswordError;
  String? _bannerMessage;

  @override
  void dispose() {
    _oldPasswordController.dispose();
    _newPasswordController.dispose();
    _confirmPasswordController.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_isSubmitting) return;

    final oldPassword = _oldPasswordController.text;
    final newPassword = _newPasswordController.text;
    final confirmPassword = _confirmPasswordController.text;

    final oldErr = oldPassword.isEmpty ? 'Enter your current password.' : null;
    final newErr = newPassword.isEmpty
        ? 'Enter a new password.'
        : (newPassword.length < 8
              ? 'New password must be at least 8 characters.'
              : null);
    final confirmErr = confirmPassword.isEmpty
        ? 'Confirm your new password.'
        : (confirmPassword != newPassword
              ? 'New passwords do not match.'
              : null);

    if (oldErr != null || newErr != null || confirmErr != null) {
      setState(() {
        _oldPasswordError = oldErr;
        _newPasswordError = newErr;
        _confirmPasswordError = confirmErr;
        _bannerMessage = null;
      });
      return;
    }

    setState(() {
      _isSubmitting = true;
      _oldPasswordError = null;
      _newPasswordError = null;
      _confirmPasswordError = null;
      _bannerMessage = null;
    });

    try {
      final rotated = await ref
          .read(authRepositoryProvider)
          .changePassword(
            oldPassword: oldPassword,
            newPassword: newPassword,
            confirmPassword: confirmPassword,
          );
      await ref
          .read(sessionControllerProvider.notifier)
          .applyRotatedToken(
            token: rotated.token,
            expiresAt: rotated.expiresAt,
          );
      if (!mounted) return;
      Navigator.of(context).maybePop(true);
    } on Object catch (error) {
      if (!mounted) return;
      String? serverOldErr;
      String? serverNewErr;
      String? serverConfirmErr;
      if (error is ApiException && error.code == 'validation_error') {
        serverOldErr = firstFieldValidationError(error.details, 'old_password');
        serverNewErr = firstFieldValidationError(error.details, 'new_password');
        serverConfirmErr = firstFieldValidationError(
          error.details,
          'confirm_password',
        );
      }
      final hasFieldErr =
          serverOldErr != null ||
          serverNewErr != null ||
          serverConfirmErr != null;

      setState(() {
        _isSubmitting = false;
        _oldPasswordError = serverOldErr;
        _newPasswordError = serverNewErr;
        _confirmPasswordError = serverConfirmErr;
        _bannerMessage = hasFieldErr
            ? (error is ApiException && error.message.trim().isNotEmpty
                  ? error.message.trim()
                  : null)
            : mapRequesterActionError(error);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Change password'),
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
              child: SingleChildScrollView(
                keyboardDismissBehavior:
                    ScrollViewKeyboardDismissBehavior.onDrag,
                padding: const EdgeInsets.all(AppSpacing.s16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    if (_bannerMessage != null) ...<Widget>[
                      RequestFormAlertBanner(
                        icon: Icons.error_outline_rounded,
                        message: _bannerMessage!,
                        colorPair: tokens.alertDanger,
                      ),
                      const SizedBox(height: AppSpacing.s16),
                    ],
                    RequestFormSectionCard(
                      title: 'Password security',
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: <Widget>[
                          AppTextField(
                            textFieldKey: const Key(
                              'change_password_old_field',
                            ),
                            obscureToggleKey: const Key(
                              'change_password_old_visibility',
                            ),
                            controller: _oldPasswordController,
                            label: 'Current password',
                            obscureText: true,
                            autocorrect: false,
                            enableSuggestions: false,
                            errorText: _oldPasswordError,
                            enabled: !_isSubmitting,
                            textInputAction: TextInputAction.next,
                            onChanged: (_) {
                              if (_oldPasswordError != null) {
                                setState(() => _oldPasswordError = null);
                              }
                            },
                          ),
                          const SizedBox(height: AppSpacing.s16),
                          AppTextField(
                            textFieldKey: const Key(
                              'change_password_new_field',
                            ),
                            obscureToggleKey: const Key(
                              'change_password_new_visibility',
                            ),
                            controller: _newPasswordController,
                            label: 'New password',
                            hint: 'At least 8 characters',
                            obscureText: true,
                            autocorrect: false,
                            enableSuggestions: false,
                            errorText: _newPasswordError,
                            enabled: !_isSubmitting,
                            textInputAction: TextInputAction.next,
                            onChanged: (_) {
                              if (_newPasswordError != null) {
                                setState(() => _newPasswordError = null);
                              }
                            },
                          ),
                          const SizedBox(height: AppSpacing.s16),
                          AppTextField(
                            textFieldKey: const Key(
                              'change_password_confirm_field',
                            ),
                            obscureToggleKey: const Key(
                              'change_password_confirm_visibility',
                            ),
                            controller: _confirmPasswordController,
                            label: 'Confirm new password',
                            obscureText: true,
                            autocorrect: false,
                            enableSuggestions: false,
                            errorText: _confirmPasswordError,
                            enabled: !_isSubmitting,
                            textInputAction: TextInputAction.done,
                            onChanged: (_) {
                              if (_confirmPasswordError != null) {
                                setState(() => _confirmPasswordError = null);
                              }
                            },
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: AppSpacing.s24),
                    PrimaryButton(
                      key: const Key('change_password_submit_button'),
                      label: _isSubmitting
                          ? 'Updating password...'
                          : 'Update password',
                      isLoading: _isSubmitting,
                      onPressed: _submit,
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

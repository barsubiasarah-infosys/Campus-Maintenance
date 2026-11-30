import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/theme/app_tokens.dart';
import '../../../../core/widgets/offline_banner.dart';
import '../../../../core/widgets/primary_button.dart';
import '../../auth/application/session_controller.dart';
import '../../auth/application/session_state.dart';
import '../../auth/domain/auth_user.dart';
import 'change_password_screen.dart';
import 'edit_profile_screen.dart';

/// Authenticated user profile screen with edit-profile (`PATCH /api/v1/auth/me/`),
/// change-password (`POST /api/v1/auth/change-password/`), and confirmed sign-out.
class ProfileScreen extends ConsumerWidget {
  const ProfileScreen({super.key});

  Future<void> _openEditProfile(BuildContext context, AuthUser user) async {
    final saved = await Navigator.of(context).push<bool>(
      MaterialPageRoute<bool>(
        builder: (_) => EditProfileScreen(initialUser: user),
      ),
    );
    if (!context.mounted) return;
    if (saved == true) {
      ScaffoldMessenger.maybeOf(context)
          ?.showSnackBar(const SnackBar(content: Text('Profile updated.')));
    }
  }

  Future<void> _openChangePassword(BuildContext context) async {
    final changed = await Navigator.of(context).push<bool>(
      MaterialPageRoute<bool>(builder: (_) => const ChangePasswordScreen()),
    );
    if (!context.mounted) return;
    if (changed == true) {
      ScaffoldMessenger.maybeOf(context)
          ?.showSnackBar(const SnackBar(content: Text('Password updated.')));
    }
  }

  Future<void> _confirmAndLogout(BuildContext context, WidgetRef ref) async {
    if (ref.read(sessionControllerProvider).isLoggingOut) {
      return;
    }

    final confirmed = await showDialog<bool>(
      context: context,
      useRootNavigator: false,
      builder: (dialogContext) {
        return AlertDialog(
          title: const Text('Sign out'),
          content: const Text(
            'Are you sure you want to sign out of CampusFix?',
          ),
          actions: <Widget>[
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              key: const Key('confirm_logout_button'),
              onPressed: () => Navigator.of(dialogContext).pop(true),
              child: const Text('Sign out'),
            ),
          ],
        );
      },
    );

    if (confirmed != true || !context.mounted) {
      return;
    }
    await ref.read(sessionControllerProvider.notifier).logout();
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final sessionState = ref.watch(sessionControllerProvider);
    final AuthUser? user = switch (sessionState) {
      SessionAuthenticated(:final user) => user,
      SessionUnknownRole(:final user) => user,
      _ => null,
    };

    final textTheme = Theme.of(context).textTheme;
    final tokens = context.tokens;
    final isLoggingOut = sessionState.isLoggingOut;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Profile'),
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
              child: user == null
                  ? const SizedBox.shrink()
                  : SingleChildScrollView(
                      padding: const EdgeInsets.all(AppSpacing.s16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: <Widget>[
                          Card(
                            child: Padding(
                              padding: const EdgeInsets.all(AppSpacing.s20),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: <Widget>[
                                  Row(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.center,
                                    children: <Widget>[
                                      Container(
                                        padding: const EdgeInsets.all(
                                          AppSpacing.s12,
                                        ),
                                        decoration: BoxDecoration(
                                          color: tokens.accentSoft,
                                          borderRadius: BorderRadius.circular(
                                            AppRadii.control,
                                          ),
                                        ),
                                        child: Icon(
                                          Icons.person_rounded,
                                          color: tokens.accent,
                                          size: AppSpacing.s24,
                                        ),
                                      ),
                                      const SizedBox(width: AppSpacing.s12),
                                      Expanded(
                                        child: Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: <Widget>[
                                            Text(
                                              user.fullName,
                                              style: textTheme.titleLarge,
                                            ),
                                            const SizedBox(
                                              height: AppSpacing.s4,
                                            ),
                                            Text(
                                              user.roleLabel,
                                              style: textTheme.bodyMedium
                                                  ?.copyWith(
                                                    color: tokens.muted,
                                                  ),
                                            ),
                                          ],
                                        ),
                                      ),
                                    ],
                                  ),
                                  const SizedBox(height: AppSpacing.s20),
                                  const Divider(height: AppSpacing.hairline),
                                  const SizedBox(height: AppSpacing.s16),
                                  _ProfileFieldRow(
                                    label: 'Email',
                                    value: user.email,
                                  ),
                                  const SizedBox(height: AppSpacing.s16),
                                  _ProfileFieldRow(
                                    label: 'Role',
                                    value: user.roleLabel,
                                  ),
                                  const SizedBox(height: AppSpacing.s16),
                                  _ProfileFieldRow(
                                    label: 'Department',
                                    value: user.department.isEmpty
                                        ? 'Not specified'
                                        : user.department,
                                  ),
                                  const SizedBox(height: AppSpacing.s16),
                                  _ProfileFieldRow(
                                    label: 'Phone',
                                    value: user.phone.isEmpty
                                        ? 'Not specified'
                                        : user.phone,
                                  ),
                                ],
                              ),
                            ),
                          ),
                          const SizedBox(height: AppSpacing.s16),
                          PrimaryButton(
                            key: const Key('profile_edit_button'),
                            label: 'Edit profile',
                            onPressed: isLoggingOut
                                ? null
                                : () => _openEditProfile(context, user),
                          ),
                          const SizedBox(height: AppSpacing.s12),
                          ConstrainedBox(
                            constraints: const BoxConstraints(
                              minHeight: AppSpacing.minTouchTarget,
                            ),
                            child: OutlinedButton.icon(
                              key: const Key('profile_change_password_button'),
                              onPressed: isLoggingOut
                                  ? null
                                  : () => _openChangePassword(context),
                              icon: Icon(
                                Icons.lock_outline_rounded,
                                size: AppSpacing.s20,
                                color: tokens.accent,
                              ),
                              label: Text(
                                'Change password',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: textTheme.labelLarge?.copyWith(
                                  color: tokens.text,
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(height: AppSpacing.s12),
                          ConstrainedBox(
                            constraints: const BoxConstraints(
                              minHeight: AppSpacing.minTouchTarget,
                            ),
                            child: OutlinedButton(
                              key: const Key('profile_sign_out_button'),
                              onPressed: isLoggingOut
                                  ? null
                                  : () => _confirmAndLogout(context, ref),
                              child: Text(
                                isLoggingOut ? 'Signing out...' : 'Sign out',
                              ),
                            ),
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

class _ProfileFieldRow extends StatelessWidget {
  const _ProfileFieldRow({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final tokens = context.tokens;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Text(
          label,
          style: textTheme.labelMedium?.copyWith(color: tokens.muted),
        ),
        const SizedBox(height: AppSpacing.s4),
        Text(value, style: textTheme.bodyLarge),
      ],
    );
  }
}

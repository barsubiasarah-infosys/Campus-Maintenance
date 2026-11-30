import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/config/app_config.dart';
import '../../../../core/theme/app_tokens.dart';
import '../../../../core/widgets/offline_banner.dart';
import '../application/session_controller.dart';
import '../application/session_state.dart';

/// Notice screen displayed when an `admin` account signs in on mobile.
class AdminNoticeScreen extends ConsumerWidget {
  const AdminNoticeScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final sessionState = ref.watch(sessionControllerProvider);
    final isLoggingOut = sessionState.isLoggingOut;
    final email = sessionState is SessionAuthenticated
        ? sessionState.user.email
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
        child: Column(
          children: <Widget>[
            const OfflineBanner(),
            Expanded(
              child: Center(
                child: SingleChildScrollView(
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
                                Icons.desktop_windows_rounded,
                                color: tokens.accent,
                                size: AppSpacing.s24,
                              ),
                            ),
                            const SizedBox(height: AppSpacing.s16),
                            Text(
                              'Administrator account',
                              style: textTheme.titleLarge,
                            ),
                            const SizedBox(height: AppSpacing.s8),
                            Text(
                              'Please use the web dashboard.',
                              style: textTheme.bodyLarge,
                            ),
                            if (email != null) ...<Widget>[
                              const SizedBox(height: AppSpacing.s8),
                              Text(
                                'Signed in as $email',
                                style: textTheme.bodyMedium?.copyWith(
                                  color: tokens.muted,
                                ),
                              ),
                            ],
                            const SizedBox(height: AppSpacing.s24),
                            SizedBox(
                              width: double.infinity,
                              child: OutlinedButton(
                                onPressed: isLoggingOut
                                    ? null
                                    : () => ref
                                          .read(
                                            sessionControllerProvider.notifier,
                                          )
                                          .logout(),
                                child: Text(
                                  isLoggingOut ? 'Signing out...' : 'Sign out',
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
          ],
        ),
      ),
    );
  }
}

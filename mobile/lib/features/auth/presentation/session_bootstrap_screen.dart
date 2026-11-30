import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/config/app_config.dart';
import '../../../../core/theme/app_tokens.dart';
import '../../../../core/widgets/offline_banner.dart';
import '../application/session_controller.dart';
import '../application/session_state.dart';

/// Startup gate displayed while stored credentials are validated or when
/// `/api/v1/auth/me/` fails with a recoverable network/server error.
class SessionBootstrapScreen extends ConsumerWidget {
  const SessionBootstrapScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final sessionState = ref.watch(sessionControllerProvider);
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
                    child: switch (sessionState) {
                      SessionCheckFailed(
                        :final message,
                        :final isRetrying,
                        :final loggingOut,
                      ) =>
                        Card(
                          child: Padding(
                            padding: const EdgeInsets.all(AppSpacing.s24),
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: <Widget>[
                                Container(
                                  padding: const EdgeInsets.all(AppSpacing.s12),
                                  decoration: BoxDecoration(
                                    color: tokens.alertWarning.background,
                                    borderRadius: BorderRadius.circular(
                                      AppRadii.control,
                                    ),
                                  ),
                                  child: Icon(
                                    Icons.wifi_off_rounded,
                                    color: tokens.alertWarning.foreground,
                                    size: AppSpacing.s24,
                                  ),
                                ),
                                const SizedBox(height: AppSpacing.s16),
                                Text(
                                  'Unable to verify your session',
                                  style: textTheme.titleLarge,
                                ),
                                const SizedBox(height: AppSpacing.s8),
                                Text(
                                  message,
                                  style: textTheme.bodyMedium?.copyWith(
                                    color: tokens.muted,
                                  ),
                                ),
                                const SizedBox(height: AppSpacing.s24),
                                SizedBox(
                                  width: double.infinity,
                                  child: FilledButton(
                                    onPressed: (isRetrying || loggingOut)
                                        ? null
                                        : () => ref
                                              .read(
                                                sessionControllerProvider
                                                    .notifier,
                                              )
                                              .retrySessionCheck(),
                                    child: isRetrying
                                        ? Row(
                                            mainAxisSize: MainAxisSize.min,
                                            children: <Widget>[
                                              SizedBox(
                                                width: AppSpacing.s16,
                                                height: AppSpacing.s16,
                                                child:
                                                    CircularProgressIndicator(
                                                      strokeWidth: 2,
                                                      color: tokens.surface,
                                                    ),
                                              ),
                                              const SizedBox(
                                                width: AppSpacing.s8,
                                              ),
                                              const Flexible(
                                                child: Text('Retrying...'),
                                              ),
                                            ],
                                          )
                                        : const Text('Retry'),
                                  ),
                                ),
                                const SizedBox(height: AppSpacing.s12),
                                SizedBox(
                                  width: double.infinity,
                                  child: OutlinedButton(
                                    onPressed: (isRetrying || loggingOut)
                                        ? null
                                        : () => ref
                                              .read(
                                                sessionControllerProvider
                                                    .notifier,
                                              )
                                              .logout(),
                                    child: const Text('Sign out'),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      _ => Card(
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
                              const SizedBox(height: AppSpacing.s20),
                              const Divider(height: AppSpacing.hairline),
                              const SizedBox(height: AppSpacing.s16),
                              Row(
                                children: <Widget>[
                                  Icon(
                                    Icons.hourglass_top_rounded,
                                    color: tokens.accent,
                                    size: AppSpacing.s16,
                                  ),
                                  const SizedBox(width: AppSpacing.s8),
                                  Expanded(
                                    child: Text(
                                      'Checking your session...',
                                      style: textTheme.bodyMedium?.copyWith(
                                        color: tokens.muted,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),
                      ),
                    },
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

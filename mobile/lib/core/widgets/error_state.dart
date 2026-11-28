import 'package:material_ui/material_ui.dart';

import '../theme/app_tokens.dart';

/// Centered recoverable error placeholder with a Retry button.
class ErrorState extends StatelessWidget {
  const ErrorState({super.key, required this.message, required this.onRetry});

  static const String genericMessage =
      'Something went wrong. Please try again.';

  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final textTheme = Theme.of(context).textTheme;
    final trimmed = message.trim();
    final displayMessage = trimmed.isEmpty ? genericMessage : trimmed;

    return Center(
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.s24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Container(
              padding: const EdgeInsets.all(AppSpacing.s16),
              decoration: BoxDecoration(
                color: tokens.alertDanger.background,
                shape: BoxShape.circle,
              ),
              child: Icon(
                Icons.error_outline_rounded,
                size: AppSpacing.s24,
                color: tokens.alertDanger.foreground,
              ),
            ),
            const SizedBox(height: AppSpacing.s16),
            Text(
              displayMessage,
              textAlign: TextAlign.center,
              style: textTheme.bodyMedium?.copyWith(color: tokens.text),
            ),
            const SizedBox(height: AppSpacing.s16),
            FilledButton(onPressed: onRetry, child: const Text('Retry')),
          ],
        ),
      ),
    );
  }
}

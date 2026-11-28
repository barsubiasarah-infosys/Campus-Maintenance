import 'package:material_ui/material_ui.dart';

import '../theme/app_tokens.dart';

/// Centered empty-list placeholder with a line icon, one-sentence message,
/// and an optional primary call-to-action button.
class EmptyState extends StatelessWidget {
  const EmptyState({
    super.key,
    required this.icon,
    required this.message,
    this.actionLabel,
    this.onAction,
  });

  final IconData icon;
  final String message;
  final String? actionLabel;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final textTheme = Theme.of(context).textTheme;
    final trimmedActionLabel = actionLabel?.trim();
    final hasAction =
        trimmedActionLabel != null &&
        trimmedActionLabel.isNotEmpty &&
        onAction != null;

    return Center(
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.s24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Container(
              padding: const EdgeInsets.all(AppSpacing.s16),
              decoration: BoxDecoration(
                color: tokens.accentSoft,
                shape: BoxShape.circle,
              ),
              child: Icon(icon, size: AppSpacing.s24, color: tokens.accent),
            ),
            const SizedBox(height: AppSpacing.s16),
            Text(
              message,
              textAlign: TextAlign.center,
              style: textTheme.bodyMedium?.copyWith(color: tokens.muted),
            ),
            if (hasAction) ...<Widget>[
              const SizedBox(height: AppSpacing.s16),
              FilledButton(
                onPressed: onAction,
                child: Text(trimmedActionLabel),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

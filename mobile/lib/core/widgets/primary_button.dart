import 'package:material_ui/material_ui.dart';

import '../theme/app_tokens.dart';

/// Full-width primary action button with loading indicator and screen-reader state.
class PrimaryButton extends StatelessWidget {
  const PrimaryButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.isLoading = false,
  });

  final String label;
  final VoidCallback? onPressed;
  final bool isLoading;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final disableAnimations =
        MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    final effectiveOnPressed = isLoading ? null : onPressed;

    return Semantics(
      container: true,
      button: true,
      enabled: effectiveOnPressed != null,
      label: isLoading ? 'Loading' : label,
      onTap: effectiveOnPressed,
      excludeSemantics: true,
      child: SizedBox(
        width: double.infinity,
        child: FilledButton(
          onPressed: effectiveOnPressed,
          style: FilledButton.styleFrom(
            minimumSize: const Size(double.infinity, AppSpacing.minTouchTarget),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(AppRadii.control),
            ),
          ),
          child: isLoading
              ? Row(
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    SizedBox(
                      width: AppSpacing.s16,
                      height: AppSpacing.s16,
                      child: CircularProgressIndicator(
                        value: disableAnimations ? 0.7 : null,
                        strokeWidth: 2,
                        color: tokens.muted,
                      ),
                    ),
                    const SizedBox(width: AppSpacing.s8),
                    Flexible(
                      child: Text(
                        label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ],
                )
              : Text(label, maxLines: 1, overflow: TextOverflow.ellipsis),
        ),
      ),
    );
  }
}

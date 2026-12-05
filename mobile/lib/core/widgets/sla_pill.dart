import 'package:material_ui/material_ui.dart';

import '../theme/app_tokens.dart';

/// Compact SLA state badge (`on_track`, `at_risk`, `overdue`, `met`, `breached`).
///
/// Renders nothing when [slaState] is null, blank, or `not_applicable`.
class SlaPill extends StatelessWidget {
  const SlaPill({super.key, required this.slaState});

  final String? slaState;

  static String? labelFor(String? rawState) {
    switch (rawState?.trim().toLowerCase()) {
      case 'overdue':
        return 'Overdue';
      case 'at_risk':
        return 'At risk';
      case 'on_track':
        return 'On track';
      case 'met':
        return 'SLA met';
      case 'breached':
        return 'SLA breached';
      default:
        return null;
    }
  }

  @override
  Widget build(BuildContext context) {
    final normalized = slaState?.trim().toLowerCase();
    final label = labelFor(normalized);
    if (normalized == null || label == null) {
      return const SizedBox.shrink();
    }

    final tokens = context.tokens;
    final colors = switch (normalized) {
      'overdue' || 'breached' => tokens.alertDanger,
      'at_risk' => tokens.statusUnderReview,
      'met' => tokens.statusCompleted,
      _ => tokens.statusAssigned,
    };
    final textTheme = Theme.of(context).textTheme;

    return Semantics(
      label: 'SLA: $label',
      child: Container(
        key: Key('sla_pill_$normalized'),
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.s8,
          vertical: AppSpacing.s4,
        ),
        decoration: BoxDecoration(
          color: colors.background,
          borderRadius: BorderRadius.circular(AppRadii.chip),
        ),
        child: Text(
          label,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: textTheme.labelMedium?.copyWith(
            color: colors.foreground,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
    );
  }
}

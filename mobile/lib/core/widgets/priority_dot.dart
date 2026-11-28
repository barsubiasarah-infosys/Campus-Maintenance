import 'package:material_ui/material_ui.dart';

import '../theme/app_tokens.dart';

/// Colored dot paired with an explicit priority text label.
class PriorityDot extends StatelessWidget {
  const PriorityDot({super.key, required this.priority});

  final String priority;

  /// Human-readable label for known priority values, or raw [priority] when unknown.
  static String labelFor(String priority) {
    switch (priority) {
      case 'low':
        return 'Low';
      case 'medium':
        return 'Medium';
      case 'high':
        return 'High';
      case 'urgent':
        return 'Urgent';
      default:
        return priority;
    }
  }

  static Color _colorFor(CampusFixTokens tokens, String priority) {
    switch (priority) {
      case 'low':
        return tokens.priorityLow;
      case 'medium':
        return tokens.priorityMedium;
      case 'high':
        return tokens.priorityHigh;
      case 'urgent':
        return tokens.priorityUrgent;
      default:
        return tokens.muted;
    }
  }

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final color = _colorFor(tokens, priority);
    final label = labelFor(priority);
    final textStyle = Theme.of(context).textTheme.labelMedium
        ?.copyWith(color: color);

    return Row(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        Container(
          width: AppSpacing.s8,
          height: AppSpacing.s8,
          decoration: BoxDecoration(color: color, shape: BoxShape.circle),
        ),
        const SizedBox(width: AppSpacing.s8),
        Flexible(
          child: Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: textStyle,
          ),
        ),
      ],
    );
  }
}

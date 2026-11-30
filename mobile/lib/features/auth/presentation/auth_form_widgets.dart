import 'package:material_ui/material_ui.dart';

import '../../../../core/theme/app_tokens.dart';

/// Extracts the first non-empty validation message for [field] from an API
/// `error.details` map.
String? firstFieldError(Map<String, dynamic> details, String field) {
  final value = details[field];
  if (value is String && value.trim().isNotEmpty) {
    return value.trim();
  }
  if (value is List) {
    for (final item in value) {
      if (item is String && item.trim().isNotEmpty) {
        return item.trim();
      }
    }
  }
  return null;
}

/// Shared inline status banner rendered inside authentication cards.
class AuthInlineBanner extends StatelessWidget {
  const AuthInlineBanner({
    super.key,
    required this.icon,
    required this.message,
    required this.colors,
  });

  final IconData icon;
  final String message;
  final TokenColorPair colors;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(AppSpacing.s12),
      decoration: BoxDecoration(
        color: colors.background,
        borderRadius: BorderRadius.circular(AppRadii.control),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Icon(icon, color: colors.foreground, size: AppSpacing.s20),
          const SizedBox(width: AppSpacing.s8),
          Expanded(
            child: Text(
              message,
              style: textTheme.bodyMedium?.copyWith(color: colors.foreground),
            ),
          ),
        ],
      ),
    );
  }
}

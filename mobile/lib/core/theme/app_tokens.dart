import 'package:material_ui/material_ui.dart';

abstract final class AppColors {
  static const Color background = Color(0xFFFAFAFA);
  static const Color surface = Color(0xFFFFFFFF);
  static const Color border = Color(0xFFE5E7EB);
  static const Color text = Color(0xFF111827);
  static const Color muted = Color(0xFF6B7280);
  static const Color accent = Color(0xFF4F46E5);
  static const Color accentSoft = Color(0xFFEEF2FF);
  static const Color success = Color(0xFF16A34A);
  static const Color warning = Color(0xFFD97706);
  static const Color danger = Color(0xFFDC2626);

  static const TokenColorPair statusSubmitted = TokenColorPair(
    background: Color(0xFFF3F4F6),
    foreground: Color(0xFF374151),
  );
  static const TokenColorPair statusUnderReview = TokenColorPair(
    background: Color(0xFFFEF3C7),
    foreground: Color(0xFF92400E),
  );
  static const TokenColorPair statusAssigned = TokenColorPair(
    background: Color(0xFFDBEAFE),
    foreground: Color(0xFF1E40AF),
  );
  static const TokenColorPair statusInProgress = TokenColorPair(
    background: Color(0xFFEDE9FE),
    foreground: Color(0xFF5B21B6),
  );
  static const TokenColorPair statusCompleted = TokenColorPair(
    background: Color(0xFFDCFCE7),
    foreground: Color(0xFF166534),
  );
  static const TokenColorPair statusClosed = TokenColorPair(
    background: Color(0xFFE2E8F0),
    foreground: Color(0xFF334155),
  );
  static const TokenColorPair statusCancelled = TokenColorPair(
    background: Color(0xFFF1F5F9),
    foreground: Color(0xFF475569),
  );
  static const TokenColorPair statusRejected = TokenColorPair(
    background: Color(0xFFFEE2E2),
    foreground: Color(0xFF991B1B),
  );

  static const TokenColorPair alertSuccess = TokenColorPair(
    background: Color(0xFFDCFCE7),
    foreground: Color(0xFF166534),
  );
  static const TokenColorPair alertWarning = TokenColorPair(
    background: Color(0xFFFEF3C7),
    foreground: Color(0xFF92400E),
  );
  static const TokenColorPair alertDanger = TokenColorPair(
    background: Color(0xFFFEE2E2),
    foreground: Color(0xFF991B1B),
  );

  static const Color priorityLow = Color(0xFF6B7280);
  static const Color priorityMedium = Color(0xFF2563EB);
  static const Color priorityHigh = Color(0xFFD97706);
  static const Color priorityUrgent = Color(0xFFDC2626);
}

@immutable
class TokenColorPair {
  const TokenColorPair({required this.background, required this.foreground});

  final Color background;
  final Color foreground;

  static TokenColorPair lerp(TokenColorPair a, TokenColorPair b, double t) {
    return TokenColorPair(
      background: Color.lerp(a.background, b.background, t) ?? b.background,
      foreground: Color.lerp(a.foreground, b.foreground, t) ?? b.foreground,
    );
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is TokenColorPair &&
        other.background == background &&
        other.foreground == foreground;
  }

  @override
  int get hashCode => Object.hash(background, foreground);
}

abstract final class AppRadii {
  static const double card = 12.0;
  static const double control = 10.0;
  static const double chip = 9999.0;
}

abstract final class AppSpacing {
  static const double s4 = 4.0;
  static const double s8 = 8.0;
  static const double s12 = 12.0;
  static const double s16 = 16.0;
  static const double s20 = 20.0;
  static const double s24 = 24.0;
  static const double s32 = 32.0;

  static const double hairline = 1.0;
  static const double minTouchTarget = 48.0;
}

abstract final class AppTypography {
  static const double size12 = 12.0;
  static const double size14 = 14.0;
  static const double size16 = 16.0;
  static const double size20 = 20.0;
  static const double size28 = 28.0;
}

abstract final class AppMotion {
  static const Duration fast = Duration(milliseconds: 150);
  static const Duration normal = Duration(milliseconds: 200);
}

@immutable
class CampusFixTokens extends ThemeExtension<CampusFixTokens> {
  const CampusFixTokens({
    required this.background,
    required this.surface,
    required this.border,
    required this.text,
    required this.muted,
    required this.accent,
    required this.accentSoft,
    required this.success,
    required this.warning,
    required this.danger,
    required this.statusSubmitted,
    required this.statusUnderReview,
    required this.statusAssigned,
    required this.statusInProgress,
    required this.statusCompleted,
    required this.statusClosed,
    this.statusCancelled = AppColors.statusCancelled,
    this.statusRejected = AppColors.statusRejected,
    required this.alertSuccess,
    required this.alertWarning,
    required this.alertDanger,
    required this.priorityLow,
    required this.priorityMedium,
    required this.priorityHigh,
    required this.priorityUrgent,
  });

  static const CampusFixTokens light = CampusFixTokens(
    background: AppColors.background,
    surface: AppColors.surface,
    border: AppColors.border,
    text: AppColors.text,
    muted: AppColors.muted,
    accent: AppColors.accent,
    accentSoft: AppColors.accentSoft,
    success: AppColors.success,
    warning: AppColors.warning,
    danger: AppColors.danger,
    statusSubmitted: AppColors.statusSubmitted,
    statusUnderReview: AppColors.statusUnderReview,
    statusAssigned: AppColors.statusAssigned,
    statusInProgress: AppColors.statusInProgress,
    statusCompleted: AppColors.statusCompleted,
    statusClosed: AppColors.statusClosed,
    statusCancelled: AppColors.statusCancelled,
    statusRejected: AppColors.statusRejected,
    alertSuccess: AppColors.alertSuccess,
    alertWarning: AppColors.alertWarning,
    alertDanger: AppColors.alertDanger,
    priorityLow: AppColors.priorityLow,
    priorityMedium: AppColors.priorityMedium,
    priorityHigh: AppColors.priorityHigh,
    priorityUrgent: AppColors.priorityUrgent,
  );

  final Color background;
  final Color surface;
  final Color border;
  final Color text;
  final Color muted;
  final Color accent;
  final Color accentSoft;
  final Color success;
  final Color warning;
  final Color danger;

  final TokenColorPair statusSubmitted;
  final TokenColorPair statusUnderReview;
  final TokenColorPair statusAssigned;
  final TokenColorPair statusInProgress;
  final TokenColorPair statusCompleted;
  final TokenColorPair statusClosed;
  final TokenColorPair statusCancelled;
  final TokenColorPair statusRejected;

  final TokenColorPair alertSuccess;
  final TokenColorPair alertWarning;
  final TokenColorPair alertDanger;

  final Color priorityLow;
  final Color priorityMedium;
  final Color priorityHigh;
  final Color priorityUrgent;

  TokenColorPair statusPair(String status) {
    switch (status) {
      case 'submitted':
        return statusSubmitted;
      case 'under_review':
        return statusUnderReview;
      case 'assigned':
        return statusAssigned;
      case 'in_progress':
        return statusInProgress;
      case 'completed':
        return statusCompleted;
      case 'closed':
        return statusClosed;
      case 'cancelled':
        return statusCancelled;
      case 'rejected':
        return statusRejected;
      default:
        return statusSubmitted;
    }
  }

  Color priorityColor(String priority) {
    switch (priority) {
      case 'low':
        return priorityLow;
      case 'medium':
        return priorityMedium;
      case 'high':
        return priorityHigh;
      case 'urgent':
        return priorityUrgent;
      default:
        return priorityMedium;
    }
  }

  @override
  CampusFixTokens copyWith({
    Color? background,
    Color? surface,
    Color? border,
    Color? text,
    Color? muted,
    Color? accent,
    Color? accentSoft,
    Color? success,
    Color? warning,
    Color? danger,
    TokenColorPair? statusSubmitted,
    TokenColorPair? statusUnderReview,
    TokenColorPair? statusAssigned,
    TokenColorPair? statusInProgress,
    TokenColorPair? statusCompleted,
    TokenColorPair? statusClosed,
    TokenColorPair? statusCancelled,
    TokenColorPair? statusRejected,
    TokenColorPair? alertSuccess,
    TokenColorPair? alertWarning,
    TokenColorPair? alertDanger,
    Color? priorityLow,
    Color? priorityMedium,
    Color? priorityHigh,
    Color? priorityUrgent,
  }) {
    return CampusFixTokens(
      background: background ?? this.background,
      surface: surface ?? this.surface,
      border: border ?? this.border,
      text: text ?? this.text,
      muted: muted ?? this.muted,
      accent: accent ?? this.accent,
      accentSoft: accentSoft ?? this.accentSoft,
      success: success ?? this.success,
      warning: warning ?? this.warning,
      danger: danger ?? this.danger,
      statusSubmitted: statusSubmitted ?? this.statusSubmitted,
      statusUnderReview: statusUnderReview ?? this.statusUnderReview,
      statusAssigned: statusAssigned ?? this.statusAssigned,
      statusInProgress: statusInProgress ?? this.statusInProgress,
      statusCompleted: statusCompleted ?? this.statusCompleted,
      statusClosed: statusClosed ?? this.statusClosed,
      statusCancelled: statusCancelled ?? this.statusCancelled,
      statusRejected: statusRejected ?? this.statusRejected,
      alertSuccess: alertSuccess ?? this.alertSuccess,
      alertWarning: alertWarning ?? this.alertWarning,
      alertDanger: alertDanger ?? this.alertDanger,
      priorityLow: priorityLow ?? this.priorityLow,
      priorityMedium: priorityMedium ?? this.priorityMedium,
      priorityHigh: priorityHigh ?? this.priorityHigh,
      priorityUrgent: priorityUrgent ?? this.priorityUrgent,
    );
  }

  @override
  CampusFixTokens lerp(ThemeExtension<CampusFixTokens>? other, double t) {
    if (other is! CampusFixTokens) return this;
    return CampusFixTokens(
      background: Color.lerp(background, other.background, t) ?? background,
      surface: Color.lerp(surface, other.surface, t) ?? surface,
      border: Color.lerp(border, other.border, t) ?? border,
      text: Color.lerp(text, other.text, t) ?? text,
      muted: Color.lerp(muted, other.muted, t) ?? muted,
      accent: Color.lerp(accent, other.accent, t) ?? accent,
      accentSoft: Color.lerp(accentSoft, other.accentSoft, t) ?? accentSoft,
      success: Color.lerp(success, other.success, t) ?? success,
      warning: Color.lerp(warning, other.warning, t) ?? warning,
      danger: Color.lerp(danger, other.danger, t) ?? danger,
      statusSubmitted: TokenColorPair.lerp(
        statusSubmitted,
        other.statusSubmitted,
        t,
      ),
      statusUnderReview: TokenColorPair.lerp(
        statusUnderReview,
        other.statusUnderReview,
        t,
      ),
      statusAssigned: TokenColorPair.lerp(
        statusAssigned,
        other.statusAssigned,
        t,
      ),
      statusInProgress: TokenColorPair.lerp(
        statusInProgress,
        other.statusInProgress,
        t,
      ),
      statusCompleted: TokenColorPair.lerp(
        statusCompleted,
        other.statusCompleted,
        t,
      ),
      statusClosed: TokenColorPair.lerp(statusClosed, other.statusClosed, t),
      statusCancelled: TokenColorPair.lerp(
        statusCancelled,
        other.statusCancelled,
        t,
      ),
      statusRejected: TokenColorPair.lerp(
        statusRejected,
        other.statusRejected,
        t,
      ),
      alertSuccess: TokenColorPair.lerp(alertSuccess, other.alertSuccess, t),
      alertWarning: TokenColorPair.lerp(alertWarning, other.alertWarning, t),
      alertDanger: TokenColorPair.lerp(alertDanger, other.alertDanger, t),
      priorityLow: Color.lerp(priorityLow, other.priorityLow, t) ?? priorityLow,
      priorityMedium:
          Color.lerp(priorityMedium, other.priorityMedium, t) ?? priorityMedium,
      priorityHigh:
          Color.lerp(priorityHigh, other.priorityHigh, t) ?? priorityHigh,
      priorityUrgent:
          Color.lerp(priorityUrgent, other.priorityUrgent, t) ?? priorityUrgent,
    );
  }
}

extension CampusFixThemeContext on BuildContext {
  CampusFixTokens get tokens =>
      Theme.of(this).extension<CampusFixTokens>() ?? CampusFixTokens.light;
}

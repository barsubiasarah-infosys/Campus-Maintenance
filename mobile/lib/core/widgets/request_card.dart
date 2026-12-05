import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../theme/app_tokens.dart';
import 'priority_dot.dart';
import 'sla_pill.dart';
import 'status_chip.dart';

/// Summary card for a maintenance service request built from plain values.
class RequestCard extends StatelessWidget {
  const RequestCard({
    super.key,
    required this.reference,
    required this.title,
    required this.locationText,
    required this.status,
    required this.priority,
    required this.createdAt,
    this.categoryName,
    this.slaState,
    this.requesterName,
    this.createdAgoText,
    this.onTap,
  });

  static const Duration _manilaOffset = Duration(hours: 8);
  static final DateFormat _manilaDateFormat = DateFormat('d MMM yyyy', 'en_US');

  final String reference;
  final String title;
  final String locationText;
  final String status;
  final String priority;
  final DateTime createdAt;
  final String? categoryName;
  final String? slaState;
  final String? requesterName;
  final String? createdAgoText;
  final VoidCallback? onTap;

  /// Formats [dateTime] as `d MMM yyyy` in Asia/Manila (`UTC+8`, no DST).
  static String formatManilaDate(DateTime dateTime) {
    final manilaWallClock = dateTime.toUtc().add(_manilaOffset);
    return _manilaDateFormat.format(manilaWallClock);
  }

  /// Formats how long ago [createdAt] occurred relative to [now].
  static String formatRelativeAge(DateTime createdAt, {DateTime? now}) {
    final referenceNow = (now ?? DateTime.now()).toUtc();
    final diff = referenceNow.difference(createdAt.toUtc());
    if (diff.isNegative || diff.inMinutes < 1) {
      return 'Just now';
    }
    if (diff.inMinutes < 60) {
      return '${diff.inMinutes}m ago';
    }
    if (diff.inHours < 24) {
      return '${diff.inHours}h ago';
    }
    if (diff.inDays < 30) {
      return '${diff.inDays}d ago';
    }
    return formatManilaDate(createdAt);
  }

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final textTheme = Theme.of(context).textTheme;
    final formattedDate = formatManilaDate(createdAt);
    final trimmedRequester = requesterName?.trim() ?? '';
    final trimmedCategory = categoryName?.trim() ?? '';
    final hasSla = SlaPill.labelFor(slaState) != null;
    final trimmedAgo = createdAgoText?.trim() ?? '';
    final timestampLabel = trimmedAgo.isNotEmpty ? trimmedAgo : formattedDate;
    final statusLabel = StatusChip.labelFor(status);
    final priorityLabel = PriorityDot.labelFor(priority);
    final semanticSummary = trimmedRequester.isNotEmpty
        ? '$reference, $title, Requester: $trimmedRequester, Status: $statusLabel, Priority: $priorityLabel'
        : '$reference, $title, Status: $statusLabel, Priority: $priorityLabel';

    final cardRadius = BorderRadius.circular(AppRadii.card);

    return Semantics(
      container: true,
      button: onTap != null,
      label: semanticSummary,
      child: Material(
        color: tokens.surface,
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: cardRadius,
          side: BorderSide(color: tokens.border, width: AppSpacing.hairline),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          borderRadius: cardRadius,
          child: ExcludeSemantics(
            child: ConstrainedBox(
              constraints: const BoxConstraints(
                minHeight: AppSpacing.minTouchTarget,
              ),
              child: Padding(
                padding: const EdgeInsets.all(AppSpacing.s16),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Row(
                      children: <Widget>[
                        Expanded(
                          child: Text(
                            reference,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: textTheme.labelLarge?.copyWith(
                              color: tokens.muted,
                            ),
                          ),
                        ),
                        const SizedBox(width: AppSpacing.s8),
                        Flexible(child: StatusChip(status: status)),
                      ],
                    ),
                    const SizedBox(height: AppSpacing.s8),
                    Text(
                      title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: textTheme.titleMedium,
                    ),
                    const SizedBox(height: AppSpacing.s4),
                    Row(
                      children: <Widget>[
                        Icon(
                          Icons.place_outlined,
                          size: AppSpacing.s16,
                          color: tokens.muted,
                        ),
                        const SizedBox(width: AppSpacing.s4),
                        Expanded(
                          child: Text(
                            locationText,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: textTheme.bodyMedium?.copyWith(
                              color: tokens.muted,
                            ),
                          ),
                        ),
                      ],
                    ),
                    if (trimmedRequester.isNotEmpty) ...<Widget>[
                      const SizedBox(height: AppSpacing.s4),
                      Row(
                        children: <Widget>[
                          Icon(
                            Icons.person_outline_rounded,
                            size: AppSpacing.s16,
                            color: tokens.muted,
                          ),
                          const SizedBox(width: AppSpacing.s4),
                          Expanded(
                            child: Text(
                              trimmedRequester,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: textTheme.bodySmall?.copyWith(
                                color: tokens.muted,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                    if (trimmedCategory.isNotEmpty || hasSla) ...<Widget>[
                      const SizedBox(height: AppSpacing.s8),
                      Wrap(
                        spacing: AppSpacing.s8,
                        runSpacing: AppSpacing.s4,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: <Widget>[
                          if (trimmedCategory.isNotEmpty)
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: AppSpacing.s8,
                                vertical: AppSpacing.s4,
                              ),
                              decoration: BoxDecoration(
                                color: tokens.background,
                                borderRadius: BorderRadius.circular(
                                  AppRadii.chip,
                                ),
                                border: Border.all(
                                  color: tokens.border,
                                  width: AppSpacing.hairline,
                                ),
                              ),
                              child: Text(
                                trimmedCategory,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: textTheme.labelSmall?.copyWith(
                                  color: tokens.muted,
                                ),
                              ),
                            ),
                          if (hasSla) SlaPill(slaState: slaState),
                        ],
                      ),
                    ],
                    const SizedBox(height: AppSpacing.s12),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: <Widget>[
                        Flexible(child: PriorityDot(priority: priority)),
                        const SizedBox(width: AppSpacing.s8),
                        Flexible(
                          child: Text(
                            timestampLabel,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            textAlign: TextAlign.end,
                            style: textTheme.bodySmall?.copyWith(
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
          ),
        ),
      ),
    );
  }
}

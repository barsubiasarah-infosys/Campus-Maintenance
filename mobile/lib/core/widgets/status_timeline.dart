import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../theme/app_tokens.dart';
import 'status_chip.dart';

/// Plain data item rendered by [StatusTimeline].
@immutable
class StatusTimelineItem {
  const StatusTimelineItem({
    required this.id,
    required this.fromStatus,
    required this.toStatus,
    required this.actorName,
    this.note = '',
    this.timestamp,
  });

  final int id;
  final String fromStatus;
  final String toStatus;
  final String actorName;
  final String note;
  final DateTime? timestamp;

  /// Server records in-place updates (priority change, technician reassignment,
  /// or detail edits) with matching non-empty statuses.
  bool get isSameStatusUpdate =>
      fromStatus.trim().isNotEmpty && fromStatus.trim() == toStatus.trim();

  /// Returns `true` when this entry represents a priority update.
  bool get isPriorityChange =>
      isSameStatusUpdate && transitionLabel == 'Priority changed';

  /// Human-readable transition label derived from [fromStatus], [toStatus],
  /// and [note].
  String get transitionLabel => StatusTimeline.labelForTransition(
    fromStatus: fromStatus,
    toStatus: toStatus,
    note: note,
  );
}

/// Shared vertical status-history timeline displaying actor, status transition
/// (or `"Priority changed"` when `fromStatus == toStatus`), optional note,
/// and Asia/Manila (`UTC+8`) timestamp.
class StatusTimeline extends StatelessWidget {
  const StatusTimeline({
    super.key,
    required this.entries,
    this.emptyMessage = 'No status updates yet',
  });

  static const Duration _manilaOffset = Duration(hours: 8);
  static final DateFormat _manilaDateTimeFormat = DateFormat(
    'd MMM yyyy, h:mm a',
    'en_US',
  );

  final List<StatusTimelineItem> entries;
  final String emptyMessage;

  /// Formats [dateTime] as `d MMM yyyy, h:mm a` in Asia/Manila (`UTC+8`).
  static String formatManilaTimestamp(DateTime dateTime) {
    final manilaWallClock = dateTime.toUtc().add(_manilaOffset);
    return _manilaDateTimeFormat.format(manilaWallClock);
  }

  /// Resolves the human-readable timeline label for a status-history row.
  ///
  /// When [fromStatus] and [toStatus] are equal and non-empty, inspects [note]
  /// to distinguish `"Priority changed"`, `"Technician reassigned"`, and
  /// `"Details updated"`.
  static String labelForTransition({
    required String fromStatus,
    required String toStatus,
    String note = '',
  }) {
    final from = fromStatus.trim();
    final to = toStatus.trim();
    if (from.isNotEmpty && from == to) {
      final lowerNote = note.trim().toLowerCase();
      if (lowerNote.startsWith('priority') ||
          lowerNote.contains('priority changed')) {
        return 'Priority changed';
      }
      if (lowerNote.startsWith('reassigned')) {
        return 'Technician reassigned';
      }
      return 'Details updated';
    }
    if (from.isEmpty && to.isNotEmpty) {
      return StatusChip.labelFor(to);
    }
    if (from.isNotEmpty && to.isEmpty) {
      return StatusChip.labelFor(from);
    }
    if (from.isNotEmpty && to.isNotEmpty) {
      return '${StatusChip.labelFor(from)} → ${StatusChip.labelFor(to)}';
    }
    return 'Status updated';
  }

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final textTheme = Theme.of(context).textTheme;

    if (entries.isEmpty) {
      return Text(
        emptyMessage,
        style: textTheme.bodyMedium?.copyWith(color: tokens.muted),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        for (var index = 0; index < entries.length; index++)
          _TimelineRow(
            item: entries[index],
            isLast: index == entries.length - 1,
          ),
      ],
    );
  }
}

class _TimelineRow extends StatelessWidget {
  const _TimelineRow({required this.item, required this.isLast});

  final StatusTimelineItem item;
  final bool isLast;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final textTheme = Theme.of(context).textTheme;
    final dotColor = item.isSameStatusUpdate ? tokens.warning : tokens.accent;
    final actor = item.actorName.trim().isEmpty
        ? 'System'
        : item.actorName.trim();
    final formattedTime = item.timestamp == null
        ? null
        : StatusTimeline.formatManilaTimestamp(item.timestamp!);
    final trimmedNote = item.note.trim();

    return Semantics(
      container: true,
      child: Stack(
        children: <Widget>[
          if (!isLast)
            Positioned(
              left: 5.5,
              top: AppSpacing.s16,
              bottom: 0,
              child: Container(
                width: AppSpacing.hairline,
                color: tokens.border,
              ),
            ),
          Positioned(
            left: 0,
            top: AppSpacing.s4,
            child: Container(
              width: AppSpacing.s12,
              height: AppSpacing.s12,
              decoration: BoxDecoration(
                color: dotColor,
                shape: BoxShape.circle,
              ),
            ),
          ),
          Padding(
            padding: EdgeInsets.only(
              left: AppSpacing.s24,
              bottom: isLast ? 0 : AppSpacing.s16,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  item.transitionLabel,
                  style:
                      textTheme.titleSmall?.copyWith(color: tokens.text) ??
                      textTheme.labelLarge?.copyWith(color: tokens.text),
                ),
                const SizedBox(height: AppSpacing.s4),
                Wrap(
                  spacing: AppSpacing.s8,
                  runSpacing: AppSpacing.s4,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: <Widget>[
                    Text(
                      actor,
                      style: textTheme.bodySmall?.copyWith(color: tokens.muted),
                    ),
                    if (formattedTime != null)
                      Text(
                        '• $formattedTime',
                        style: textTheme.bodySmall?.copyWith(
                          color: tokens.muted,
                        ),
                      ),
                  ],
                ),
                if (trimmedNote.isNotEmpty) ...<Widget>[
                  const SizedBox(height: AppSpacing.s8),
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(AppSpacing.s12),
                    decoration: BoxDecoration(
                      color: tokens.background,
                      borderRadius: BorderRadius.circular(AppRadii.control),
                      border: Border.all(
                        color: tokens.border,
                        width: AppSpacing.hairline,
                      ),
                    ),
                    child: Text(
                      trimmedNote,
                      style: textTheme.bodyMedium?.copyWith(color: tokens.text),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

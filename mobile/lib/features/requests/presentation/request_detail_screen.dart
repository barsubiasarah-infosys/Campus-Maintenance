import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/network/api_exception.dart';
import '../../../core/router/app_router.dart';
import '../../../core/theme/app_tokens.dart';
import '../../../core/widgets/error_state.dart';
import '../../../core/widgets/offline_banner.dart';
import '../../../core/widgets/priority_dot.dart';
import '../../../core/widgets/primary_button.dart';
import '../../../core/widgets/request_photo_gallery.dart';
import '../../../core/widgets/skeleton_list.dart';
import '../../../core/widgets/status_chip.dart';
import '../../../core/widgets/status_timeline.dart';
import '../application/request_detail_controller.dart';
import '../domain/request_models.dart';

/// Requester service-request detail screen (`GET /api/v1/requests/{id}/`).
class RequestDetailScreen extends ConsumerWidget {
  const RequestDetailScreen({super.key, required this.requestId});

  final int requestId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final detailAsync = ref.watch(requestDetailControllerProvider(requestId));
    final appBarTitle = detailAsync.maybeWhen(
      data: (detail) => detail.referenceNo,
      orElse: () => 'Request details',
    );

    return Scaffold(
      appBar: AppBar(
        title: Text(appBarTitle),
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
              child: detailAsync.when(
                loading: () =>
                    const SkeletonList(itemCount: 4, itemHeight: 108),
                error: (error, _) {
                  if (isRequestNotFoundError(error)) {
                    return const _RequestNotFoundState();
                  }
                  final message = error is ApiException ? error.message : '';
                  return ErrorState(
                    message: message,
                    onRetry: () {
                      ref
                          .read(
                            requestDetailControllerProvider(requestId).notifier,
                          )
                          .retry();
                    },
                  );
                },
                data: (detail) =>
                    _RequestDetailBody(requestId: requestId, detail: detail),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _RequestNotFoundState extends StatelessWidget {
  const _RequestNotFoundState();

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final textTheme = Theme.of(context).textTheme;

    return Center(
      child: SingleChildScrollView(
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
              child: Icon(
                Icons.search_off_rounded,
                size: AppSpacing.s24,
                color: tokens.accent,
              ),
            ),
            const SizedBox(height: AppSpacing.s16),
            Text(
              'Request not found',
              textAlign: TextAlign.center,
              style: textTheme.titleMedium?.copyWith(color: tokens.text),
            ),
            const SizedBox(height: AppSpacing.s8),
            Text(
              'This maintenance request does not exist or you no longer have access to it.',
              textAlign: TextAlign.center,
              style: textTheme.bodyMedium?.copyWith(color: tokens.muted),
            ),
            const SizedBox(height: AppSpacing.s20),
            FilledButton(
              key: const Key('not_found_back_button'),
              onPressed: () {
                if (context.canPop()) {
                  context.pop();
                } else {
                  context.go(AppRoutes.requesterRequests);
                }
              },
              child: const Text('Back to requests'),
            ),
          ],
        ),
      ),
    );
  }
}

class _RequestDetailBody extends ConsumerWidget {
  const _RequestDetailBody({required this.requestId, required this.detail});

  final int requestId;
  final RequestDetail detail;

  static const Map<String, String> _requesterActionLabels = <String, String>{
    'edit': 'Edit request',
    'acknowledge': 'Acknowledge completion',
  };

  List<({String token, String label})> _visibleRequesterActions() {
    // Strictly inspect `detail.availableActions` from the server response.
    return <({String token, String label})>[
      for (final token in detail.availableActions)
        if (_requesterActionLabels.containsKey(token))
          (token: token, label: _requesterActionLabels[token]!),
    ];
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final visibleActions = _visibleRequesterActions();

    return RefreshIndicator(
      onRefresh: () async {
        final transientError = await ref
            .read(requestDetailControllerProvider(requestId).notifier)
            .refresh();
        if (transientError != null && context.mounted) {
          ScaffoldMessenger.maybeOf(context)
              ?.showSnackBar(SnackBar(content: Text(transientError)));
        }
      },
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.all(AppSpacing.s16),
        children: <Widget>[
          _HeaderCard(detail: detail),
          if (visibleActions.isNotEmpty) ...<Widget>[
            const SizedBox(height: AppSpacing.s12),
            _RequesterActionsCard(actions: visibleActions),
          ],
          const SizedBox(height: AppSpacing.s12),
          _LocationAndPeopleCard(detail: detail),
          const SizedBox(height: AppSpacing.s12),
          _DescriptionAndNotesCard(detail: detail),
          const SizedBox(height: AppSpacing.s12),
          _DetailSectionCard(
            title: 'Photos',
            child: RequestPhotoGallery(
              photos: <GalleryPhotoItem>[
                for (final attachment in detail.attachments)
                  GalleryPhotoItem(
                    id: attachment.id,
                    kind: attachment.kind,
                    imageUrl: attachment.fileUrl,
                    uploadedByName: attachment.uploadedBy?.fullName,
                  ),
              ],
            ),
          ),
          const SizedBox(height: AppSpacing.s12),
          _DetailSectionCard(
            title: 'Status timeline',
            child: StatusTimeline(
              entries: <StatusTimelineItem>[
                for (final entry in detail.statusHistory)
                  StatusTimelineItem(
                    id: entry.id,
                    fromStatus: entry.fromStatus,
                    toStatus: entry.toStatus,
                    actorName: entry.changedBy?.fullName ?? 'System',
                    note: entry.note,
                    timestamp: entry.createdAt,
                  ),
              ],
            ),
          ),
          const SizedBox(height: AppSpacing.s12),
          _DetailSectionCard(
            title: 'Work logs',
            child: _WorkLogsSection(workLogs: detail.workLogs),
          ),
          const SizedBox(height: AppSpacing.s24),
        ],
      ),
    );
  }
}

class _DetailSectionCard extends StatelessWidget {
  const _DetailSectionCard({required this.title, required this.child});

  final String title;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final textTheme = Theme.of(context).textTheme;

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(AppSpacing.s16),
      decoration: BoxDecoration(
        color: tokens.surface,
        borderRadius: BorderRadius.circular(AppRadii.card),
        border: Border.all(color: tokens.border, width: AppSpacing.hairline),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text(
            title,
            style: textTheme.titleMedium?.copyWith(color: tokens.text),
          ),
          const SizedBox(height: AppSpacing.s12),
          child,
        ],
      ),
    );
  }
}

class _HeaderCard extends StatelessWidget {
  const _HeaderCard({required this.detail});

  final RequestDetail detail;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final textTheme = Theme.of(context).textTheme;

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(AppSpacing.s16),
      decoration: BoxDecoration(
        color: tokens.surface,
        borderRadius: BorderRadius.circular(AppRadii.card),
        border: Border.all(color: tokens.border, width: AppSpacing.hairline),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Wrap(
            spacing: AppSpacing.s8,
            runSpacing: AppSpacing.s8,
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: <Widget>[
              Text(
                detail.referenceNo,
                style: textTheme.labelLarge?.copyWith(color: tokens.muted),
              ),
              StatusChip(status: detail.status),
            ],
          ),
          const SizedBox(height: AppSpacing.s12),
          Text(
            detail.title,
            style: textTheme.titleLarge?.copyWith(color: tokens.text),
          ),
          const SizedBox(height: AppSpacing.s12),
          Wrap(
            spacing: AppSpacing.s12,
            runSpacing: AppSpacing.s8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: <Widget>[
              PriorityDot(priority: detail.priority),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: AppSpacing.s12,
                  vertical: AppSpacing.s4,
                ),
                decoration: BoxDecoration(
                  color: tokens.background,
                  borderRadius: BorderRadius.circular(AppRadii.chip),
                  border: Border.all(
                    color: tokens.border,
                    width: AppSpacing.hairline,
                  ),
                ),
                child: Text(
                  detail.category.name,
                  style: textTheme.labelMedium?.copyWith(color: tokens.text),
                ),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.s12),
          Text(
            'Submitted ${formatManilaDateTime(detail.createdAt)}',
            style: textTheme.bodySmall?.copyWith(color: tokens.muted),
          ),
        ],
      ),
    );
  }
}

class _RequesterActionsCard extends StatelessWidget {
  const _RequesterActionsCard({required this.actions});

  static const String helperNotice = 'Available in the next update';

  final List<({String token, String label})> actions;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final textTheme = Theme.of(context).textTheme;

    return _DetailSectionCard(
      title: 'Actions',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          for (var i = 0; i < actions.length; i++) ...<Widget>[
            if (i > 0) const SizedBox(height: AppSpacing.s12),
            PrimaryButton(
              key: Key('request_action_${actions[i].token}'),
              label: actions[i].label,
              onPressed: null,
            ),
          ],
          const SizedBox(height: AppSpacing.s8),
          Text(
            helperNotice,
            style: textTheme.bodySmall?.copyWith(color: tokens.muted),
          ),
        ],
      ),
    );
  }
}

class _LocationAndPeopleCard extends StatelessWidget {
  const _LocationAndPeopleCard({required this.detail});

  final RequestDetail detail;

  @override
  Widget build(BuildContext context) {
    final room = detail.room;
    final roomLabel = room == null
        ? 'General building area'
        : (room.floor.isNotEmpty ? '${room.name} (${room.floor})' : room.name);
    final technician = detail.technician;

    return _DetailSectionCard(
      title: 'Location & people',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          _MetadataField(
            icon: Icons.apartment_rounded,
            label: 'Building',
            value: '${detail.building.name} (${detail.building.code})',
          ),
          const SizedBox(height: AppSpacing.s12),
          _MetadataField(
            icon: Icons.meeting_room_outlined,
            label: 'Room',
            value: roomLabel,
          ),
          const SizedBox(height: AppSpacing.s12),
          _MetadataField(
            icon: Icons.person_outline_rounded,
            label: 'Requester',
            value: detail.requester.fullName,
            supportingText: detail.requester.email,
          ),
          if (technician != null) ...<Widget>[
            const SizedBox(height: AppSpacing.s12),
            _MetadataField(
              icon: Icons.engineering_outlined,
              label: 'Assigned technician',
              value: technician.fullName,
              supportingText: technician.email,
            ),
          ],
        ],
      ),
    );
  }
}

class _MetadataField extends StatelessWidget {
  const _MetadataField({
    required this.icon,
    required this.label,
    required this.value,
    this.supportingText,
  });

  final IconData icon;
  final String label;
  final String value;
  final String? supportingText;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final textTheme = Theme.of(context).textTheme;
    final trimmedSupport = supportingText?.trim();

    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Padding(
          padding: const EdgeInsets.only(top: AppSpacing.s4),
          child: Icon(icon, size: AppSpacing.s20, color: tokens.muted),
        ),
        const SizedBox(width: AppSpacing.s12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text(
                label,
                style: textTheme.labelMedium?.copyWith(color: tokens.muted),
              ),
              const SizedBox(height: AppSpacing.s4),
              Text(
                value,
                style: textTheme.bodyMedium?.copyWith(color: tokens.text),
              ),
              if (trimmedSupport != null && trimmedSupport.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: AppSpacing.s4),
                  child: Text(
                    trimmedSupport,
                    style: textTheme.bodySmall?.copyWith(color: tokens.muted),
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }
}

class _DescriptionAndNotesCard extends StatelessWidget {
  const _DescriptionAndNotesCard({required this.detail});

  final RequestDetail detail;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final textTheme = Theme.of(context).textTheme;
    final descriptionText = detail.description.trim().isEmpty
        ? 'No description provided.'
        : detail.description.trim();
    final hasReviewNote = detail.reviewNote.trim().isNotEmpty;
    final hasCompletionNotes = detail.completionNotes.trim().isNotEmpty;

    return _DetailSectionCard(
      title: 'Description',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text(
            descriptionText,
            style: textTheme.bodyMedium?.copyWith(color: tokens.text),
          ),
          if (hasReviewNote) ...<Widget>[
            const SizedBox(height: AppSpacing.s16),
            _CalloutNoteBox(
              title: 'Review note',
              body: detail.reviewNote.trim(),
              colorPair: tokens.alertWarning,
            ),
          ],
          if (hasCompletionNotes) ...<Widget>[
            const SizedBox(height: AppSpacing.s16),
            _CalloutNoteBox(
              title: 'Completion notes',
              body: detail.completionNotes.trim(),
              colorPair: tokens.alertSuccess,
            ),
          ],
        ],
      ),
    );
  }
}

class _CalloutNoteBox extends StatelessWidget {
  const _CalloutNoteBox({
    required this.title,
    required this.body,
    required this.colorPair,
  });

  final String title;
  final String body;
  final TokenColorPair colorPair;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final textTheme = Theme.of(context).textTheme;

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(AppSpacing.s12),
      decoration: BoxDecoration(
        color: colorPair.background,
        borderRadius: BorderRadius.circular(AppRadii.control),
        border: Border.all(color: tokens.border, width: AppSpacing.hairline),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text(
            title,
            style: textTheme.labelLarge?.copyWith(color: colorPair.foreground),
          ),
          const SizedBox(height: AppSpacing.s4),
          Text(
            body,
            style: textTheme.bodyMedium?.copyWith(color: colorPair.foreground),
          ),
        ],
      ),
    );
  }
}

class _WorkLogsSection extends StatelessWidget {
  const _WorkLogsSection({required this.workLogs});

  final List<WorkLogItem> workLogs;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final textTheme = Theme.of(context).textTheme;

    if (workLogs.isEmpty) {
      return Text(
        'No work logs recorded yet',
        style: textTheme.bodyMedium?.copyWith(color: tokens.muted),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        for (var i = 0; i < workLogs.length; i++) ...<Widget>[
          if (i > 0) const SizedBox(height: AppSpacing.s12),
          _WorkLogTile(item: workLogs[i]),
        ],
      ],
    );
  }
}

class _WorkLogTile extends StatelessWidget {
  const _WorkLogTile({required this.item});

  final WorkLogItem item;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final textTheme = Theme.of(context).textTheme;
    final author = item.technician?.fullName ?? 'Technician';
    final timestamp = item.createdAt == null
        ? null
        : formatManilaDateTime(item.createdAt!);

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(AppSpacing.s12),
      decoration: BoxDecoration(
        color: tokens.background,
        borderRadius: BorderRadius.circular(AppRadii.control),
        border: Border.all(color: tokens.border, width: AppSpacing.hairline),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Wrap(
            spacing: AppSpacing.s8,
            runSpacing: AppSpacing.s4,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: <Widget>[
              Text(
                author,
                style: textTheme.labelLarge?.copyWith(color: tokens.text),
              ),
              if (timestamp != null)
                Text(
                  '• $timestamp',
                  style: textTheme.bodySmall?.copyWith(color: tokens.muted),
                ),
            ],
          ),
          if (item.notes.trim().isNotEmpty) ...<Widget>[
            const SizedBox(height: AppSpacing.s8),
            Text(
              item.notes.trim(),
              style: textTheme.bodyMedium?.copyWith(color: tokens.text),
            ),
          ],
        ],
      ),
    );
  }
}

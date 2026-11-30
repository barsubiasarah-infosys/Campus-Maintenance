import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/network/api_exception.dart';
import '../../../core/router/app_router.dart';
import '../../../core/theme/app_tokens.dart';
import '../../../core/widgets/app_text_field.dart';
import '../../../core/widgets/error_state.dart';
import '../../../core/widgets/offline_banner.dart';
import '../../../core/widgets/priority_dot.dart';
import '../../../core/widgets/primary_button.dart';
import '../../../core/widgets/request_photo_gallery.dart';
import '../../../core/widgets/skeleton_list.dart';
import '../../../core/widgets/status_chip.dart';
import '../../../core/widgets/status_timeline.dart';
import '../../auth/application/session_controller.dart';
import '../../auth/application/session_state.dart';
import '../../auth/domain/auth_user.dart';
import '../../technician/presentation/add_technician_photos_screen.dart';
import '../../technician/presentation/complete_job_screen.dart';
import '../application/request_detail_controller.dart';
import '../domain/request_models.dart';
import 'add_evidence_photos_screen.dart';
import 'edit_request_screen.dart';

/// Shared service-request detail screen (`GET /api/v1/requests/{id}/`) for
/// requester and technician sessions.
class RequestDetailScreen extends ConsumerWidget {
  const RequestDetailScreen({super.key, required this.requestId});

  final int requestId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final sessionState = ref.watch(sessionControllerProvider);
    final isTechnicianViewer =
        sessionState is SessionAuthenticated &&
        sessionState.user.role == UserRole.technician;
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
                    return _RequestNotFoundState(
                      isTechnicianViewer: isTechnicianViewer,
                    );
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
                data: (detail) => _RequestDetailBody(
                  requestId: requestId,
                  detail: detail,
                  isTechnicianViewer: isTechnicianViewer,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _RequestNotFoundState extends StatelessWidget {
  const _RequestNotFoundState({required this.isTechnicianViewer});

  final bool isTechnicianViewer;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final textTheme = Theme.of(context).textTheme;
    final fallbackRoute = isTechnicianViewer
        ? AppRoutes.technicianJobs
        : AppRoutes.requesterRequests;
    final backLabel = isTechnicianViewer ? 'Back to jobs' : 'Back to requests';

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
                final router = GoRouter.maybeOf(context);
                if (router != null) {
                  if (context.canPop()) {
                    context.pop();
                  } else {
                    context.go(fallbackRoute);
                  }
                } else {
                  Navigator.of(context).maybePop();
                }
              },
              child: Text(backLabel),
            ),
          ],
        ),
      ),
    );
  }
}

class _RequestDetailBody extends ConsumerStatefulWidget {
  const _RequestDetailBody({
    required this.requestId,
    required this.detail,
    required this.isTechnicianViewer,
  });

  final int requestId;
  final RequestDetail detail;
  final bool isTechnicianViewer;

  @override
  ConsumerState<_RequestDetailBody> createState() => _RequestDetailBodyState();
}

class _RequestDetailBodyState extends ConsumerState<_RequestDetailBody> {
  bool _isAcknowledging = false;
  bool _isTechnicianActionBusy = false;

  static const List<String> _supportedRequesterTokens = <String>[
    'acknowledge',
    'edit',
    'add_photo',
  ];

  static const List<String> _supportedTechnicianTokens = <String>[
    'start',
    'complete',
    'add_note',
    'add_photo',
  ];

  List<String> _visibleRequesterTokens() {
    // Strictly inspect `detail.availableActions` from the server response.
    return <String>[
      for (final token in widget.detail.availableActions)
        if (_supportedRequesterTokens.contains(token)) token,
    ];
  }

  List<String> _visibleTechnicianTokens() {
    // Strictly inspect `detail.availableActions` from the server response.
    return <String>[
      for (final token in widget.detail.availableActions)
        if (_supportedTechnicianTokens.contains(token)) token,
    ];
  }

  Future<void> _openStartWorkDialog() async {
    if (_isTechnicianActionBusy) return;

    final note = await showDialog<String>(
      context: context,
      builder: (_) => _StartWorkDialog(referenceNo: widget.detail.referenceNo),
    );
    if (!mounted || note == null) return;

    setState(() {
      _isTechnicianActionBusy = true;
    });

    final outcome = await ref
        .read(requestDetailControllerProvider(widget.requestId).notifier)
        .startWork(note: note);

    if (!mounted) return;
    setState(() {
      _isTechnicianActionBusy = false;
    });

    if (outcome.succeeded && outcome.updatedDetail != null) {
      final statusLabel = StatusChip.labelFor(outcome.updatedDetail!.status);
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(
        SnackBar(content: Text('Work started. Status is now $statusLabel.')),
      );
    } else if (outcome.errorMessage != null) {
      ScaffoldMessenger.maybeOf(context)
          ?.showSnackBar(SnackBar(content: Text(outcome.errorMessage!)));
    }
  }

  Future<void> _openAddWorkNoteDialog() async {
    if (_isTechnicianActionBusy) return;

    final added = await showDialog<bool>(
      context: context,
      builder: (_) => _AddWorkNoteDialog(requestId: widget.requestId),
    );
    if (!mounted || added != true) return;
    ScaffoldMessenger.maybeOf(context)
        ?.showSnackBar(const SnackBar(content: Text('Work note recorded.')));
  }

  Future<void> _openAddTechnicianPhotosScreen() async {
    if (_isTechnicianActionBusy) return;
    final beforeCount = widget.detail
        .attachmentsForKind(AttachmentKind.before)
        .length;
    final afterCount = widget.detail
        .attachmentsForKind(AttachmentKind.after)
        .length;
    final initialKind = beforeCount >= 5 && afterCount < 5
        ? AttachmentKind.after
        : AttachmentKind.before;

    final uploaded = await Navigator.of(context).push<bool>(
      MaterialPageRoute<bool>(
        builder: (_) => AddTechnicianPhotosScreen(
          requestId: widget.detail.id,
          referenceNo: widget.detail.referenceNo,
          existingBeforeCount: beforeCount,
          existingAfterCount: afterCount,
          initialKind: initialKind,
        ),
      ),
    );
    if (!mounted) return;
    if (uploaded == true) {
      await ref
          .read(requestDetailControllerProvider(widget.requestId).notifier)
          .refresh();
      if (!mounted) return;
      ScaffoldMessenger.maybeOf(context)
          ?.showSnackBar(const SnackBar(content: Text('Job photos updated.')));
    }
  }

  Future<void> _openCompleteJobScreen() async {
    if (_isTechnicianActionBusy) return;
    final afterCount = widget.detail
        .attachmentsForKind(AttachmentKind.after)
        .length;

    final completed = await Navigator.of(context).push<bool>(
      MaterialPageRoute<bool>(
        builder: (_) => CompleteJobScreen(
          requestId: widget.detail.id,
          referenceNo: widget.detail.referenceNo,
          existingAfterCount: afterCount,
        ),
      ),
    );
    if (!mounted) return;
    if (completed == true) {
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(
        const SnackBar(content: Text('Job marked as completed.')),
      );
    }
  }

  Future<void> _openEditScreen() async {
    final saved = await Navigator.of(context).push<bool>(
      MaterialPageRoute<bool>(
        builder: (_) => EditRequestScreen(initialDetail: widget.detail),
      ),
    );
    if (!mounted) return;
    if (saved == true) {
      await ref
          .read(requestDetailControllerProvider(widget.requestId).notifier)
          .refresh();
      if (!mounted) return;
      ScaffoldMessenger.maybeOf(context)
          ?.showSnackBar(const SnackBar(content: Text('Request updated.')));
    }
  }

  Future<void> _openAddPhotosScreen() async {
    final existingCount = widget.detail
        .attachmentsForKind(AttachmentKind.evidence)
        .length;
    final uploaded = await Navigator.of(context).push<bool>(
      MaterialPageRoute<bool>(
        builder: (_) => AddEvidencePhotosScreen(
          requestId: widget.detail.id,
          referenceNo: widget.detail.referenceNo,
          existingEvidenceCount: existingCount,
        ),
      ),
    );
    if (!mounted) return;
    if (uploaded == true) {
      await ref
          .read(requestDetailControllerProvider(widget.requestId).notifier)
          .refresh();
      if (!mounted) return;
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(
        const SnackBar(content: Text('Evidence photos updated.')),
      );
    }
  }

  Future<void> _openAcknowledgeDialog() async {
    if (_isAcknowledging) return;

    final note = await showDialog<String>(
      context: context,
      builder: (_) =>
          _AcknowledgeConfirmDialog(referenceNo: widget.detail.referenceNo),
    );
    if (!mounted || note == null) return;

    setState(() {
      _isAcknowledging = true;
    });

    final outcome = await ref
        .read(requestDetailControllerProvider(widget.requestId).notifier)
        .acknowledge(note: note);

    if (!mounted) return;
    setState(() {
      _isAcknowledging = false;
    });

    if (outcome.succeeded && outcome.updatedDetail != null) {
      final newStatusLabel = StatusChip.labelFor(outcome.updatedDetail!.status);
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(
        SnackBar(
          content: Text(
            'Resolution acknowledged. Status is now $newStatusLabel.',
          ),
        ),
      );
    } else if (outcome.errorMessage != null) {
      ScaffoldMessenger.maybeOf(context)
          ?.showSnackBar(SnackBar(content: Text(outcome.errorMessage!)));
    }
  }

  @override
  Widget build(BuildContext context) {
    final detail = widget.detail;
    final requesterTokens = widget.isTechnicianViewer
        ? const <String>[]
        : _visibleRequesterTokens();
    final technicianTokens = widget.isTechnicianViewer
        ? _visibleTechnicianTokens()
        : const <String>[];

    return RefreshIndicator(
      onRefresh: () async {
        final transientError = await ref
            .read(requestDetailControllerProvider(widget.requestId).notifier)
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
          if (technicianTokens.isNotEmpty) ...<Widget>[
            const SizedBox(height: AppSpacing.s12),
            _TechnicianActionsCard(
              tokens: technicianTokens,
              isBusy: _isTechnicianActionBusy,
              onStartWork: _openStartWorkDialog,
              onCompleteJob: _openCompleteJobScreen,
              onAddNote: _openAddWorkNoteDialog,
              onAddPhoto: _openAddTechnicianPhotosScreen,
            ),
          ] else if (requesterTokens.isNotEmpty) ...<Widget>[
            const SizedBox(height: AppSpacing.s12),
            _RequesterActionsCard(
              tokens: requesterTokens,
              isBusy: _isAcknowledging,
              onEdit: _openEditScreen,
              onAddPhoto: _openAddPhotosScreen,
              onAcknowledge: _openAcknowledgeDialog,
            ),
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

class _AcknowledgeConfirmDialog extends StatefulWidget {
  const _AcknowledgeConfirmDialog({required this.referenceNo});

  final String referenceNo;

  @override
  State<_AcknowledgeConfirmDialog> createState() =>
      _AcknowledgeConfirmDialogState();
}

class _AcknowledgeConfirmDialogState extends State<_AcknowledgeConfirmDialog> {
  final TextEditingController _noteController = TextEditingController();

  @override
  void dispose() {
    _noteController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final textTheme = Theme.of(context).textTheme;

    return AlertDialog(
      key: const Key('acknowledge_confirm_dialog'),
      backgroundColor: tokens.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppRadii.card),
        side: BorderSide(color: tokens.border, width: AppSpacing.hairline),
      ),
      title: Text(
        'Acknowledge completion',
        style: textTheme.titleLarge?.copyWith(color: tokens.text),
      ),
      content: SingleChildScrollView(
        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Text(
              'Confirm that ${widget.referenceNo} has been resolved to close this request.',
              style: textTheme.bodyMedium?.copyWith(color: tokens.muted),
            ),
            const SizedBox(height: AppSpacing.s16),
            AppTextField(
              textFieldKey: const Key('acknowledge_note_field'),
              controller: _noteController,
              label: 'Note (optional)',
              hint: 'Add optional feedback about the completed work',
              keyboardType: TextInputType.multiline,
              minLines: 2,
              maxLines: 4,
            ),
          ],
        ),
      ),
      actions: <Widget>[
        TextButton(
          key: const Key('acknowledge_cancel_button'),
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(
          key: const Key('acknowledge_confirm_button'),
          onPressed: () => Navigator.of(context).pop(_noteController.text),
          child: const Text('Confirm'),
        ),
      ],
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
  const _RequesterActionsCard({
    required this.tokens,
    required this.isBusy,
    required this.onEdit,
    required this.onAddPhoto,
    required this.onAcknowledge,
  });

  final List<String> tokens;
  final bool isBusy;
  final VoidCallback onEdit;
  final VoidCallback onAddPhoto;
  final VoidCallback onAcknowledge;

  Widget _buildButtonForToken(BuildContext context, String token) {
    final themeTokens = context.tokens;
    final textTheme = Theme.of(context).textTheme;

    switch (token) {
      case 'acknowledge':
        return PrimaryButton(
          key: const Key('request_action_acknowledge'),
          label: isBusy ? 'Acknowledging...' : 'Acknowledge completion',
          isLoading: isBusy,
          onPressed: isBusy ? null : onAcknowledge,
        );
      case 'edit':
        return PrimaryButton(
          key: const Key('request_action_edit'),
          label: 'Edit request',
          onPressed: isBusy ? null : onEdit,
        );
      case 'add_photo':
        return SizedBox(
          width: double.infinity,
          child: OutlinedButton.icon(
            key: const Key('request_action_add_photo'),
            onPressed: isBusy ? null : onAddPhoto,
            icon: Icon(
              Icons.add_a_photo_outlined,
              size: AppSpacing.s20,
              color: themeTokens.accent,
            ),
            label: Text(
              'Add evidence photo',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: textTheme.labelLarge?.copyWith(color: themeTokens.text),
            ),
          ),
        );
      default:
        return const SizedBox.shrink();
    }
  }

  @override
  Widget build(BuildContext context) {
    return _DetailSectionCard(
      title: 'Actions',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          for (var i = 0; i < tokens.length; i++) ...<Widget>[
            if (i > 0) const SizedBox(height: AppSpacing.s12),
            _buildButtonForToken(context, tokens[i]),
          ],
        ],
      ),
    );
  }
}

class _TechnicianActionsCard extends StatelessWidget {
  const _TechnicianActionsCard({
    required this.tokens,
    required this.isBusy,
    required this.onStartWork,
    required this.onCompleteJob,
    required this.onAddNote,
    required this.onAddPhoto,
  });

  final List<String> tokens;
  final bool isBusy;
  final VoidCallback onStartWork;
  final VoidCallback onCompleteJob;
  final VoidCallback onAddNote;
  final VoidCallback onAddPhoto;

  Widget _buildButtonForToken(BuildContext context, String token) {
    final themeTokens = context.tokens;
    final textTheme = Theme.of(context).textTheme;

    switch (token) {
      case 'start':
        return PrimaryButton(
          key: const Key('request_action_start'),
          label: isBusy ? 'Starting...' : 'Start work',
          isLoading: isBusy,
          onPressed: isBusy ? null : onStartWork,
        );
      case 'complete':
        return PrimaryButton(
          key: const Key('request_action_complete'),
          label: 'Mark completed',
          onPressed: isBusy ? null : onCompleteJob,
        );
      case 'add_note':
        return SizedBox(
          width: double.infinity,
          child: ConstrainedBox(
            constraints: const BoxConstraints(
              minHeight: AppSpacing.minTouchTarget,
            ),
            child: OutlinedButton.icon(
              key: const Key('request_action_add_note'),
              onPressed: isBusy ? null : onAddNote,
              icon: Icon(
                Icons.note_add_outlined,
                size: AppSpacing.s20,
                color: themeTokens.accent,
              ),
              label: Text(
                'Add work note',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: textTheme.labelLarge?.copyWith(color: themeTokens.text),
              ),
            ),
          ),
        );
      case 'add_photo':
        return SizedBox(
          width: double.infinity,
          child: ConstrainedBox(
            constraints: const BoxConstraints(
              minHeight: AppSpacing.minTouchTarget,
            ),
            child: OutlinedButton.icon(
              key: const Key('request_action_add_photo'),
              onPressed: isBusy ? null : onAddPhoto,
              icon: Icon(
                Icons.add_a_photo_outlined,
                size: AppSpacing.s20,
                color: themeTokens.accent,
              ),
              label: Text(
                'Add photo',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: textTheme.labelLarge?.copyWith(color: themeTokens.text),
              ),
            ),
          ),
        );
      default:
        return const SizedBox.shrink();
    }
  }

  @override
  Widget build(BuildContext context) {
    return _DetailSectionCard(
      title: 'Actions',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          for (var i = 0; i < tokens.length; i++) ...<Widget>[
            if (i > 0) const SizedBox(height: AppSpacing.s12),
            _buildButtonForToken(context, tokens[i]),
          ],
        ],
      ),
    );
  }
}

class _StartWorkDialog extends StatefulWidget {
  const _StartWorkDialog({required this.referenceNo});

  final String referenceNo;

  @override
  State<_StartWorkDialog> createState() => _StartWorkDialogState();
}

class _StartWorkDialogState extends State<_StartWorkDialog> {
  final TextEditingController _noteController = TextEditingController();

  @override
  void dispose() {
    _noteController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final textTheme = Theme.of(context).textTheme;

    return AlertDialog(
      key: const Key('start_work_dialog'),
      backgroundColor: tokens.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppRadii.card),
        side: BorderSide(color: tokens.border, width: AppSpacing.hairline),
      ),
      title: Text(
        'Start work',
        style: textTheme.titleLarge?.copyWith(color: tokens.text),
      ),
      content: SingleChildScrollView(
        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Text(
              'Begin on-site work for ${widget.referenceNo}.',
              style: textTheme.bodyMedium?.copyWith(color: tokens.muted),
            ),
            const SizedBox(height: AppSpacing.s16),
            AppTextField(
              textFieldKey: const Key('start_work_note_field'),
              controller: _noteController,
              label: 'Note (optional)',
              hint: 'Add an optional arrival or inspection note',
              keyboardType: TextInputType.multiline,
              minLines: 2,
              maxLines: 4,
            ),
          ],
        ),
      ),
      actions: <Widget>[
        TextButton(
          key: const Key('start_work_cancel_button'),
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(
          key: const Key('start_work_confirm_button'),
          onPressed: () => Navigator.of(context).pop(_noteController.text),
          child: const Text('Start work'),
        ),
      ],
    );
  }
}

class _AddWorkNoteDialog extends ConsumerStatefulWidget {
  const _AddWorkNoteDialog({required this.requestId});

  final int requestId;

  @override
  ConsumerState<_AddWorkNoteDialog> createState() => _AddWorkNoteDialogState();
}

class _AddWorkNoteDialogState extends ConsumerState<_AddWorkNoteDialog> {
  final TextEditingController _notesController = TextEditingController();
  bool _isSaving = false;
  String? _errorText;

  @override
  void dispose() {
    _notesController.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_isSaving) return;
    final trimmed = _notesController.text.trim();
    if (trimmed.isEmpty) {
      setState(() {
        _errorText = 'Enter your work notes before saving.';
      });
      return;
    }

    setState(() {
      _isSaving = true;
      _errorText = null;
    });

    final outcome = await ref
        .read(requestDetailControllerProvider(widget.requestId).notifier)
        .addWorkLog(notes: trimmed);

    if (!mounted) return;
    if (outcome.succeeded) {
      Navigator.of(context).pop(true);
      return;
    }

    setState(() {
      _isSaving = false;
      _errorText = outcome.errorMessage ?? 'Unable to save work note.';
    });
  }

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final textTheme = Theme.of(context).textTheme;

    return AlertDialog(
      key: const Key('add_work_note_dialog'),
      backgroundColor: tokens.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppRadii.card),
        side: BorderSide(color: tokens.border, width: AppSpacing.hairline),
      ),
      title: Text(
        'Add work note',
        style: textTheme.titleLarge?.copyWith(color: tokens.text),
      ),
      content: SingleChildScrollView(
        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
        child: AppTextField(
          textFieldKey: const Key('add_work_note_field'),
          controller: _notesController,
          label: 'Work notes',
          hint: 'Record diagnostic findings, parts used, or progress',
          errorText: _errorText,
          enabled: !_isSaving,
          keyboardType: TextInputType.multiline,
          minLines: 3,
          maxLines: 5,
          onChanged: (_) {
            if (_errorText != null) {
              setState(() {
                _errorText = null;
              });
            }
          },
        ),
      ),
      actions: <Widget>[
        TextButton(
          key: const Key('add_work_note_cancel_button'),
          onPressed: _isSaving ? null : () => Navigator.of(context).pop(false),
          child: const Text('Cancel'),
        ),
        FilledButton(
          key: const Key('add_work_note_save_button'),
          onPressed: _isSaving ? null : _save,
          child: Text(_isSaving ? 'Saving...' : 'Save note'),
        ),
      ],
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

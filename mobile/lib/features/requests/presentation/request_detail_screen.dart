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
import '../../../core/widgets/sla_pill.dart';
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

/// Returns `true` when [viewer] is allowed to delete an attachment of
/// [attachmentKind] on [detail].
bool canViewerDeleteAttachment({
  required AuthUser? viewer,
  required RequestDetail detail,
  required String attachmentKind,
}) {
  if (viewer == null) return false;
  final kind = attachmentKind.trim().toLowerCase();
  final status = detail.status.trim().toLowerCase();

  if (viewer.role == UserRole.requester) {
    return detail.requester.id == viewer.id &&
        status == RequestStatus.submitted.wireValue &&
        kind == AttachmentKind.evidence;
  }

  if (viewer.role == UserRole.technician) {
    return detail.technician?.id == viewer.id &&
        status == RequestStatus.inProgress.wireValue &&
        (kind == AttachmentKind.before || kind == AttachmentKind.after);
  }

  return false;
}

/// Returns `true` when [viewer] is the assigned authoring technician allowed
/// to edit or delete [log] on [detail].
bool canViewerManageWorkLog({
  required AuthUser? viewer,
  required RequestDetail detail,
  required WorkLogItem log,
}) {
  if (viewer == null || viewer.role != UserRole.technician) {
    return false;
  }
  return detail.status.trim().toLowerCase() ==
          RequestStatus.inProgress.wireValue &&
      detail.technician?.id == viewer.id &&
      log.technician?.id == viewer.id;
}

/// Shared service-request detail screen (`GET /api/v1/requests/{id}/`) for
/// requester and technician sessions.
class RequestDetailScreen extends ConsumerWidget {
  const RequestDetailScreen({super.key, required this.requestId});

  final int requestId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final sessionState = ref.watch(sessionControllerProvider);
    final currentUser = sessionState is SessionAuthenticated
        ? sessionState.user
        : null;
    final isTechnicianViewer = currentUser?.role == UserRole.technician;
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
                  currentUser: currentUser,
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
    required this.currentUser,
    required this.isTechnicianViewer,
  });

  final int requestId;
  final RequestDetail detail;
  final AuthUser? currentUser;
  final bool isTechnicianViewer;

  @override
  ConsumerState<_RequestDetailBody> createState() => _RequestDetailBodyState();
}

class _RequestDetailBodyState extends ConsumerState<_RequestDetailBody> {
  bool _isAcknowledging = false;
  bool _isTechnicianActionBusy = false;
  bool _isItemMutationBusy = false;

  static const List<String> _supportedRequesterTokens = <String>[
    'acknowledge',
    'reopen',
    'edit',
    'add_photo',
    'cancel',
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

    final submission = await showDialog<_AcknowledgeSubmission>(
      context: context,
      builder: (_) =>
          _AcknowledgeConfirmDialog(referenceNo: widget.detail.referenceNo),
    );
    if (!mounted || submission == null) return;

    setState(() {
      _isAcknowledging = true;
    });

    final outcome = await ref
        .read(requestDetailControllerProvider(widget.requestId).notifier)
        .acknowledge(
          note: submission.note,
          rating: submission.rating,
          ratingFeedback: submission.ratingFeedback,
        );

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

  Future<void> _openCancelRequestDialog() async {
    if (_isAcknowledging || _isItemMutationBusy) return;

    final updated = await showDialog<RequestDetail>(
      context: context,
      builder: (_) => _RequiredReasonActionDialog(
        dialogKey: const Key('cancel_request_dialog'),
        fieldKey: const Key('cancel_request_reason_field'),
        dismissButtonKey: const Key('cancel_request_dismiss_button'),
        confirmButtonKey: const Key('cancel_request_confirm_button'),
        title: 'Cancel request',
        description:
            'Provide a reason for cancelling ${widget.detail.referenceNo}.',
        fieldLabel: 'Reason',
        fieldHint: 'Explain why this request is no longer needed',
        emptyValidationMessage: 'Enter a reason for cancelling this request.',
        confirmLabel: 'Cancel request',
        submittingLabel: 'Cancelling...',
        isDestructive: true,
        onSubmit: (reason) => ref
            .read(requestDetailControllerProvider(widget.requestId).notifier)
            .cancelRequest(reason: reason),
      ),
    );
    if (!mounted || updated == null) return;
    ScaffoldMessenger.maybeOf(
      context,
    )?.showSnackBar(const SnackBar(content: Text('Request cancelled.')));
  }

  Future<void> _openReopenRequestDialog() async {
    if (_isAcknowledging || _isItemMutationBusy) return;

    final updated = await showDialog<RequestDetail>(
      context: context,
      builder: (_) => _RequiredReasonActionDialog(
        dialogKey: const Key('reopen_request_dialog'),
        fieldKey: const Key('reopen_request_reason_field'),
        dismissButtonKey: const Key('reopen_request_dismiss_button'),
        confirmButtonKey: const Key('reopen_request_confirm_button'),
        title: 'Dispute / Reopen request',
        description:
            'Describe what remains unresolved on ${widget.detail.referenceNo}.',
        fieldLabel: 'Reason',
        fieldHint: 'Explain why this repair needs follow-up',
        emptyValidationMessage: 'Enter a reason for reopening this request.',
        confirmLabel: 'Reopen request',
        submittingLabel: 'Reopening...',
        isDestructive: false,
        onSubmit: (reason) => ref
            .read(requestDetailControllerProvider(widget.requestId).notifier)
            .reopenRequest(reason: reason),
      ),
    );
    if (!mounted || updated == null) return;
    ScaffoldMessenger.maybeOf(context)?.showSnackBar(
      const SnackBar(content: Text('Request reopened for review.')),
    );
  }

  Future<bool> _confirmAndDeleteAttachment(GalleryPhotoItem photo) async {
    if (_isItemMutationBusy) return false;

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (_) => _ConfirmDestructiveDialog(
        dialogKey: const Key('delete_attachment_dialog'),
        cancelButtonKey: const Key('delete_attachment_cancel_button'),
        confirmButtonKey: const Key('delete_attachment_confirm_button'),
        title: 'Delete photo?',
        message:
            'Remove this photo from ${widget.detail.referenceNo}? This action cannot be undone.',
        confirmLabel: 'Delete',
      ),
    );
    if (!mounted || confirmed != true) return false;

    setState(() {
      _isItemMutationBusy = true;
    });

    final outcome = await ref
        .read(requestDetailControllerProvider(widget.requestId).notifier)
        .deleteAttachment(attachmentId: photo.id);

    if (!mounted) return outcome.succeeded;
    setState(() {
      _isItemMutationBusy = false;
    });

    if (outcome.succeeded) {
      ScaffoldMessenger.maybeOf(
        context,
      )?.showSnackBar(const SnackBar(content: Text('Photo deleted.')));
      return true;
    }

    if (outcome.errorMessage != null) {
      ScaffoldMessenger.maybeOf(
        context,
      )?.showSnackBar(SnackBar(content: Text(outcome.errorMessage!)));
    }
    return false;
  }

  Future<void> _openEditWorkLogDialog(WorkLogItem log) async {
    if (_isTechnicianActionBusy || _isItemMutationBusy) return;

    final updated = await showDialog<bool>(
      context: context,
      builder: (_) => _EditWorkNoteDialog(
        requestId: widget.requestId,
        logId: log.id,
        initialNotes: log.notes,
      ),
    );
    if (!mounted || updated != true) return;
    ScaffoldMessenger.maybeOf(
      context,
    )?.showSnackBar(const SnackBar(content: Text('Work note updated.')));
  }

  Future<void> _confirmAndDeleteWorkLog(WorkLogItem log) async {
    if (_isTechnicianActionBusy || _isItemMutationBusy) return;

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (_) => _ConfirmDestructiveDialog(
        dialogKey: const Key('delete_work_note_dialog'),
        cancelButtonKey: const Key('delete_work_note_cancel_button'),
        confirmButtonKey: const Key('delete_work_note_confirm_button'),
        title: 'Delete work note?',
        message:
            'Remove this work log entry from ${widget.detail.referenceNo}? This action cannot be undone.',
        confirmLabel: 'Delete',
      ),
    );
    if (!mounted || confirmed != true) return;

    setState(() {
      _isItemMutationBusy = true;
    });

    final outcome = await ref
        .read(requestDetailControllerProvider(widget.requestId).notifier)
        .deleteWorkLog(logId: log.id);

    if (!mounted) return;
    setState(() {
      _isItemMutationBusy = false;
    });

    if (outcome.succeeded) {
      ScaffoldMessenger.maybeOf(
        context,
      )?.showSnackBar(const SnackBar(content: Text('Work note deleted.')));
    } else if (outcome.errorMessage != null) {
      ScaffoldMessenger.maybeOf(
        context,
      )?.showSnackBar(SnackBar(content: Text(outcome.errorMessage!)));
    }
  }

  Future<void> _openEditCommentDialog(RequestComment comment) async {
    if (_isItemMutationBusy) return;

    final updated = await showDialog<bool>(
      context: context,
      builder: (_) => _EditCommentDialog(
        requestId: widget.requestId,
        commentId: comment.id,
        initialBody: comment.body,
      ),
    );
    if (!mounted || updated != true) return;
    ScaffoldMessenger.maybeOf(
      context,
    )?.showSnackBar(const SnackBar(content: Text('Comment updated.')));
  }

  Future<void> _confirmAndDeleteComment(RequestComment comment) async {
    if (_isItemMutationBusy) return;

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (_) => _ConfirmDestructiveDialog(
        dialogKey: const Key('delete_comment_dialog'),
        cancelButtonKey: const Key('delete_comment_cancel_button'),
        confirmButtonKey: const Key('delete_comment_confirm_button'),
        title: 'Delete comment?',
        message:
            'Remove this comment from ${widget.detail.referenceNo}? This action cannot be undone.',
        confirmLabel: 'Delete',
      ),
    );
    if (!mounted || confirmed != true) return;

    setState(() {
      _isItemMutationBusy = true;
    });

    final outcome = await ref
        .read(requestDetailControllerProvider(widget.requestId).notifier)
        .deleteComment(commentId: comment.id);

    if (!mounted) return;
    setState(() {
      _isItemMutationBusy = false;
    });

    if (outcome.succeeded) {
      ScaffoldMessenger.maybeOf(
        context,
      )?.showSnackBar(const SnackBar(content: Text('Comment deleted.')));
    } else if (outcome.errorMessage != null) {
      ScaffoldMessenger.maybeOf(
        context,
      )?.showSnackBar(SnackBar(content: Text(outcome.errorMessage!)));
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
    final showResolutionReason =
        (detail.status == RequestStatus.cancelled.wireValue ||
            detail.status == RequestStatus.rejected.wireValue) &&
        detail.resolutionReason.trim().isNotEmpty;

    return RefreshIndicator(
      onRefresh: () async {
        final transientError = await ref
            .read(requestDetailControllerProvider(widget.requestId).notifier)
            .refresh();
        if (transientError != null && context.mounted) {
          ScaffoldMessenger.maybeOf(
            context,
          )?.showSnackBar(SnackBar(content: Text(transientError)));
        }
      },
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.all(AppSpacing.s16),
        children: <Widget>[
          _HeaderCard(detail: detail),
          if (showResolutionReason) ...<Widget>[
            const SizedBox(height: AppSpacing.s12),
            _ResolutionReasonCard(detail: detail),
          ],
          if (technicianTokens.isNotEmpty) ...<Widget>[
            const SizedBox(height: AppSpacing.s12),
            _TechnicianActionsCard(
              tokens: technicianTokens,
              isBusy: _isTechnicianActionBusy || _isItemMutationBusy,
              onStartWork: _openStartWorkDialog,
              onCompleteJob: _openCompleteJobScreen,
              onAddNote: _openAddWorkNoteDialog,
              onAddPhoto: _openAddTechnicianPhotosScreen,
            ),
          ] else if (requesterTokens.isNotEmpty) ...<Widget>[
            const SizedBox(height: AppSpacing.s12),
            _RequesterActionsCard(
              tokens: requesterTokens,
              isBusy: _isAcknowledging || _isItemMutationBusy,
              onEdit: _openEditScreen,
              onAddPhoto: _openAddPhotosScreen,
              onAcknowledge: _openAcknowledgeDialog,
              onReopen: _openReopenRequestDialog,
              onCancel: _openCancelRequestDialog,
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
              onDeletePhoto: _isItemMutationBusy
                  ? null
                  : _confirmAndDeleteAttachment,
              photos: <GalleryPhotoItem>[
                for (final attachment in detail.attachments)
                  GalleryPhotoItem(
                    id: attachment.id,
                    kind: attachment.kind,
                    imageUrl: attachment.fileUrl,
                    uploadedByName: attachment.uploadedBy?.fullName,
                    canDelete: canViewerDeleteAttachment(
                      viewer: widget.currentUser,
                      detail: detail,
                      attachmentKind: attachment.kind,
                    ),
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
            child: _WorkLogsSection(
              workLogs: detail.workLogs,
              detail: detail,
              currentUser: widget.currentUser,
              isBusy: _isTechnicianActionBusy || _isItemMutationBusy,
              onEditLog: _openEditWorkLogDialog,
              onDeleteLog: _confirmAndDeleteWorkLog,
            ),
          ),
          if (detail.rating != null) ...<Widget>[
            const SizedBox(height: AppSpacing.s12),
            _RatingSummaryCard(detail: detail),
          ],
          const SizedBox(height: AppSpacing.s12),
          _DetailSectionCard(
            title: 'Discussion',
            child: _DiscussionSection(
              requestId: widget.requestId,
              detail: detail,
              isBusy: _isItemMutationBusy,
              onEditComment: _openEditCommentDialog,
              onDeleteComment: _confirmAndDeleteComment,
            ),
          ),
          const SizedBox(height: AppSpacing.s24),
        ],
      ),
    );
  }
}

class _AcknowledgeSubmission {
  const _AcknowledgeSubmission({
    required this.note,
    this.rating,
    this.ratingFeedback = '',
  });

  final String note;
  final int? rating;
  final String ratingFeedback;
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
  final TextEditingController _feedbackController = TextEditingController();
  int? _selectedRating;
  String? _ratingError;

  @override
  void dispose() {
    _noteController.dispose();
    _feedbackController.dispose();
    super.dispose();
  }

  void _submit() {
    final feedback = _feedbackController.text.trim();
    if (_selectedRating == null && feedback.isNotEmpty) {
      setState(() {
        _ratingError = 'Select a 1 to 5 star rating to include feedback.';
      });
      return;
    }
    if (feedback.length > 500) {
      setState(() {
        _ratingError = 'Rating feedback must be at most 500 characters.';
      });
      return;
    }
    Navigator.of(context).pop(
      _AcknowledgeSubmission(
        note: _noteController.text,
        rating: _selectedRating,
        ratingFeedback: feedback,
      ),
    );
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
            Text(
              'Service rating (optional)',
              style: textTheme.labelLarge?.copyWith(color: tokens.text),
            ),
            const SizedBox(height: AppSpacing.s8),
            Wrap(
              spacing: AppSpacing.s4,
              runSpacing: AppSpacing.s4,
              children: <Widget>[
                for (var star = 1; star <= 5; star++)
                  Semantics(
                    button: true,
                    selected: _selectedRating == star,
                    label: 'Rate $star out of 5 stars',
                    child: IconButton(
                      key: Key('acknowledge_star_$star'),
                      tooltip: 'Rate $star out of 5 stars',
                      onPressed: () {
                        setState(() {
                          _selectedRating = _selectedRating == star
                              ? null
                              : star;
                          _ratingError = null;
                        });
                      },
                      icon: Icon(
                        (_selectedRating ?? 0) >= star
                            ? Icons.star_rounded
                            : Icons.star_border_rounded,
                        color: (_selectedRating ?? 0) >= star
                            ? tokens.accent
                            : tokens.muted,
                      ),
                    ),
                  ),
              ],
            ),
            if (_ratingError != null) ...<Widget>[
              const SizedBox(height: AppSpacing.s4),
              Text(
                _ratingError!,
                style: textTheme.bodySmall?.copyWith(
                  color: tokens.alertDanger.foreground,
                ),
              ),
            ],
            const SizedBox(height: AppSpacing.s12),
            TextField(
              key: const Key('acknowledge_rating_feedback_field'),
              controller: _feedbackController,
              maxLength: 500,
              minLines: 2,
              maxLines: 3,
              onChanged: (_) {
                if (_ratingError != null) {
                  setState(() => _ratingError = null);
                }
              },
              decoration: InputDecoration(
                labelText: 'Rating feedback (optional)',
                hintText: 'Share how the repair went',
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(AppRadii.control),
                ),
              ),
            ),
            const SizedBox(height: AppSpacing.s12),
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
          onPressed: _submit,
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
              if (SlaPill.labelFor(detail.slaState) != null)
                SlaPill(slaState: detail.slaState),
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
          if (detail.slaDueAt != null) ...<Widget>[
            const SizedBox(height: AppSpacing.s4),
            Text(
              'SLA due ${formatManilaDateTime(detail.slaDueAt!)}',
              key: const Key('detail_sla_due_text'),
              style: textTheme.bodySmall?.copyWith(color: tokens.muted),
            ),
          ],
        ],
      ),
    );
  }
}

class _ResolutionReasonCard extends StatelessWidget {
  const _ResolutionReasonCard({required this.detail});

  final RequestDetail detail;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final isRejected = detail.status == RequestStatus.rejected.wireValue;
    final title = isRejected ? 'Rejection reason' : 'Cancellation reason';
    final colorPair = isRejected ? tokens.alertDanger : tokens.statusCancelled;

    return Container(
      key: const Key('request_resolution_reason_card'),
      width: double.infinity,
      padding: const EdgeInsets.all(AppSpacing.s16),
      decoration: BoxDecoration(
        color: tokens.surface,
        borderRadius: BorderRadius.circular(AppRadii.card),
        border: Border.all(color: tokens.border, width: AppSpacing.hairline),
      ),
      child: _CalloutNoteBox(
        title: title,
        body: detail.resolutionReason.trim(),
        colorPair: colorPair,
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
    required this.onReopen,
    required this.onCancel,
  });

  final List<String> tokens;
  final bool isBusy;
  final VoidCallback onEdit;
  final VoidCallback onAddPhoto;
  final VoidCallback onAcknowledge;
  final VoidCallback onReopen;
  final VoidCallback onCancel;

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
      case 'reopen':
        return SizedBox(
          width: double.infinity,
          child: ConstrainedBox(
            constraints: const BoxConstraints(
              minHeight: AppSpacing.minTouchTarget,
            ),
            child: OutlinedButton.icon(
              key: const Key('request_action_reopen'),
              onPressed: isBusy ? null : onReopen,
              icon: Icon(
                Icons.replay_rounded,
                size: AppSpacing.s20,
                color: themeTokens.accent,
              ),
              label: Text(
                'Dispute / Reopen',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: textTheme.labelLarge?.copyWith(color: themeTokens.text),
              ),
            ),
          ),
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
                'Add evidence photo',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: textTheme.labelLarge?.copyWith(color: themeTokens.text),
              ),
            ),
          ),
        );
      case 'cancel':
        return SizedBox(
          width: double.infinity,
          child: ConstrainedBox(
            constraints: const BoxConstraints(
              minHeight: AppSpacing.minTouchTarget,
            ),
            child: OutlinedButton.icon(
              key: const Key('request_action_cancel'),
              style: OutlinedButton.styleFrom(
                side: BorderSide(
                  color: themeTokens.danger,
                  width: AppSpacing.hairline,
                ),
              ),
              onPressed: isBusy ? null : onCancel,
              icon: Icon(
                Icons.cancel_outlined,
                size: AppSpacing.s20,
                color: themeTokens.danger,
              ),
              label: Text(
                'Cancel request',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: textTheme.labelLarge?.copyWith(
                  color: themeTokens.danger,
                ),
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

class _RequiredReasonActionDialog extends StatefulWidget {
  const _RequiredReasonActionDialog({
    required this.dialogKey,
    required this.fieldKey,
    required this.dismissButtonKey,
    required this.confirmButtonKey,
    required this.title,
    required this.description,
    required this.fieldLabel,
    required this.fieldHint,
    required this.emptyValidationMessage,
    required this.confirmLabel,
    required this.submittingLabel,
    required this.isDestructive,
    required this.onSubmit,
  });

  final Key dialogKey;
  final Key fieldKey;
  final Key dismissButtonKey;
  final Key confirmButtonKey;
  final String title;
  final String description;
  final String fieldLabel;
  final String fieldHint;
  final String emptyValidationMessage;
  final String confirmLabel;
  final String submittingLabel;
  final bool isDestructive;
  final Future<RequestActionOutcome> Function(String reason) onSubmit;

  @override
  State<_RequiredReasonActionDialog> createState() =>
      _RequiredReasonActionDialogState();
}

class _RequiredReasonActionDialogState
    extends State<_RequiredReasonActionDialog> {
  final TextEditingController _reasonController = TextEditingController();
  bool _isSubmitting = false;
  String? _errorText;

  @override
  void dispose() {
    _reasonController.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_isSubmitting) return;
    final trimmed = _reasonController.text.trim();
    if (trimmed.isEmpty) {
      setState(() {
        _errorText = widget.emptyValidationMessage;
      });
      return;
    }

    setState(() {
      _isSubmitting = true;
      _errorText = null;
    });

    final outcome = await widget.onSubmit(trimmed);
    if (!mounted) return;
    if (outcome.succeeded) {
      Navigator.of(context).pop(outcome.updatedDetail);
      return;
    }

    setState(() {
      _isSubmitting = false;
      _errorText = outcome.errorMessage ?? 'Unable to complete action.';
    });
  }

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final textTheme = Theme.of(context).textTheme;

    return AlertDialog(
      key: widget.dialogKey,
      backgroundColor: tokens.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppRadii.card),
        side: BorderSide(color: tokens.border, width: AppSpacing.hairline),
      ),
      title: Text(
        widget.title,
        style: textTheme.titleLarge?.copyWith(color: tokens.text),
      ),
      content: SingleChildScrollView(
        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Text(
              widget.description,
              style: textTheme.bodyMedium?.copyWith(color: tokens.muted),
            ),
            const SizedBox(height: AppSpacing.s16),
            AppTextField(
              textFieldKey: widget.fieldKey,
              controller: _reasonController,
              label: widget.fieldLabel,
              hint: widget.fieldHint,
              errorText: _errorText,
              enabled: !_isSubmitting,
              keyboardType: TextInputType.multiline,
              minLines: 2,
              maxLines: 4,
              onChanged: (_) {
                if (_errorText != null) {
                  setState(() {
                    _errorText = null;
                  });
                }
              },
            ),
          ],
        ),
      ),
      actions: <Widget>[
        TextButton(
          key: widget.dismissButtonKey,
          onPressed: _isSubmitting ? null : () => Navigator.of(context).pop(),
          child: const Text('Back'),
        ),
        FilledButton(
          key: widget.confirmButtonKey,
          style: widget.isDestructive
              ? FilledButton.styleFrom(backgroundColor: tokens.danger)
              : null,
          onPressed: _isSubmitting ? null : _submit,
          child: Text(
            _isSubmitting ? widget.submittingLabel : widget.confirmLabel,
          ),
        ),
      ],
    );
  }
}

class _EditWorkNoteDialog extends ConsumerStatefulWidget {
  const _EditWorkNoteDialog({
    required this.requestId,
    required this.logId,
    required this.initialNotes,
  });

  final int requestId;
  final int logId;
  final String initialNotes;

  @override
  ConsumerState<_EditWorkNoteDialog> createState() =>
      _EditWorkNoteDialogState();
}

class _EditWorkNoteDialogState extends ConsumerState<_EditWorkNoteDialog> {
  late final TextEditingController _notesController = TextEditingController(
    text: widget.initialNotes,
  );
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
        .updateWorkLog(logId: widget.logId, notes: trimmed);

    if (!mounted) return;
    if (outcome.succeeded) {
      Navigator.of(context).pop(true);
      return;
    }

    setState(() {
      _isSaving = false;
      _errorText = outcome.errorMessage ?? 'Unable to update work note.';
    });
  }

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final textTheme = Theme.of(context).textTheme;

    return AlertDialog(
      key: const Key('edit_work_note_dialog'),
      backgroundColor: tokens.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppRadii.card),
        side: BorderSide(color: tokens.border, width: AppSpacing.hairline),
      ),
      title: Text(
        'Edit work note',
        style: textTheme.titleLarge?.copyWith(color: tokens.text),
      ),
      content: SingleChildScrollView(
        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
        child: AppTextField(
          textFieldKey: const Key('edit_work_note_field'),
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
          key: const Key('edit_work_note_cancel_button'),
          onPressed: _isSaving ? null : () => Navigator.of(context).pop(false),
          child: const Text('Cancel'),
        ),
        FilledButton(
          key: const Key('edit_work_note_save_button'),
          onPressed: _isSaving ? null : _save,
          child: Text(_isSaving ? 'Saving...' : 'Save changes'),
        ),
      ],
    );
  }
}

class _ConfirmDestructiveDialog extends StatelessWidget {
  const _ConfirmDestructiveDialog({
    required this.dialogKey,
    required this.cancelButtonKey,
    required this.confirmButtonKey,
    required this.title,
    required this.message,
    required this.confirmLabel,
  });

  final Key dialogKey;
  final Key cancelButtonKey;
  final Key confirmButtonKey;
  final String title;
  final String message;
  final String confirmLabel;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final textTheme = Theme.of(context).textTheme;

    return AlertDialog(
      key: dialogKey,
      backgroundColor: tokens.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppRadii.card),
        side: BorderSide(color: tokens.border, width: AppSpacing.hairline),
      ),
      title: Text(
        title,
        style: textTheme.titleLarge?.copyWith(color: tokens.text),
      ),
      content: SingleChildScrollView(
        child: Text(
          message,
          style: textTheme.bodyMedium?.copyWith(color: tokens.muted),
        ),
      ),
      actions: <Widget>[
        TextButton(
          key: cancelButtonKey,
          onPressed: () => Navigator.of(context).pop(false),
          child: const Text('Cancel'),
        ),
        FilledButton(
          key: confirmButtonKey,
          style: FilledButton.styleFrom(backgroundColor: tokens.danger),
          onPressed: () => Navigator.of(context).pop(true),
          child: Text(confirmLabel),
        ),
      ],
    );
  }
}

class _WorkLogsSection extends StatelessWidget {
  const _WorkLogsSection({
    required this.workLogs,
    required this.detail,
    required this.currentUser,
    required this.isBusy,
    required this.onEditLog,
    required this.onDeleteLog,
  });

  final List<WorkLogItem> workLogs;
  final RequestDetail detail;
  final AuthUser? currentUser;
  final bool isBusy;
  final ValueChanged<WorkLogItem> onEditLog;
  final ValueChanged<WorkLogItem> onDeleteLog;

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
          _WorkLogTile(
            item: workLogs[i],
            canManage: canViewerManageWorkLog(
              viewer: currentUser,
              detail: detail,
              log: workLogs[i],
            ),
            isBusy: isBusy,
            onEdit: () => onEditLog(workLogs[i]),
            onDelete: () => onDeleteLog(workLogs[i]),
          ),
        ],
      ],
    );
  }
}

class _WorkLogTile extends StatelessWidget {
  const _WorkLogTile({
    required this.item,
    required this.canManage,
    required this.isBusy,
    required this.onEdit,
    required this.onDelete,
  });

  final WorkLogItem item;
  final bool canManage;
  final bool isBusy;
  final VoidCallback onEdit;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final textTheme = Theme.of(context).textTheme;
    final author = item.technician?.fullName ?? 'Technician';
    final timestamp = item.createdAt == null
        ? null
        : formatManilaDateTime(item.createdAt!);

    return Container(
      key: Key('work_log_tile_${item.id}'),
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
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Expanded(
                child: Wrap(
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
                        style: textTheme.bodySmall?.copyWith(
                          color: tokens.muted,
                        ),
                      ),
                  ],
                ),
              ),
              if (canManage) ...<Widget>[
                IconButton(
                  key: Key('work_log_edit_${item.id}'),
                  tooltip: 'Edit work log',
                  constraints: const BoxConstraints(
                    minWidth: AppSpacing.minTouchTarget,
                    minHeight: AppSpacing.minTouchTarget,
                  ),
                  onPressed: isBusy ? null : onEdit,
                  icon: Icon(
                    Icons.edit_outlined,
                    size: AppSpacing.s20,
                    color: tokens.accent,
                  ),
                ),
                IconButton(
                  key: Key('work_log_delete_${item.id}'),
                  tooltip: 'Delete work log',
                  constraints: const BoxConstraints(
                    minWidth: AppSpacing.minTouchTarget,
                    minHeight: AppSpacing.minTouchTarget,
                  ),
                  onPressed: isBusy ? null : onDelete,
                  icon: Icon(
                    Icons.delete_outline_rounded,
                    size: AppSpacing.s20,
                    color: tokens.danger,
                  ),
                ),
              ],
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

class _RatingSummaryCard extends StatelessWidget {
  const _RatingSummaryCard({required this.detail});

  final RequestDetail detail;

  @override
  Widget build(BuildContext context) {
    final rating = detail.rating;
    if (rating == null) return const SizedBox.shrink();

    final tokens = context.tokens;
    final textTheme = Theme.of(context).textTheme;

    return _DetailSectionCard(
      title: 'Satisfaction rating',
      child: Column(
        key: const Key('detail_rating_card'),
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Wrap(
            spacing: AppSpacing.s8,
            runSpacing: AppSpacing.s4,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: <Widget>[
              Row(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  for (var star = 1; star <= 5; star++)
                    Icon(
                      star <= rating
                          ? Icons.star_rounded
                          : Icons.star_border_rounded,
                      size: AppSpacing.s20,
                      color: star <= rating ? tokens.accent : tokens.muted,
                    ),
                ],
              ),
              Text(
                '$rating / 5',
                style: textTheme.labelLarge?.copyWith(
                  color: tokens.text,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
          if (detail.ratingFeedback.trim().isNotEmpty) ...<Widget>[
            const SizedBox(height: AppSpacing.s8),
            Text(
              detail.ratingFeedback.trim(),
              style: textTheme.bodyMedium?.copyWith(color: tokens.text),
            ),
          ],
          if (detail.ratedAt != null) ...<Widget>[
            const SizedBox(height: AppSpacing.s8),
            Text(
              'Rated ${formatManilaDateTime(detail.ratedAt!)}',
              style: textTheme.bodySmall?.copyWith(color: tokens.muted),
            ),
          ],
        ],
      ),
    );
  }
}

class _DiscussionSection extends ConsumerStatefulWidget {
  const _DiscussionSection({
    required this.requestId,
    required this.detail,
    required this.isBusy,
    required this.onEditComment,
    required this.onDeleteComment,
  });

  final int requestId;
  final RequestDetail detail;
  final bool isBusy;
  final ValueChanged<RequestComment> onEditComment;
  final ValueChanged<RequestComment> onDeleteComment;

  @override
  ConsumerState<_DiscussionSection> createState() => _DiscussionSectionState();
}

class _DiscussionSectionState extends ConsumerState<_DiscussionSection> {
  final TextEditingController _composerController = TextEditingController();
  bool _isSending = false;
  String? _composerError;

  static const Set<String> _terminalStatuses = <String>{
    'closed',
    'cancelled',
    'rejected',
  };

  @override
  void dispose() {
    _composerController.dispose();
    super.dispose();
  }

  Future<void> _sendComment() async {
    if (_isSending) return;
    final trimmed = _composerController.text.trim();
    if (trimmed.isEmpty) {
      setState(() {
        _composerError = 'Enter a comment before sending.';
      });
      return;
    }

    setState(() {
      _isSending = true;
      _composerError = null;
    });

    final outcome = await ref
        .read(requestDetailControllerProvider(widget.requestId).notifier)
        .createComment(body: trimmed);

    if (!mounted) return;
    if (outcome.succeeded) {
      _composerController.clear();
      setState(() {
        _isSending = false;
        _composerError = null;
      });
      ScaffoldMessenger.maybeOf(
        context,
      )?.showSnackBar(const SnackBar(content: Text('Comment sent.')));
    } else {
      setState(() {
        _isSending = false;
        _composerError = outcome.errorMessage;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final textTheme = Theme.of(context).textTheme;
    final comments = widget.detail.comments;
    final canPost = !_terminalStatuses.contains(
      widget.detail.status.trim().toLowerCase(),
    );

    return Column(
      key: const Key('discussion_section'),
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        if (comments.isEmpty)
          Text(
            'No comments yet.',
            style: textTheme.bodyMedium?.copyWith(color: tokens.muted),
          )
        else
          Column(
            children: <Widget>[
              for (var i = 0; i < comments.length; i++) ...<Widget>[
                if (i > 0) const SizedBox(height: AppSpacing.s8),
                _CommentCard(
                  comment: comments[i],
                  isBusy: widget.isBusy || _isSending,
                  onEdit: () => widget.onEditComment(comments[i]),
                  onDelete: () => widget.onDeleteComment(comments[i]),
                ),
              ],
            ],
          ),
        if (canPost) ...<Widget>[
          const SizedBox(height: AppSpacing.s12),
          const Divider(height: AppSpacing.hairline),
          const SizedBox(height: AppSpacing.s12),
          TextField(
            key: const Key('comment_composer_field'),
            controller: _composerController,
            enabled: !_isSending,
            minLines: 2,
            maxLines: 4,
            maxLength: 2000,
            onChanged: (_) {
              if (_composerError != null) {
                setState(() => _composerError = null);
              }
            },
            decoration: InputDecoration(
              hintText: 'Write a comment...',
              errorText: _composerError,
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(AppRadii.control),
              ),
            ),
          ),
          const SizedBox(height: AppSpacing.s8),
          Align(
            alignment: Alignment.centerRight,
            child: FilledButton.icon(
              key: const Key('comment_send_button'),
              onPressed: _isSending ? null : _sendComment,
              icon: _isSending
                  ? const SizedBox(
                      width: AppSpacing.s16,
                      height: AppSpacing.s16,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.send_rounded, size: AppSpacing.s16),
              label: Text(_isSending ? 'Sending...' : 'Send'),
            ),
          ),
        ],
      ],
    );
  }
}

class _CommentCard extends StatelessWidget {
  const _CommentCard({
    required this.comment,
    required this.isBusy,
    required this.onEdit,
    required this.onDelete,
  });

  final RequestComment comment;
  final bool isBusy;
  final VoidCallback onEdit;
  final VoidCallback onDelete;

  static String _roleLabel(String rawRole) {
    switch (rawRole.trim().toLowerCase()) {
      case 'admin':
        return 'Admin';
      case 'technician':
        return 'Technician';
      case 'requester':
        return 'Requester';
      default:
        return rawRole.trim();
    }
  }

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final textTheme = Theme.of(context).textTheme;
    final roleLabel = _roleLabel(comment.authorRole);

    return Container(
      key: Key('comment_card_${comment.id}'),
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
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Expanded(
                child: Wrap(
                  spacing: AppSpacing.s8,
                  runSpacing: AppSpacing.s4,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: <Widget>[
                    Text(
                      comment.authorName,
                      style: textTheme.labelLarge?.copyWith(color: tokens.text),
                    ),
                    if (roleLabel.isNotEmpty)
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: AppSpacing.s8,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: tokens.surface,
                          borderRadius: BorderRadius.circular(AppRadii.chip),
                          border: Border.all(
                            color: tokens.border,
                            width: AppSpacing.hairline,
                          ),
                        ),
                        child: Text(
                          roleLabel,
                          style: textTheme.labelSmall?.copyWith(
                            color: tokens.muted,
                          ),
                        ),
                      ),
                    if (comment.isEdited)
                      Text(
                        '(edited)',
                        style: textTheme.bodySmall?.copyWith(
                          color: tokens.muted,
                        ),
                      ),
                  ],
                ),
              ),
              if (comment.canEdit)
                IconButton(
                  key: Key('comment_edit_${comment.id}'),
                  tooltip: 'Edit comment',
                  constraints: const BoxConstraints(
                    minWidth: AppSpacing.minTouchTarget,
                    minHeight: AppSpacing.minTouchTarget,
                  ),
                  onPressed: isBusy ? null : onEdit,
                  icon: Icon(
                    Icons.edit_outlined,
                    size: AppSpacing.s20,
                    color: tokens.accent,
                  ),
                ),
              if (comment.canDelete)
                IconButton(
                  key: Key('comment_delete_${comment.id}'),
                  tooltip: 'Delete comment',
                  constraints: const BoxConstraints(
                    minWidth: AppSpacing.minTouchTarget,
                    minHeight: AppSpacing.minTouchTarget,
                  ),
                  onPressed: isBusy ? null : onDelete,
                  icon: Icon(
                    Icons.delete_outline_rounded,
                    size: AppSpacing.s20,
                    color: tokens.danger,
                  ),
                ),
            ],
          ),
          const SizedBox(height: AppSpacing.s4),
          Text(
            formatManilaDateTime(comment.createdAt),
            style: textTheme.bodySmall?.copyWith(color: tokens.muted),
          ),
          const SizedBox(height: AppSpacing.s8),
          Text(
            comment.body,
            style: textTheme.bodyMedium?.copyWith(color: tokens.text),
          ),
        ],
      ),
    );
  }
}

class _EditCommentDialog extends ConsumerStatefulWidget {
  const _EditCommentDialog({
    required this.requestId,
    required this.commentId,
    required this.initialBody,
  });

  final int requestId;
  final int commentId;
  final String initialBody;

  @override
  ConsumerState<_EditCommentDialog> createState() => _EditCommentDialogState();
}

class _EditCommentDialogState extends ConsumerState<_EditCommentDialog> {
  late final TextEditingController _controller;
  bool _isSaving = false;
  String? _errorText;

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(text: widget.initialBody);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_isSaving) return;
    final trimmed = _controller.text.trim();
    if (trimmed.isEmpty) {
      setState(() => _errorText = 'Enter a comment before saving.');
      return;
    }

    setState(() {
      _isSaving = true;
      _errorText = null;
    });

    final outcome = await ref
        .read(requestDetailControllerProvider(widget.requestId).notifier)
        .updateComment(commentId: widget.commentId, body: trimmed);

    if (!mounted) return;
    if (outcome.succeeded) {
      Navigator.of(context).pop(true);
      return;
    }
    setState(() {
      _isSaving = false;
      _errorText = outcome.errorMessage ?? 'Unable to save comment.';
    });
  }

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final textTheme = Theme.of(context).textTheme;

    return AlertDialog(
      key: const Key('edit_comment_dialog'),
      backgroundColor: tokens.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppRadii.card),
        side: BorderSide(color: tokens.border, width: AppSpacing.hairline),
      ),
      title: Text(
        'Edit comment',
        style: textTheme.titleLarge?.copyWith(color: tokens.text),
      ),
      content: SingleChildScrollView(
        child: TextField(
          key: const Key('edit_comment_field'),
          controller: _controller,
          enabled: !_isSaving,
          minLines: 2,
          maxLines: 5,
          maxLength: 2000,
          decoration: InputDecoration(
            labelText: 'Comment',
            errorText: _errorText,
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(AppRadii.control),
            ),
          ),
        ),
      ),
      actions: <Widget>[
        TextButton(
          key: const Key('edit_comment_cancel_button'),
          onPressed: _isSaving ? null : () => Navigator.of(context).pop(false),
          child: const Text('Cancel'),
        ),
        FilledButton(
          key: const Key('edit_comment_save_button'),
          onPressed: _isSaving ? null : _save,
          child: Text(_isSaving ? 'Saving...' : 'Save'),
        ),
      ],
    );
  }
}

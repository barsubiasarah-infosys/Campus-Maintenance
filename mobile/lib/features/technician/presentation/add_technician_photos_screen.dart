import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/theme/app_tokens.dart';
import '../../../core/widgets/empty_state.dart';
import '../../../core/widgets/offline_banner.dart';
import '../../../core/widgets/photo_picker.dart';
import '../../../core/widgets/primary_button.dart';
import '../../requests/domain/request_models.dart';
import '../../requests/presentation/request_form_widgets.dart';
import '../application/add_technician_photos_controller.dart';

/// Screen for technicians to upload `before` or `after` photos onto an assigned
/// `in_progress` job (`POST /api/v1/requests/{id}/attachments/`) with
/// sequential upload and partial-failure retry.
class AddTechnicianPhotosScreen extends ConsumerWidget {
  const AddTechnicianPhotosScreen({
    super.key,
    required this.requestId,
    required this.referenceNo,
    required this.existingBeforeCount,
    required this.existingAfterCount,
    this.initialKind = AttachmentKind.before,
  });

  final int requestId;
  final String referenceNo;
  final int existingBeforeCount;
  final int existingAfterCount;
  final String initialKind;

  TechnicianPhotosArgs get _args => (
    requestId: requestId,
    existingBeforeCount: existingBeforeCount,
    existingAfterCount: existingAfterCount,
    initialKind: initialKind,
  );

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(addTechnicianPhotosControllerProvider(_args));
    final notifier = ref.read(
      addTechnicianPhotosControllerProvider(_args).notifier,
    );
    final tokens = context.tokens;
    final textTheme = Theme.of(context).textTheme;
    final bothFull =
        state.remainingBefore <= 0 &&
        state.remainingAfter <= 0 &&
        !state.hasAttemptedUpload;

    return Scaffold(
      appBar: AppBar(
        title: Text('Add job photos • $referenceNo'),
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
              child: bothFull
                  ? const EmptyState(
                      icon: Icons.photo_library_outlined,
                      message: 'Maximum of 5 before and 5 after photos already attached to this job.',
                    )
                  : SingleChildScrollView(
                      padding: const EdgeInsets.all(AppSpacing.s16),
                      child: state.hasAttemptedUpload
                          ? _TechnicianUploadRecoveryContent(
                              state: state,
                              onRetry: () async {
                                final allDone = await notifier
                                    .retryFailedPhotos();
                                if (allDone && context.mounted) {
                                  Navigator.of(context).maybePop(true);
                                }
                              },
                              onDone: () =>
                                  Navigator.of(context).maybePop(true),
                            )
                          : Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: <Widget>[
                                if (state.bannerMessage != null) ...<Widget>[
                                  RequestFormAlertBanner(
                                    icon: Icons.error_outline_rounded,
                                    message: state.bannerMessage!,
                                    colorPair: tokens.alertDanger,
                                  ),
                                  const SizedBox(height: AppSpacing.s16),
                                ],
                                RequestFormSectionCard(
                                  title: 'Photo category',
                                  child: Wrap(
                                    spacing: AppSpacing.s8,
                                    runSpacing: AppSpacing.s8,
                                    children: <Widget>[
                                      _KindChoiceChip(
                                        chipKey: const Key(
                                          'technician_photo_kind_before',
                                        ),
                                        label:
                                            'Before (${state.existingBeforeCount}/5)',
                                        selected:
                                            state.selectedKind ==
                                            AttachmentKind.before,
                                        onTap: () => notifier.selectKind(
                                          AttachmentKind.before,
                                        ),
                                      ),
                                      _KindChoiceChip(
                                        chipKey: const Key(
                                          'technician_photo_kind_after',
                                        ),
                                        label:
                                            'After (${state.existingAfterCount}/5)',
                                        selected:
                                            state.selectedKind ==
                                            AttachmentKind.after,
                                        onTap: () => notifier.selectKind(
                                          AttachmentKind.after,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                const SizedBox(height: AppSpacing.s16),
                                RequestFormSectionCard(
                                  title:
                                      'Select ${state.kindLabel.toLowerCase()} photos',
                                  child: state.maxSelectable <= 0
                                      ? Text(
                                          'Maximum of 5 ${state.kindLabel.toLowerCase()} photos already uploaded. Switch category above to add more.',
                                          style: textTheme.bodyMedium?.copyWith(
                                            color: tokens.muted,
                                          ),
                                        )
                                      : Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: <Widget>[
                                            PhotoPicker(
                                              key: ValueKey<String>(
                                                'technician_photo_picker_${state.selectedKind}',
                                              ),
                                              maxPhotos: state.maxSelectable,
                                              initialPhotos:
                                                  state.selectedPhotos,
                                              onChanged:
                                                  notifier.setSelectedPhotos,
                                            ),
                                            const SizedBox(
                                              height: AppSpacing.s8,
                                            ),
                                            Text(
                                              'You can add up to ${state.maxSelectable} more ${state.kindLabel.toLowerCase()} photo(s) (JPEG, PNG, or WebP, max 5 MB each).',
                                              style: textTheme.bodySmall
                                                  ?.copyWith(
                                                    color: tokens.muted,
                                                  ),
                                            ),
                                          ],
                                        ),
                                ),
                                const SizedBox(height: AppSpacing.s24),
                                PrimaryButton(
                                  key: const Key(
                                    'technician_upload_photos_button',
                                  ),
                                  label: state.isUploading
                                      ? (state.progressText ?? 'Uploading...')
                                      : 'Upload ${state.kindLabel.toLowerCase()} photos',
                                  isLoading: state.isUploading,
                                  onPressed: state.maxSelectable <= 0
                                      ? null
                                      : () async {
                                          final allDone = await notifier
                                              .uploadSelected();
                                          if (allDone && context.mounted) {
                                            Navigator.of(context)
                                                .maybePop(true);
                                          }
                                        },
                                ),
                              ],
                            ),
                    ),
            ),
          ],
        ),
      ),
    );
  }
}

class _KindChoiceChip extends StatelessWidget {
  const _KindChoiceChip({
    required this.chipKey,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final Key chipKey;
  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final textTheme = Theme.of(context).textTheme;

    return Semantics(
      button: true,
      selected: selected,
      child: Material(
        color: selected ? tokens.accentSoft : tokens.surface,
        shape: StadiumBorder(
          side: BorderSide(
            color: selected ? tokens.accent : tokens.border,
            width: AppSpacing.hairline,
          ),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          key: chipKey,
          onTap: onTap,
          customBorder: const StadiumBorder(),
          child: ConstrainedBox(
            constraints: const BoxConstraints(
              minHeight: AppSpacing.minTouchTarget,
            ),
            child: Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: AppSpacing.s16,
                vertical: AppSpacing.s8,
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  if (selected) ...<Widget>[
                    Icon(
                      Icons.check_rounded,
                      size: AppSpacing.s16,
                      color: tokens.accent,
                    ),
                    const SizedBox(width: AppSpacing.s4),
                  ],
                  Flexible(
                    child: Text(
                      label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: textTheme.labelLarge?.copyWith(
                        color: selected ? tokens.accent : tokens.text,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _TechnicianUploadRecoveryContent extends StatelessWidget {
  const _TechnicianUploadRecoveryContent({
    required this.state,
    required this.onRetry,
    required this.onDone,
  });

  final AddTechnicianPhotosState state;
  final VoidCallback onRetry;
  final VoidCallback onDone;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final textTheme = Theme.of(context).textTheme;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        if (state.hasFailedPhotos && !state.isUploading) ...<Widget>[
          RequestFormAlertBanner(
            icon: Icons.warning_amber_rounded,
            message: state.stateChangedOnServer
                ? 'This job status changed on the server and no longer accepts photo uploads.'
                : '${state.failedPhotoCount} photo upload(s) failed. Retry the failed photos below or return to the job.',
            colorPair: tokens.alertWarning,
          ),
          const SizedBox(height: AppSpacing.s16),
        ],
        RequestFormSectionCard(
          title: 'Photo upload status',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              for (var i = 0; i < state.uploads.length; i++) ...<Widget>[
                if (i > 0) const SizedBox(height: AppSpacing.s12),
                PhotoUploadStatusTile(status: state.uploads[i]),
              ],
            ],
          ),
        ),
        const SizedBox(height: AppSpacing.s24),
        if (!state.stateChangedOnServer) ...<Widget>[
          PrimaryButton(
            key: const Key('technician_photo_retry_failed_button'),
            label: state.isUploading
                ? (state.progressText ?? 'Uploading...')
                : 'Retry failed photos',
            isLoading: state.isUploading,
            onPressed: onRetry,
          ),
          const SizedBox(height: AppSpacing.s12),
        ],
        SizedBox(
          width: double.infinity,
          child: OutlinedButton(
            key: const Key('technician_photo_done_button'),
            onPressed: state.isUploading ? null : onDone,
            child: Text(
              'Back to job',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: textTheme.labelLarge?.copyWith(color: tokens.text),
            ),
          ),
        ),
      ],
    );
  }
}

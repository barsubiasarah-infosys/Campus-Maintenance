import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/theme/app_tokens.dart';
import '../../../core/widgets/empty_state.dart';
import '../../../core/widgets/offline_banner.dart';
import '../../../core/widgets/photo_picker.dart';
import '../../../core/widgets/primary_button.dart';
import '../application/add_evidence_photos_controller.dart';
import 'request_form_widgets.dart';

/// Screen for uploading additional `evidence` photos (`add_photo` action) onto
/// a `submitted` request with M7-equivalent partial-failure tracking and retry.
class AddEvidencePhotosScreen extends ConsumerWidget {
  const AddEvidencePhotosScreen({
    super.key,
    required this.requestId,
    required this.referenceNo,
    required this.existingEvidenceCount,
  });

  final int requestId;
  final String referenceNo;
  final int existingEvidenceCount;

  AddPhotosArgs get _args =>
      (requestId: requestId, existingEvidenceCount: existingEvidenceCount);

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(addEvidencePhotosControllerProvider(_args));
    final notifier = ref.read(
      addEvidencePhotosControllerProvider(_args).notifier,
    );
    final tokens = context.tokens;
    final textTheme = Theme.of(context).textTheme;

    return Scaffold(
      appBar: AppBar(
        title: Text('Add photos • $referenceNo'),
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
              child: state.maxSelectable <= 0 && !state.hasAttemptedUpload
                  ? const EmptyState(
                      icon: Icons.photo_library_outlined,
                      message: 'Maximum of 5 evidence photos already attached to this request.',
                    )
                  : SingleChildScrollView(
                      padding: const EdgeInsets.all(AppSpacing.s16),
                      child: state.hasAttemptedUpload
                          ? _UploadRecoveryContent(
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
                                  title: 'Select evidence photos',
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: <Widget>[
                                      PhotoPicker(
                                        key: const Key(
                                          'add_evidence_photo_picker',
                                        ),
                                        maxPhotos: state.maxSelectable,
                                        initialPhotos: state.selectedPhotos,
                                        onChanged: notifier.setSelectedPhotos,
                                      ),
                                      const SizedBox(height: AppSpacing.s8),
                                      Text(
                                        'You can add up to ${state.maxSelectable} more evidence photo(s) (JPEG, PNG, or WebP, max 5 MB each).',
                                        style: textTheme.bodySmall?.copyWith(
                                          color: tokens.muted,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                const SizedBox(height: AppSpacing.s24),
                                PrimaryButton(
                                  key: const Key('add_evidence_upload_button'),
                                  label: state.isUploading
                                      ? (state.progressText ?? 'Uploading...')
                                      : 'Upload photos',
                                  isLoading: state.isUploading,
                                  onPressed: () async {
                                    final allDone = await notifier
                                        .uploadSelected();
                                    if (allDone && context.mounted) {
                                      Navigator.of(context).maybePop(true);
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

class _UploadRecoveryContent extends StatelessWidget {
  const _UploadRecoveryContent({
    required this.state,
    required this.onRetry,
    required this.onDone,
  });

  final AddEvidencePhotosState state;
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
                ? 'This request status changed on the server and no longer accepts evidence photos.'
                : '${state.failedPhotoCount} photo upload(s) failed. Retry the failed photos below or return to the request.',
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
            key: const Key('add_photo_retry_failed_button'),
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
            key: const Key('add_photo_done_button'),
            onPressed: state.isUploading ? null : onDone,
            child: Text(
              'Back to request',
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

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/theme/app_tokens.dart';
import '../../../core/widgets/app_text_field.dart';
import '../../../core/widgets/offline_banner.dart';
import '../../../core/widgets/photo_picker.dart';
import '../../../core/widgets/primary_button.dart';
import '../../requests/presentation/request_form_widgets.dart';
import '../application/complete_job_controller.dart';

/// Screen for marking an `in_progress` job as completed (`POST requests/{id}/complete/`),
/// requiring `completion_notes` and at least one `after` photo.
class CompleteJobScreen extends ConsumerStatefulWidget {
  const CompleteJobScreen({
    super.key,
    required this.requestId,
    required this.referenceNo,
    required this.existingAfterCount,
  });

  final int requestId;
  final String referenceNo;
  final int existingAfterCount;

  @override
  ConsumerState<CompleteJobScreen> createState() => _CompleteJobScreenState();
}

class _CompleteJobScreenState extends ConsumerState<CompleteJobScreen> {
  final TextEditingController _notesController = TextEditingController();

  CompleteJobArgs get _args => (
    requestId: widget.requestId,
    existingAfterCount: widget.existingAfterCount,
  );

  @override
  void dispose() {
    _notesController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(completeJobControllerProvider(_args));
    final notifier = ref.read(completeJobControllerProvider(_args).notifier);
    final tokens = context.tokens;
    final textTheme = Theme.of(context).textTheme;

    return Scaffold(
      appBar: AppBar(
        title: Text('Complete job • ${widget.referenceNo}'),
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
              child: SingleChildScrollView(
                keyboardDismissBehavior:
                    ScrollViewKeyboardDismissBehavior.onDrag,
                padding: const EdgeInsets.all(AppSpacing.s16),
                child: Column(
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
                      title: 'Completion summary',
                      child: AppTextField(
                        textFieldKey: const Key('complete_job_notes_field'),
                        controller: _notesController,
                        label: 'Completion notes',
                        hint:
                            'Describe the repair performed and parts replaced',
                        errorText: state.completionNotesError,
                        enabled: !state.isSubmitting,
                        keyboardType: TextInputType.multiline,
                        minLines: 3,
                        maxLines: 6,
                        onChanged: notifier.setCompletionNotes,
                      ),
                    ),
                    const SizedBox(height: AppSpacing.s16),
                    RequestFormSectionCard(
                      title: 'After photos',
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: <Widget>[
                          if (state.uploadedAfterCount > 0) ...<Widget>[
                            RequestFormAlertBanner(
                              icon: Icons.check_circle_outline_rounded,
                              message:
                                  '${state.uploadedAfterCount} after photo(s) already uploaded on this job.',
                              colorPair: tokens.alertSuccess,
                            ),
                            const SizedBox(height: AppSpacing.s12),
                          ] else ...<Widget>[
                            Text(
                              'At least one after photo is required to complete this job.',
                              style: textTheme.bodySmall?.copyWith(
                                color: tokens.muted,
                              ),
                            ),
                            const SizedBox(height: AppSpacing.s12),
                          ],
                          if (state.hasAttemptedUpload)
                            Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: <Widget>[
                                for (
                                  var i = 0;
                                  i < state.uploads.length;
                                  i++
                                ) ...<Widget>[
                                  if (i > 0)
                                    const SizedBox(height: AppSpacing.s12),
                                  PhotoUploadStatusTile(
                                    status: state.uploads[i],
                                  ),
                                ],
                              ],
                            )
                          else if (state.remainingAfterSlots > 0)
                            IgnorePointer(
                              ignoring: state.isSubmitting,
                              child: PhotoPicker(
                                key: const Key(
                                  'complete_job_after_photo_picker',
                                ),
                                maxPhotos: state.remainingAfterSlots,
                                initialPhotos: state.selectedAfterPhotos,
                                onChanged: notifier.setSelectedAfterPhotos,
                              ),
                            ),
                          if (state.afterPhotoError != null) ...<Widget>[
                            const SizedBox(height: AppSpacing.s8),
                            Semantics(
                              liveRegion: true,
                              child: Text(
                                state.afterPhotoError!,
                                key: const Key('complete_job_photo_error'),
                                style: textTheme.bodySmall?.copyWith(
                                  color: tokens.danger,
                                ),
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                    const SizedBox(height: AppSpacing.s24),
                    PrimaryButton(
                      key: const Key('complete_job_submit_button'),
                      label: state.isSubmitting
                          ? (state.progressText ?? 'Submitting...')
                          : (state.hasFailedPhotos
                                ? 'Retry upload & mark completed'
                                : 'Mark completed'),
                      isLoading: state.isSubmitting,
                      onPressed: state.stateChangedOnServer
                          ? null
                          : () async {
                              final done = await notifier.submit();
                              if (done && context.mounted) {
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

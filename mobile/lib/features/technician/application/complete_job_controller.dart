import 'package:flutter/foundation.dart' show immutable;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/network/api_exception.dart';
import '../../../core/widgets/photo_picker.dart';
import '../../requests/application/new_request_controller.dart';
import '../../requests/application/request_detail_controller.dart';
import '../../requests/application/requester_action_errors.dart';
import '../../requests/application/requests_list_controller.dart';
import '../../requests/data/requests_repository.dart';
import '../../requests/domain/request_models.dart';
import 'technician_jobs_controller.dart';

/// Immutable state for completing an `in_progress` job (`POST requests/{id}/complete/`),
/// enforcing required `completion_notes` and at least one `after` photo.
@immutable
class CompleteJobState {
  CompleteJobState({
    required this.requestId,
    required this.uploadedAfterCount,
    this.completionNotes = '',
    List<PickedPhoto> selectedAfterPhotos = const <PickedPhoto>[],
    List<PhotoUploadStatus> uploads = const <PhotoUploadStatus>[],
    this.isSubmitting = false,
    this.progressText,
    this.completionNotesError,
    this.afterPhotoError,
    this.bannerMessage,
    this.stateChangedOnServer = false,
  }) : selectedAfterPhotos = List<PickedPhoto>.unmodifiable(
         selectedAfterPhotos,
       ),
       uploads = List<PhotoUploadStatus>.unmodifiable(uploads);

  static const int maxAfterPhotos = 5;
  static const Object _unset = Object();

  final int requestId;
  final int uploadedAfterCount;
  final String completionNotes;
  final List<PickedPhoto> selectedAfterPhotos;
  final List<PhotoUploadStatus> uploads;
  final bool isSubmitting;
  final String? progressText;
  final String? completionNotesError;
  final String? afterPhotoError;
  final String? bannerMessage;
  final bool stateChangedOnServer;

  int get remainingAfterSlots =>
      (maxAfterPhotos - uploadedAfterCount).clamp(0, maxAfterPhotos);

  bool get hasAttemptedUpload => uploads.isNotEmpty;

  bool get hasFailedPhotos =>
      uploads.any((entry) => entry.stage == PhotoUploadStage.failed);

  CompleteJobState copyWith({
    int? uploadedAfterCount,
    String? completionNotes,
    List<PickedPhoto>? selectedAfterPhotos,
    List<PhotoUploadStatus>? uploads,
    bool? isSubmitting,
    Object? progressText = _unset,
    Object? completionNotesError = _unset,
    Object? afterPhotoError = _unset,
    Object? bannerMessage = _unset,
    bool? stateChangedOnServer,
  }) {
    return CompleteJobState(
      requestId: requestId,
      uploadedAfterCount: uploadedAfterCount ?? this.uploadedAfterCount,
      completionNotes: completionNotes ?? this.completionNotes,
      selectedAfterPhotos: selectedAfterPhotos ?? this.selectedAfterPhotos,
      uploads: uploads ?? this.uploads,
      isSubmitting: isSubmitting ?? this.isSubmitting,
      progressText: identical(progressText, _unset)
          ? this.progressText
          : progressText as String?,
      completionNotesError: identical(completionNotesError, _unset)
          ? this.completionNotesError
          : completionNotesError as String?,
      afterPhotoError: identical(afterPhotoError, _unset)
          ? this.afterPhotoError
          : afterPhotoError as String?,
      bannerMessage: identical(bannerMessage, _unset)
          ? this.bannerMessage
          : bannerMessage as String?,
      stateChangedOnServer: stateChangedOnServer ?? this.stateChangedOnServer,
    );
  }
}

typedef CompleteJobArgs = ({int requestId, int existingAfterCount});

/// Riverpod family [Notifier] that uploads any newly selected `after` photos
/// first (preserving typed notes and partial-failure retry) and then posts
/// `completion_notes` to `POST /api/v1/requests/{id}/complete/`.
class CompleteJobController extends Notifier<CompleteJobState> {
  CompleteJobController(this.args);

  final CompleteJobArgs args;

  @override
  CompleteJobState build() {
    return CompleteJobState(
      requestId: args.requestId,
      uploadedAfterCount: args.existingAfterCount,
    );
  }

  void setCompletionNotes(String value) {
    if (state.isSubmitting) return;
    state = state.copyWith(
      completionNotes: value,
      completionNotesError: null,
      bannerMessage: null,
    );
  }

  void setSelectedAfterPhotos(List<PickedPhoto> photos) {
    if (state.isSubmitting || state.hasAttemptedUpload) return;
    state = state.copyWith(
      selectedAfterPhotos: photos.take(state.remainingAfterSlots).toList(),
      afterPhotoError: null,
      bannerMessage: null,
    );
  }

  /// Validates required `completion_notes` and `>= 1` `after` photo, uploads
  /// any pending `after` photos sequentially, and submits `completeWork`.
  Future<bool> submit() async {
    if (state.isSubmitting) return false;

    final trimmedNotes = state.completionNotes.trim();
    final notesError = trimmedNotes.isEmpty
        ? 'Enter completion notes describing the repair performed.'
        : null;

    final pendingUploadsExist = state.hasAttemptedUpload
        ? state.uploads.any((u) => u.stage != PhotoUploadStage.uploaded)
        : state.selectedAfterPhotos.isNotEmpty;
    final photoError = (state.uploadedAfterCount <= 0 && !pendingUploadsExist)
        ? 'Add at least one after photo before marking this job completed.'
        : null;

    if (notesError != null || photoError != null) {
      state = state.copyWith(
        completionNotesError: notesError,
        afterPhotoError: photoError,
        bannerMessage: null,
      );
      return false;
    }

    final repository = ref.read(requestsRepositoryProvider);

    // 1. Upload any newly selected or previously failed `after` photos first.
    if (pendingUploadsExist) {
      final working = state.hasAttemptedUpload
          ? <PhotoUploadStatus>[
              for (final item in state.uploads)
                if (item.stage == PhotoUploadStage.failed)
                  item.copyWith(
                    stage: PhotoUploadStage.pending,
                    clearError: true,
                  )
                else
                  item,
            ]
          : <PhotoUploadStatus>[
              for (final photo in state.selectedAfterPhotos)
                PhotoUploadStatus(
                  photo: photo,
                  stage: PhotoUploadStage.pending,
                ),
            ];

      var uploadedCount = state.uploadedAfterCount;
      var sawStateChangeError = false;

      state = state.copyWith(
        uploads: working,
        isSubmitting: true,
        progressText: 'Uploading after photo 1 of ${working.length}...',
        completionNotesError: null,
        afterPhotoError: null,
        bannerMessage: null,
      );

      for (var i = 0; i < working.length; i++) {
        if (working[i].stage == PhotoUploadStage.uploaded) {
          continue;
        }
        working[i] = working[i].copyWith(
          stage: PhotoUploadStage.uploading,
          clearError: true,
        );
        state = state.copyWith(
          isSubmitting: true,
          uploads: List<PhotoUploadStatus>.unmodifiable(working),
          progressText:
              'Uploading after photo ${i + 1} of ${working.length}...',
        );

        try {
          await repository.uploadAttachment(
            requestId: args.requestId,
            photo: working[i].photo,
            kind: AttachmentKind.after,
          );
          uploadedCount += 1;
          working[i] = working[i].copyWith(
            stage: PhotoUploadStage.uploaded,
            clearError: true,
          );
        } on Object catch (error) {
          if (shouldRefreshAfterActionError(error)) {
            sawStateChangeError = true;
          }
          working[i] = working[i].copyWith(
            stage: PhotoUploadStage.failed,
            errorMessage: mapRequesterActionError(error),
          );
        }
      }

      final hasFailedUploads = working.any(
        (item) => item.stage == PhotoUploadStage.failed,
      );

      state = state.copyWith(
        uploadedAfterCount: uploadedCount,
        uploads: List<PhotoUploadStatus>.unmodifiable(working),
        stateChangedOnServer: sawStateChangeError,
      );

      if (hasFailedUploads) {
        if (uploadedCount > args.existingAfterCount || sawStateChangeError) {
          await _refreshUpstream();
        }
        state = state.copyWith(
          isSubmitting: false,
          progressText: null,
          bannerMessage: sawStateChangeError
              ? 'This job status changed on the server.'
              : 'One or more after photos failed to upload. Retry below to finish completing the job.',
        );
        return false;
      }
    }

    // 2. Submit `POST /api/v1/requests/{id}/complete/`.
    state = state.copyWith(
      isSubmitting: true,
      progressText: 'Completing job...',
      completionNotesError: null,
      afterPhotoError: null,
      bannerMessage: null,
    );

    try {
      final updatedDetail = await repository.completeWork(
        id: args.requestId,
        completionNotes: trimmedNotes,
      );
      final detailProvider = requestDetailControllerProvider(args.requestId);
      if (ref.read(detailProvider.exists)) {
        ref.read(detailProvider.notifier).applyUpdatedDetail(updatedDetail);
      } else {
        ref.invalidate(requestsListControllerProvider);
        ref.invalidate(technicianJobsControllerProvider);
      }
      state = state.copyWith(isSubmitting: false, progressText: null);
      return true;
    } on Object catch (error) {
      String? fieldError;
      if (error is ApiException && error.code == 'validation_error') {
        fieldError = firstFieldValidationError(
          error.details,
          'completion_notes',
        );
      }
      final stale = shouldRefreshAfterActionError(error);
      if (stale) {
        await _refreshUpstream();
      }
      state = state.copyWith(
        isSubmitting: false,
        progressText: null,
        completionNotesError: fieldError,
        bannerMessage: fieldError != null
            ? (error is ApiException && error.message.trim().isNotEmpty
                  ? error.message.trim()
                  : null)
            : mapRequesterActionError(error),
        stateChangedOnServer: stale,
      );
      return false;
    }
  }

  Future<void> _refreshUpstream() async {
    ref.invalidate(requestsListControllerProvider);
    ref.invalidate(technicianJobsControllerProvider);
    final detailProvider = requestDetailControllerProvider(args.requestId);
    if (ref.read(detailProvider.exists)) {
      await ref.read(detailProvider.notifier).refresh();
    } else {
      ref.invalidate(detailProvider);
    }
  }
}

final completeJobControllerProvider = NotifierProvider.autoDispose
    .family<CompleteJobController, CompleteJobState, CompleteJobArgs>(
      CompleteJobController.new,
    );

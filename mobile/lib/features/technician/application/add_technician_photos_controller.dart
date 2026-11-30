import 'package:flutter/foundation.dart' show immutable;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/widgets/photo_picker.dart';
import '../../requests/application/new_request_controller.dart';
import '../../requests/application/request_detail_controller.dart';
import '../../requests/application/requester_action_errors.dart';
import '../../requests/application/requests_list_controller.dart';
import '../../requests/data/requests_repository.dart';
import '../../requests/domain/request_models.dart';
import 'technician_jobs_controller.dart';

/// Immutable state for uploading `before` or `after` photos onto an assigned
/// `in_progress` job (`POST /api/v1/requests/{id}/attachments/`).
@immutable
class AddTechnicianPhotosState {
  AddTechnicianPhotosState({
    required this.requestId,
    required this.selectedKind,
    required this.existingBeforeCount,
    required this.existingAfterCount,
    List<PickedPhoto> selectedPhotos = const <PickedPhoto>[],
    List<PhotoUploadStatus> uploads = const <PhotoUploadStatus>[],
    this.isUploading = false,
    this.progressText,
    this.bannerMessage,
    this.stateChangedOnServer = false,
  }) : selectedPhotos = List<PickedPhoto>.unmodifiable(selectedPhotos),
       uploads = List<PhotoUploadStatus>.unmodifiable(uploads);

  static const int maxPerKind = 5;
  static const Object _unset = Object();

  final int requestId;
  final String selectedKind;
  final int existingBeforeCount;
  final int existingAfterCount;
  final List<PickedPhoto> selectedPhotos;
  final List<PhotoUploadStatus> uploads;
  final bool isUploading;
  final String? progressText;
  final String? bannerMessage;
  final bool stateChangedOnServer;

  int get remainingBefore =>
      (maxPerKind - existingBeforeCount).clamp(0, maxPerKind);

  int get remainingAfter =>
      (maxPerKind - existingAfterCount).clamp(0, maxPerKind);

  int get maxSelectable =>
      selectedKind == AttachmentKind.after ? remainingAfter : remainingBefore;

  String get kindLabel =>
      selectedKind == AttachmentKind.after ? 'After' : 'Before';

  bool get hasAttemptedUpload => uploads.isNotEmpty;

  bool get hasFailedPhotos =>
      uploads.any((entry) => entry.stage == PhotoUploadStage.failed);

  int get failedPhotoCount =>
      uploads.where((entry) => entry.stage == PhotoUploadStage.failed).length;

  AddTechnicianPhotosState copyWith({
    String? selectedKind,
    int? existingBeforeCount,
    int? existingAfterCount,
    List<PickedPhoto>? selectedPhotos,
    List<PhotoUploadStatus>? uploads,
    bool? isUploading,
    Object? progressText = _unset,
    Object? bannerMessage = _unset,
    bool? stateChangedOnServer,
  }) {
    return AddTechnicianPhotosState(
      requestId: requestId,
      selectedKind: selectedKind ?? this.selectedKind,
      existingBeforeCount: existingBeforeCount ?? this.existingBeforeCount,
      existingAfterCount: existingAfterCount ?? this.existingAfterCount,
      selectedPhotos: selectedPhotos ?? this.selectedPhotos,
      uploads: uploads ?? this.uploads,
      isUploading: isUploading ?? this.isUploading,
      progressText: identical(progressText, _unset)
          ? this.progressText
          : progressText as String?,
      bannerMessage: identical(bannerMessage, _unset)
          ? this.bannerMessage
          : bannerMessage as String?,
      stateChangedOnServer: stateChangedOnServer ?? this.stateChangedOnServer,
    );
  }
}

typedef TechnicianPhotosArgs = ({
  int requestId,
  int existingBeforeCount,
  int existingAfterCount,
  String initialKind,
});

/// Riverpod family [Notifier] uploading `before` or `after` photos sequentially
/// with partial-failure tracking and retry.
class AddTechnicianPhotosController extends Notifier<AddTechnicianPhotosState> {
  AddTechnicianPhotosController(this.args);

  final TechnicianPhotosArgs args;

  @override
  AddTechnicianPhotosState build() {
    final initial = args.initialKind == AttachmentKind.after
        ? AttachmentKind.after
        : AttachmentKind.before;
    return AddTechnicianPhotosState(
      requestId: args.requestId,
      selectedKind: initial,
      existingBeforeCount: args.existingBeforeCount,
      existingAfterCount: args.existingAfterCount,
    );
  }

  void selectKind(String kind) {
    if (state.isUploading || state.hasAttemptedUpload) {
      return;
    }
    final normalized = kind == AttachmentKind.after
        ? AttachmentKind.after
        : AttachmentKind.before;
    if (normalized == state.selectedKind) {
      return;
    }
    final newMax = normalized == AttachmentKind.after
        ? state.remainingAfter
        : state.remainingBefore;
    state = state.copyWith(
      selectedKind: normalized,
      selectedPhotos: state.selectedPhotos.take(newMax).toList(),
      bannerMessage: null,
    );
  }

  void setSelectedPhotos(List<PickedPhoto> photos) {
    if (state.isUploading || state.hasAttemptedUpload) {
      return;
    }
    state = state.copyWith(
      selectedPhotos: photos.take(state.maxSelectable).toList(),
      bannerMessage: null,
    );
  }

  Future<bool> uploadSelected() async {
    if (state.isUploading) return false;
    if (state.hasAttemptedUpload) {
      return retryFailedPhotos();
    }
    if (state.selectedPhotos.isEmpty) {
      state = state.copyWith(
        bannerMessage: 'Select at least one photo to upload.',
      );
      return false;
    }

    final initialUploads = <PhotoUploadStatus>[
      for (final photo in state.selectedPhotos)
        PhotoUploadStatus(photo: photo, stage: PhotoUploadStage.pending),
    ];

    state = state.copyWith(
      uploads: initialUploads,
      isUploading: true,
      progressText: 'Uploading photo 1 of ${initialUploads.length}...',
      bannerMessage: null,
    );

    return _runPendingUploads();
  }

  Future<bool> retryFailedPhotos() async {
    if (state.isUploading || !state.hasFailedPhotos) {
      return !state.hasFailedPhotos;
    }

    final resetFailed = <PhotoUploadStatus>[
      for (final item in state.uploads)
        if (item.stage == PhotoUploadStage.failed)
          item.copyWith(stage: PhotoUploadStage.pending, clearError: true)
        else
          item,
    ];

    state = state.copyWith(
      uploads: resetFailed,
      isUploading: true,
      progressText: 'Retrying failed photos...',
      bannerMessage: null,
    );

    return _runPendingUploads();
  }

  Future<bool> _runPendingUploads() async {
    final repository = ref.read(requestsRepositoryProvider);
    final working = List<PhotoUploadStatus>.of(state.uploads);
    final total = working.length;
    final kind = state.selectedKind;
    var uploadedDelta = 0;
    var sawStateChangeError = false;

    for (var i = 0; i < total; i++) {
      if (working[i].stage == PhotoUploadStage.uploaded) {
        continue;
      }

      working[i] = working[i].copyWith(
        stage: PhotoUploadStage.uploading,
        clearError: true,
      );
      state = state.copyWith(
        isUploading: true,
        uploads: List<PhotoUploadStatus>.unmodifiable(working),
        progressText: 'Uploading photo ${i + 1} of $total...',
      );

      try {
        await repository.uploadAttachment(
          requestId: args.requestId,
          photo: working[i].photo,
          kind: kind,
        );
        uploadedDelta += 1;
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

    if (uploadedDelta > 0 || sawStateChangeError) {
      ref.invalidate(requestsListControllerProvider);
      ref.invalidate(technicianJobsControllerProvider);
      final detailProvider = requestDetailControllerProvider(args.requestId);
      if (ref.read(detailProvider.exists)) {
        await ref.read(detailProvider.notifier).refresh();
      } else {
        ref.invalidate(detailProvider);
      }
    }

    final hasFailures = working.any(
      (item) => item.stage == PhotoUploadStage.failed,
    );

    state = state.copyWith(
      isUploading: false,
      progressText: null,
      existingBeforeCount: kind == AttachmentKind.before
          ? state.existingBeforeCount + uploadedDelta
          : state.existingBeforeCount,
      existingAfterCount: kind == AttachmentKind.after
          ? state.existingAfterCount + uploadedDelta
          : state.existingAfterCount,
      uploads: List<PhotoUploadStatus>.unmodifiable(working),
      stateChangedOnServer: sawStateChangeError,
    );

    return !hasFailures;
  }
}

final addTechnicianPhotosControllerProvider = NotifierProvider.autoDispose
    .family<
      AddTechnicianPhotosController,
      AddTechnicianPhotosState,
      TechnicianPhotosArgs
    >(AddTechnicianPhotosController.new);

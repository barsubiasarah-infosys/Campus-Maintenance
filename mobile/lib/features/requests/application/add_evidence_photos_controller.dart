import 'package:flutter/foundation.dart' show immutable;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/widgets/photo_picker.dart';
import '../data/requests_repository.dart';
import '../domain/request_models.dart';
import 'new_request_controller.dart';
import 'request_detail_controller.dart';
import 'requester_action_errors.dart';
import 'requests_list_controller.dart';

/// Immutable state for uploading additional `evidence` photos onto an
/// existing `submitted` service request.
@immutable
class AddEvidencePhotosState {
  AddEvidencePhotosState({
    required this.requestId,
    required this.maxSelectable,
    List<PickedPhoto> selectedPhotos = const <PickedPhoto>[],
    List<PhotoUploadStatus> uploads = const <PhotoUploadStatus>[],
    this.isUploading = false,
    this.progressText,
    this.bannerMessage,
    this.stateChangedOnServer = false,
  }) : selectedPhotos = List<PickedPhoto>.unmodifiable(selectedPhotos),
       uploads = List<PhotoUploadStatus>.unmodifiable(uploads);

  static const Object _unset = Object();

  final int requestId;
  final int maxSelectable;
  final List<PickedPhoto> selectedPhotos;
  final List<PhotoUploadStatus> uploads;
  final bool isUploading;
  final String? progressText;
  final String? bannerMessage;
  final bool stateChangedOnServer;

  bool get hasAttemptedUpload => uploads.isNotEmpty;

  bool get hasFailedPhotos =>
      uploads.any((entry) => entry.stage == PhotoUploadStage.failed);

  int get failedPhotoCount =>
      uploads.where((entry) => entry.stage == PhotoUploadStage.failed).length;

  AddEvidencePhotosState copyWith({
    List<PickedPhoto>? selectedPhotos,
    List<PhotoUploadStatus>? uploads,
    bool? isUploading,
    Object? progressText = _unset,
    Object? bannerMessage = _unset,
    bool? stateChangedOnServer,
  }) {
    return AddEvidencePhotosState(
      requestId: requestId,
      maxSelectable: maxSelectable,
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

typedef AddPhotosArgs = ({int requestId, int existingEvidenceCount});

/// Riverpod family [Notifier] uploading `evidence` photos one by one with
/// M7-equivalent partial-failure tracking and retry.
class AddEvidencePhotosController extends Notifier<AddEvidencePhotosState> {
  AddEvidencePhotosController(this.args);

  static const int maxEvidencePerRequest = 5;

  final AddPhotosArgs args;

  @override
  AddEvidencePhotosState build() {
    final remaining = (maxEvidencePerRequest - args.existingEvidenceCount)
        .clamp(0, maxEvidencePerRequest);
    return AddEvidencePhotosState(
      requestId: args.requestId,
      maxSelectable: remaining,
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

  /// Uploads all selected photos sequentially, refreshing the request detail
  /// afterward and keeping failed items ready for [retryFailedPhotos].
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

  /// Retries uploading only photos whose previous upload failed.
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
    var anyUploaded = false;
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
          kind: AttachmentKind.evidence,
        );
        anyUploaded = true;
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

    if (anyUploaded || sawStateChangeError) {
      ref.invalidate(requestsListControllerProvider);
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
      uploads: List<PhotoUploadStatus>.unmodifiable(working),
      stateChangedOnServer: sawStateChangeError,
    );

    return !hasFailures;
  }
}

final addEvidencePhotosControllerProvider = NotifierProvider.autoDispose
    .family<AddEvidencePhotosController, AddEvidencePhotosState, AddPhotosArgs>(
      AddEvidencePhotosController.new,
    );

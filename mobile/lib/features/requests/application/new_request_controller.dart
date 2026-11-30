import 'dart:async';

import 'package:flutter/foundation.dart' show immutable;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/network/api_exception.dart';
import '../../../core/widgets/error_state.dart';
import '../../../core/widgets/photo_picker.dart';
import '../../auth/application/session_controller.dart';
import '../../auth/application/session_state.dart';
import '../data/lookups_repository.dart';
import '../data/requests_repository.dart';
import '../domain/request_models.dart';
import 'requests_list_controller.dart';

enum PhotoUploadStage { pending, uploading, uploaded, failed }

/// Per-photo upload status tracked after the parent service request is created.
@immutable
class PhotoUploadStatus {
  const PhotoUploadStatus({
    required this.photo,
    required this.stage,
    this.errorMessage,
  });

  final PickedPhoto photo;
  final PhotoUploadStage stage;
  final String? errorMessage;

  PhotoUploadStatus copyWith({
    PhotoUploadStage? stage,
    String? errorMessage,
    bool clearError = false,
  }) {
    return PhotoUploadStatus(
      photo: photo,
      stage: stage ?? this.stage,
      errorMessage: clearError ? null : (errorMessage ?? this.errorMessage),
    );
  }
}

/// Outcome returned from [NewRequestController.submit] and
/// [NewRequestController.retryFailedPhotos].
@immutable
class NewRequestSubmitOutcome {
  const NewRequestSubmitOutcome({
    required this.createdRequestId,
    required this.hasFailedPhotos,
  });

  final int? createdRequestId;
  final bool hasFailedPhotos;

  bool get isCompleteSuccess => createdRequestId != null && !hasFailedPhotos;
}

/// Immutable state for the New Request form and sequential attachment upload.
@immutable
class NewRequestFormState {
  NewRequestFormState({
    required List<Category> categories,
    required List<Building> buildings,
    List<Room> rooms = const <Room>[],
    this.selectedCategoryId,
    this.selectedBuildingId,
    this.selectedRoomId,
    this.selectedPriority = RequestPriorityOption.medium,
    List<PickedPhoto> photos = const <PickedPhoto>[],
    this.isLoadingRooms = false,
    this.roomsErrorMessage,
    this.isSubmitting = false,
    this.submitProgressText,
    this.categoryError,
    this.buildingError,
    this.roomError,
    this.priorityError,
    this.titleError,
    this.descriptionError,
    this.bannerErrorMessage,
    this.isNetworkFailure = false,
    this.createdRequest,
    List<PhotoUploadStatus> photoUploads = const <PhotoUploadStatus>[],
  }) : categories = List<Category>.unmodifiable(categories),
       buildings = List<Building>.unmodifiable(buildings),
       rooms = List<Room>.unmodifiable(rooms),
       photos = List<PickedPhoto>.unmodifiable(photos),
       photoUploads = List<PhotoUploadStatus>.unmodifiable(photoUploads);

  static const Object _unset = Object();

  final List<Category> categories;
  final List<Building> buildings;
  final List<Room> rooms;
  final int? selectedCategoryId;
  final int? selectedBuildingId;
  final int? selectedRoomId;
  final RequestPriorityOption selectedPriority;
  final List<PickedPhoto> photos;

  final bool isLoadingRooms;
  final String? roomsErrorMessage;

  final bool isSubmitting;
  final String? submitProgressText;

  final String? categoryError;
  final String? buildingError;
  final String? roomError;
  final String? priorityError;
  final String? titleError;
  final String? descriptionError;
  final String? bannerErrorMessage;
  final bool isNetworkFailure;

  final RequestDetail? createdRequest;
  final List<PhotoUploadStatus> photoUploads;

  bool get hasFailedPhotos =>
      photoUploads.any((entry) => entry.stage == PhotoUploadStage.failed);

  int get failedPhotoCount => photoUploads
      .where((entry) => entry.stage == PhotoUploadStage.failed)
      .length;

  NewRequestFormState copyWith({
    List<Category>? categories,
    List<Building>? buildings,
    List<Room>? rooms,
    Object? selectedCategoryId = _unset,
    Object? selectedBuildingId = _unset,
    Object? selectedRoomId = _unset,
    RequestPriorityOption? selectedPriority,
    List<PickedPhoto>? photos,
    bool? isLoadingRooms,
    Object? roomsErrorMessage = _unset,
    bool? isSubmitting,
    Object? submitProgressText = _unset,
    Object? categoryError = _unset,
    Object? buildingError = _unset,
    Object? roomError = _unset,
    Object? priorityError = _unset,
    Object? titleError = _unset,
    Object? descriptionError = _unset,
    Object? bannerErrorMessage = _unset,
    bool? isNetworkFailure,
    Object? createdRequest = _unset,
    List<PhotoUploadStatus>? photoUploads,
  }) {
    return NewRequestFormState(
      categories: categories ?? this.categories,
      buildings: buildings ?? this.buildings,
      rooms: rooms ?? this.rooms,
      selectedCategoryId: identical(selectedCategoryId, _unset)
          ? this.selectedCategoryId
          : selectedCategoryId as int?,
      selectedBuildingId: identical(selectedBuildingId, _unset)
          ? this.selectedBuildingId
          : selectedBuildingId as int?,
      selectedRoomId: identical(selectedRoomId, _unset)
          ? this.selectedRoomId
          : selectedRoomId as int?,
      selectedPriority: selectedPriority ?? this.selectedPriority,
      photos: photos ?? this.photos,
      isLoadingRooms: isLoadingRooms ?? this.isLoadingRooms,
      roomsErrorMessage: identical(roomsErrorMessage, _unset)
          ? this.roomsErrorMessage
          : roomsErrorMessage as String?,
      isSubmitting: isSubmitting ?? this.isSubmitting,
      submitProgressText: identical(submitProgressText, _unset)
          ? this.submitProgressText
          : submitProgressText as String?,
      categoryError: identical(categoryError, _unset)
          ? this.categoryError
          : categoryError as String?,
      buildingError: identical(buildingError, _unset)
          ? this.buildingError
          : buildingError as String?,
      roomError: identical(roomError, _unset)
          ? this.roomError
          : roomError as String?,
      priorityError: identical(priorityError, _unset)
          ? this.priorityError
          : priorityError as String?,
      titleError: identical(titleError, _unset)
          ? this.titleError
          : titleError as String?,
      descriptionError: identical(descriptionError, _unset)
          ? this.descriptionError
          : descriptionError as String?,
      bannerErrorMessage: identical(bannerErrorMessage, _unset)
          ? this.bannerErrorMessage
          : bannerErrorMessage as String?,
      isNetworkFailure: isNetworkFailure ?? this.isNetworkFailure,
      createdRequest: identical(createdRequest, _unset)
          ? this.createdRequest
          : createdRequest as RequestDetail?,
      photoUploads: photoUploads ?? this.photoUploads,
    );
  }
}

/// Riverpod [AsyncNotifier] driving lookup loading, dependent room filtering,
/// JSON request creation, and sequential evidence photo uploads with retry.
class NewRequestController extends AsyncNotifier<NewRequestFormState> {
  static const int maxTitleLength = 120;
  static const int maxPhotos = 5;

  int _buildGeneration = 0;
  int _roomsGeneration = 0;

  @override
  Future<NewRequestFormState> build() async {
    final generation = ++_buildGeneration;
    ref.onDispose(() {
      _buildGeneration++;
      _roomsGeneration++;
    });

    ref.watch(
      sessionControllerProvider.select(
        (s) => s is SessionAuthenticated ? s.user.id : null,
      ),
    );

    final lookups = ref.watch(lookupsRepositoryProvider);
    final results = await Future.wait<Object>(<Future<Object>>[
      lookups.listCategories(),
      lookups.listBuildings(),
    ]);

    final categories = results[0] as List<Category>;
    final buildings = results[1] as List<Building>;

    if (generation != _buildGeneration) {
      return NewRequestFormState(categories: categories, buildings: buildings);
    }
    return NewRequestFormState(categories: categories, buildings: buildings);
  }

  /// Retries loading initial categories and buildings from an [ErrorState].
  Future<void> retryInitialLoad() async {
    final generation = ++_buildGeneration;
    _roomsGeneration++;
    state = const AsyncLoading<NewRequestFormState>();

    try {
      final lookups = ref.read(lookupsRepositoryProvider);
      final results = await Future.wait<Object>(<Future<Object>>[
        lookups.listCategories(),
        lookups.listBuildings(),
      ]);
      if (generation != _buildGeneration) return;
      state = AsyncData<NewRequestFormState>(
        NewRequestFormState(
          categories: results[0] as List<Category>,
          buildings: results[1] as List<Building>,
        ),
      );
    } on Object catch (error, stackTrace) {
      if (generation != _buildGeneration) return;
      state = AsyncError<NewRequestFormState>(error, stackTrace);
    }
  }

  void selectCategory(int? categoryId) {
    final current = state.asData?.value;
    if (current == null || current.isSubmitting) return;
    state = AsyncData<NewRequestFormState>(
      current.copyWith(selectedCategoryId: categoryId, categoryError: null),
    );
  }

  /// Selects a building, resets any previously selected room, and loads
  /// active rooms belonging to [buildingId].
  Future<void> selectBuilding(int? buildingId) async {
    final current = state.asData?.value;
    if (current == null || current.isSubmitting) return;

    if (current.selectedBuildingId == buildingId &&
        current.roomsErrorMessage == null) {
      return;
    }

    final roomsGeneration = ++_roomsGeneration;
    if (buildingId == null) {
      state = AsyncData<NewRequestFormState>(
        current.copyWith(
          selectedBuildingId: null,
          selectedRoomId: null,
          rooms: const <Room>[],
          isLoadingRooms: false,
          roomsErrorMessage: null,
          buildingError: null,
          roomError: null,
        ),
      );
      return;
    }

    state = AsyncData<NewRequestFormState>(
      current.copyWith(
        selectedBuildingId: buildingId,
        selectedRoomId: null,
        rooms: const <Room>[],
        isLoadingRooms: true,
        roomsErrorMessage: null,
        buildingError: null,
        roomError: null,
      ),
    );

    await _fetchRoomsForBuilding(
      buildingId: buildingId,
      roomsGeneration: roomsGeneration,
    );
  }

  /// Retries loading rooms for the currently selected building.
  Future<void> retryLoadRooms() async {
    final current = state.asData?.value;
    final buildingId = current?.selectedBuildingId;
    if (current == null || buildingId == null || current.isSubmitting) return;

    final roomsGeneration = ++_roomsGeneration;
    state = AsyncData<NewRequestFormState>(
      current.copyWith(isLoadingRooms: true, roomsErrorMessage: null),
    );
    await _fetchRoomsForBuilding(
      buildingId: buildingId,
      roomsGeneration: roomsGeneration,
    );
  }

  Future<void> _fetchRoomsForBuilding({
    required int buildingId,
    required int roomsGeneration,
  }) async {
    try {
      final rooms = await ref
          .read(lookupsRepositoryProvider)
          .listRooms(buildingId: buildingId);
      if (roomsGeneration != _roomsGeneration) return;
      final latest = state.asData?.value;
      if (latest == null || latest.selectedBuildingId != buildingId) return;

      state = AsyncData<NewRequestFormState>(
        latest.copyWith(
          rooms: rooms,
          isLoadingRooms: false,
          roomsErrorMessage: null,
        ),
      );
    } on Object catch (error) {
      if (roomsGeneration != _roomsGeneration) return;
      final latest = state.asData?.value;
      if (latest == null || latest.selectedBuildingId != buildingId) return;

      state = AsyncData<NewRequestFormState>(
        latest.copyWith(
          rooms: const <Room>[],
          isLoadingRooms: false,
          roomsErrorMessage: _messageFromError(error),
        ),
      );
    }
  }

  void selectRoom(int? roomId) {
    final current = state.asData?.value;
    if (current == null || current.isSubmitting) return;
    state = AsyncData<NewRequestFormState>(
      current.copyWith(selectedRoomId: roomId, roomError: null),
    );
  }

  void selectPriority(RequestPriorityOption priority) {
    final current = state.asData?.value;
    if (current == null || current.isSubmitting) return;
    state = AsyncData<NewRequestFormState>(
      current.copyWith(selectedPriority: priority, priorityError: null),
    );
  }

  void setPhotos(List<PickedPhoto> nextPhotos) {
    final current = state.asData?.value;
    if (current == null ||
        current.isSubmitting ||
        current.createdRequest != null) {
      return;
    }
    state = AsyncData<NewRequestFormState>(
      current.copyWith(photos: nextPhotos.take(maxPhotos).toList()),
    );
  }

  void clearTitleError() {
    final current = state.asData?.value;
    if (current == null || current.titleError == null) return;
    state = AsyncData<NewRequestFormState>(current.copyWith(titleError: null));
  }

  void clearDescriptionError() {
    final current = state.asData?.value;
    if (current == null || current.descriptionError == null) return;
    state = AsyncData<NewRequestFormState>(
      current.copyWith(descriptionError: null),
    );
  }

  /// Creates the service request via JSON `POST /api/v1/requests/`, then
  /// uploads any selected evidence photos one by one.
  ///
  /// If the request already succeeded in an earlier attempt, skips re-creating
  /// it and retries only the failed photos.
  Future<NewRequestSubmitOutcome> submit({
    required String title,
    required String description,
  }) async {
    final current = state.asData?.value;
    if (current == null || current.isSubmitting) {
      return const NewRequestSubmitOutcome(
        createdRequestId: null,
        hasFailedPhotos: false,
      );
    }

    if (current.createdRequest != null) {
      return retryFailedPhotos();
    }

    final trimmedTitle = title.trim();
    final trimmedDescription = description.trim();

    final categoryError = current.selectedCategoryId == null
        ? 'Please select a category.'
        : null;
    final buildingError = current.selectedBuildingId == null
        ? 'Please select a building.'
        : null;
    final String? titleError;
    if (trimmedTitle.isEmpty) {
      titleError = 'Title is required.';
    } else if (trimmedTitle.length > maxTitleLength) {
      titleError = 'Title must be $maxTitleLength characters or fewer.';
    } else {
      titleError = null;
    }
    final descriptionError = trimmedDescription.isEmpty
        ? 'Description is required.'
        : null;

    if (categoryError != null ||
        buildingError != null ||
        titleError != null ||
        descriptionError != null) {
      state = AsyncData<NewRequestFormState>(
        current.copyWith(
          categoryError: categoryError,
          buildingError: buildingError,
          titleError: titleError,
          descriptionError: descriptionError,
          bannerErrorMessage: null,
          isNetworkFailure: false,
        ),
      );
      return const NewRequestSubmitOutcome(
        createdRequestId: null,
        hasFailedPhotos: false,
      );
    }

    final generation = _buildGeneration;
    state = AsyncData<NewRequestFormState>(
      current.copyWith(
        isSubmitting: true,
        submitProgressText: 'Submitting request...',
        categoryError: null,
        buildingError: null,
        roomError: null,
        priorityError: null,
        titleError: null,
        descriptionError: null,
        bannerErrorMessage: null,
        isNetworkFailure: false,
      ),
    );

    final RequestDetail created;
    try {
      created = await ref
          .read(requestsRepositoryProvider)
          .create(
            CreateRequestInput(
              categoryId: current.selectedCategoryId!,
              buildingId: current.selectedBuildingId!,
              roomId: current.selectedRoomId,
              title: trimmedTitle,
              description: trimmedDescription,
              priority: current.selectedPriority.wireValue,
            ),
          );
    } on ApiException catch (error) {
      if (generation != _buildGeneration) {
        return const NewRequestSubmitOutcome(
          createdRequestId: null,
          hasFailedPhotos: false,
        );
      }
      final latest = state.asData?.value ?? current;
      final serverCategory = _firstFieldError(error.details, 'category');
      final serverBuilding = _firstFieldError(error.details, 'building');
      final serverRoom = _firstFieldError(error.details, 'room');
      final serverPriority = _firstFieldError(error.details, 'priority');
      final serverTitle = _firstFieldError(error.details, 'title');
      final serverDescription = _firstFieldError(error.details, 'description');
      final nonField = _firstFieldError(error.details, 'non_field_errors');

      state = AsyncData<NewRequestFormState>(
        latest.copyWith(
          isSubmitting: false,
          submitProgressText: null,
          categoryError: serverCategory,
          buildingError: serverBuilding,
          roomError: serverRoom,
          priorityError: serverPriority,
          titleError: serverTitle,
          descriptionError: serverDescription,
          isNetworkFailure: error.isNetworkError,
          bannerErrorMessage: nonField ?? error.message,
        ),
      );
      return const NewRequestSubmitOutcome(
        createdRequestId: null,
        hasFailedPhotos: false,
      );
    } on Object {
      if (generation != _buildGeneration) {
        return const NewRequestSubmitOutcome(
          createdRequestId: null,
          hasFailedPhotos: false,
        );
      }
      final latest = state.asData?.value ?? current;
      state = AsyncData<NewRequestFormState>(
        latest.copyWith(
          isSubmitting: false,
          submitProgressText: null,
          isNetworkFailure: false,
          bannerErrorMessage: ErrorState.genericMessage,
        ),
      );
      return const NewRequestSubmitOutcome(
        createdRequestId: null,
        hasFailedPhotos: false,
      );
    }

    if (generation != _buildGeneration) {
      return NewRequestSubmitOutcome(
        createdRequestId: created.id,
        hasFailedPhotos: false,
      );
    }

    // Invalidate the requester list so returning to Home shows the new request.
    ref.invalidate(requestsListControllerProvider);

    final initialUploads = <PhotoUploadStatus>[
      for (final photo in current.photos)
        PhotoUploadStatus(photo: photo, stage: PhotoUploadStage.pending),
    ];

    final latest = state.asData?.value ?? current;
    state = AsyncData<NewRequestFormState>(
      latest.copyWith(
        createdRequest: created,
        photoUploads: initialUploads,
        isSubmitting: initialUploads.isNotEmpty,
        submitProgressText: initialUploads.isEmpty
            ? null
            : 'Uploading photo 1 of ${initialUploads.length}...',
      ),
    );

    if (initialUploads.isEmpty) {
      return NewRequestSubmitOutcome(
        createdRequestId: created.id,
        hasFailedPhotos: false,
      );
    }

    return _uploadRemainingPhotos(
      requestId: created.id,
      generation: generation,
    );
  }

  /// Retries uploading only photos that failed after the request was created.
  Future<NewRequestSubmitOutcome> retryFailedPhotos() async {
    final current = state.asData?.value;
    final created = current?.createdRequest;
    if (current == null || created == null || current.isSubmitting) {
      return NewRequestSubmitOutcome(
        createdRequestId: created?.id,
        hasFailedPhotos: current?.hasFailedPhotos ?? false,
      );
    }

    if (!current.hasFailedPhotos) {
      return NewRequestSubmitOutcome(
        createdRequestId: created.id,
        hasFailedPhotos: false,
      );
    }

    final generation = _buildGeneration;
    final resetFailed = <PhotoUploadStatus>[
      for (final entry in current.photoUploads)
        if (entry.stage == PhotoUploadStage.failed)
          entry.copyWith(stage: PhotoUploadStage.pending, clearError: true)
        else
          entry,
    ];

    state = AsyncData<NewRequestFormState>(
      current.copyWith(
        isSubmitting: true,
        photoUploads: resetFailed,
        submitProgressText: 'Retrying failed photos...',
        bannerErrorMessage: null,
      ),
    );

    return _uploadRemainingPhotos(
      requestId: created.id,
      generation: generation,
    );
  }

  Future<NewRequestSubmitOutcome> _uploadRemainingPhotos({
    required int requestId,
    required int generation,
  }) async {
    final repository = ref.read(requestsRepositoryProvider);
    final starting = state.asData?.value;
    if (starting == null) {
      return NewRequestSubmitOutcome(
        createdRequestId: requestId,
        hasFailedPhotos: false,
      );
    }

    final working = List<PhotoUploadStatus>.of(starting.photoUploads);
    final total = working.length;

    for (var index = 0; index < total; index++) {
      if (working[index].stage == PhotoUploadStage.uploaded) {
        continue;
      }

      working[index] = working[index].copyWith(
        stage: PhotoUploadStage.uploading,
        clearError: true,
      );
      if (generation == _buildGeneration && state.hasValue) {
        state = AsyncData<NewRequestFormState>(
          state.requireValue.copyWith(
            isSubmitting: true,
            photoUploads: List<PhotoUploadStatus>.unmodifiable(working),
            submitProgressText: 'Uploading photo ${index + 1} of $total...',
          ),
        );
      }

      try {
        await repository.uploadAttachment(
          requestId: requestId,
          photo: working[index].photo,
          kind: AttachmentKind.evidence,
        );
        working[index] = working[index].copyWith(
          stage: PhotoUploadStage.uploaded,
          clearError: true,
        );
      } on Object catch (error) {
        working[index] = working[index].copyWith(
          stage: PhotoUploadStage.failed,
          errorMessage: _messageFromError(error),
        );
      }
    }

    final anyFailed = working.any(
      (entry) => entry.stage == PhotoUploadStage.failed,
    );

    if (generation == _buildGeneration && state.hasValue) {
      state = AsyncData<NewRequestFormState>(
        state.requireValue.copyWith(
          isSubmitting: false,
          submitProgressText: null,
          photoUploads: List<PhotoUploadStatus>.unmodifiable(working),
        ),
      );
    }

    return NewRequestSubmitOutcome(
      createdRequestId: requestId,
      hasFailedPhotos: anyFailed,
    );
  }

  static String? _firstFieldError(Map<String, dynamic> details, String field) {
    final value = details[field];
    if (value is String && value.trim().isNotEmpty) {
      return value.trim();
    }
    if (value is List) {
      for (final item in value) {
        if (item is String && item.trim().isNotEmpty) {
          return item.trim();
        }
      }
    }
    return null;
  }

  static String _messageFromError(Object error) {
    if (error is ApiException && error.message.trim().isNotEmpty) {
      return error.message.trim();
    }
    return ErrorState.genericMessage;
  }
}

final newRequestControllerProvider =
    AsyncNotifierProvider.autoDispose<
      NewRequestController,
      NewRequestFormState
    >(NewRequestController.new, retry: (_, _) => null);

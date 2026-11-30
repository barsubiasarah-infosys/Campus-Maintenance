import 'package:flutter/foundation.dart' show immutable;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/network/api_exception.dart';
import '../../auth/application/session_controller.dart';
import '../../auth/application/session_state.dart';
import '../data/lookups_repository.dart';
import '../data/requests_repository.dart';
import '../domain/request_models.dart';
import 'new_request_controller.dart';
import 'request_detail_controller.dart';
import 'requester_action_errors.dart';
import 'requests_list_controller.dart';

/// Computes the minimal `PATCH` payload containing **only** fields that differ
/// from [original].
///
/// When `room` was cleared (`original.room != null && roomId == null`),
/// `'room': null` is explicitly included so the backend clears the FK.
Map<String, Object?> buildChangedRequestFieldsPatch({
  required RequestDetail original,
  required int categoryId,
  required int buildingId,
  required int? roomId,
  required String priority,
  required String title,
  required String description,
}) {
  final trimmedTitle = title.trim();
  final trimmedDescription = description.trim();
  final trimmedPriority = priority.trim();

  final patch = <String, Object?>{};
  if (categoryId != original.category.id) {
    patch['category'] = categoryId;
  }
  if (buildingId != original.building.id) {
    patch['building'] = buildingId;
  }
  if (roomId != original.room?.id) {
    patch['room'] = roomId;
  }
  if (trimmedPriority != original.priority) {
    patch['priority'] = trimmedPriority;
  }
  if (trimmedTitle != original.title) {
    patch['title'] = trimmedTitle;
  }
  if (trimmedDescription != original.description) {
    patch['description'] = trimmedDescription;
  }
  return patch;
}

/// Outcome returned from [EditRequestController.submit].
@immutable
class EditRequestSubmitOutcome {
  const EditRequestSubmitOutcome({
    required this.succeeded,
    this.updatedDetail,
    this.stateChangedError = false,
    this.errorMessage,
  });

  final bool succeeded;
  final RequestDetail? updatedDetail;
  final bool stateChangedError;
  final String? errorMessage;
}

/// Immutable state for editing an existing `submitted` service request.
@immutable
class EditRequestFormState {
  EditRequestFormState({
    required this.original,
    required List<Category> categories,
    required List<Building> buildings,
    List<Room> rooms = const <Room>[],
    required this.selectedCategoryId,
    required this.selectedBuildingId,
    required this.selectedRoomId,
    required this.selectedPriority,
    this.isLoadingRooms = false,
    this.roomsErrorMessage,
    this.isSubmitting = false,
    this.categoryError,
    this.buildingError,
    this.roomError,
    this.priorityError,
    this.titleError,
    this.descriptionError,
    this.bannerErrorMessage,
    this.isNetworkFailure = false,
  }) : categories = List<Category>.unmodifiable(categories),
       buildings = List<Building>.unmodifiable(buildings),
       rooms = List<Room>.unmodifiable(rooms);

  static const Object _unset = Object();

  final RequestDetail original;
  final List<Category> categories;
  final List<Building> buildings;
  final List<Room> rooms;
  final int? selectedCategoryId;
  final int? selectedBuildingId;
  final int? selectedRoomId;
  final RequestPriorityOption selectedPriority;

  final bool isLoadingRooms;
  final String? roomsErrorMessage;
  final bool isSubmitting;

  final String? categoryError;
  final String? buildingError;
  final String? roomError;
  final String? priorityError;
  final String? titleError;
  final String? descriptionError;
  final String? bannerErrorMessage;
  final bool isNetworkFailure;

  EditRequestFormState copyWith({
    List<Category>? categories,
    List<Building>? buildings,
    List<Room>? rooms,
    Object? selectedCategoryId = _unset,
    Object? selectedBuildingId = _unset,
    Object? selectedRoomId = _unset,
    RequestPriorityOption? selectedPriority,
    bool? isLoadingRooms,
    Object? roomsErrorMessage = _unset,
    bool? isSubmitting,
    Object? categoryError = _unset,
    Object? buildingError = _unset,
    Object? roomError = _unset,
    Object? priorityError = _unset,
    Object? titleError = _unset,
    Object? descriptionError = _unset,
    Object? bannerErrorMessage = _unset,
    bool? isNetworkFailure,
  }) {
    return EditRequestFormState(
      original: original,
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
      isLoadingRooms: isLoadingRooms ?? this.isLoadingRooms,
      roomsErrorMessage: identical(roomsErrorMessage, _unset)
          ? this.roomsErrorMessage
          : roomsErrorMessage as String?,
      isSubmitting: isSubmitting ?? this.isSubmitting,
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
    );
  }
}

/// Riverpod family [AsyncNotifier] prefilling and submitting edits (`PATCH`)
/// for a `submitted` [RequestDetail].
class EditRequestController extends AsyncNotifier<EditRequestFormState> {
  EditRequestController(this.initialDetail);

  final RequestDetail initialDetail;
  int _buildGeneration = 0;
  int _roomsGeneration = 0;

  static RequestPriorityOption _priorityFromWire(String wire) {
    for (final option in RequestPriorityOption.values) {
      if (option.wireValue == wire) {
        return option;
      }
    }
    return RequestPriorityOption.medium;
  }

  static List<Category> _ensureInitialCategoryIncluded(
    List<Category> active,
    Category current,
  ) {
    if (active.any((item) => item.id == current.id)) {
      return active;
    }
    return <Category>[current, ...active];
  }

  static List<Building> _ensureInitialBuildingIncluded(
    List<Building> active,
    Building current,
  ) {
    if (active.any((item) => item.id == current.id)) {
      return active;
    }
    return <Building>[current, ...active];
  }

  static List<Room> _ensureInitialRoomIncluded(
    List<Room> active,
    Room? current,
    int buildingId,
  ) {
    if (current == null || current.building != buildingId) {
      return active;
    }
    if (active.any((item) => item.id == current.id)) {
      return active;
    }
    return <Room>[current, ...active];
  }

  @override
  Future<EditRequestFormState> build() async {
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
      lookups.listRooms(buildingId: initialDetail.building.id),
    ]);

    final categories = _ensureInitialCategoryIncluded(
      results[0] as List<Category>,
      initialDetail.category,
    );
    final buildings = _ensureInitialBuildingIncluded(
      results[1] as List<Building>,
      initialDetail.building,
    );
    final rooms = _ensureInitialRoomIncluded(
      results[2] as List<Room>,
      initialDetail.room,
      initialDetail.building.id,
    );

    final formState = EditRequestFormState(
      original: initialDetail,
      categories: categories,
      buildings: buildings,
      rooms: rooms,
      selectedCategoryId: initialDetail.category.id,
      selectedBuildingId: initialDetail.building.id,
      selectedRoomId: initialDetail.room?.id,
      selectedPriority: _priorityFromWire(initialDetail.priority),
    );

    if (generation != _buildGeneration) {
      return formState;
    }
    return formState;
  }

  Future<void> retryInitialLoad() async {
    final generation = ++_buildGeneration;
    _roomsGeneration++;
    state = const AsyncLoading<EditRequestFormState>();

    try {
      final lookups = ref.read(lookupsRepositoryProvider);
      final results = await Future.wait<Object>(<Future<Object>>[
        lookups.listCategories(),
        lookups.listBuildings(),
        lookups.listRooms(buildingId: initialDetail.building.id),
      ]);
      if (generation != _buildGeneration) return;
      state = AsyncData<EditRequestFormState>(
        EditRequestFormState(
          original: initialDetail,
          categories: _ensureInitialCategoryIncluded(
            results[0] as List<Category>,
            initialDetail.category,
          ),
          buildings: _ensureInitialBuildingIncluded(
            results[1] as List<Building>,
            initialDetail.building,
          ),
          rooms: _ensureInitialRoomIncluded(
            results[2] as List<Room>,
            initialDetail.room,
            initialDetail.building.id,
          ),
          selectedCategoryId: initialDetail.category.id,
          selectedBuildingId: initialDetail.building.id,
          selectedRoomId: initialDetail.room?.id,
          selectedPriority: _priorityFromWire(initialDetail.priority),
        ),
      );
    } on Object catch (error, stackTrace) {
      if (generation != _buildGeneration) return;
      state = AsyncError<EditRequestFormState>(error, stackTrace);
    }
  }

  void selectCategory(int? categoryId) {
    final current = state.asData?.value;
    if (current == null || current.isSubmitting) return;
    state = AsyncData<EditRequestFormState>(
      current.copyWith(selectedCategoryId: categoryId, categoryError: null),
    );
  }

  Future<void> selectBuilding(int? buildingId) async {
    final current = state.asData?.value;
    if (current == null || current.isSubmitting) return;
    if (current.selectedBuildingId == buildingId &&
        current.roomsErrorMessage == null) {
      return;
    }

    final roomsGeneration = ++_roomsGeneration;
    if (buildingId == null) {
      state = AsyncData<EditRequestFormState>(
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

    state = AsyncData<EditRequestFormState>(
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

    await _fetchRooms(buildingId: buildingId, roomsGeneration: roomsGeneration);
  }

  Future<void> retryLoadRooms() async {
    final current = state.asData?.value;
    final buildingId = current?.selectedBuildingId;
    if (current == null || buildingId == null || current.isSubmitting) return;

    final roomsGeneration = ++_roomsGeneration;
    state = AsyncData<EditRequestFormState>(
      current.copyWith(isLoadingRooms: true, roomsErrorMessage: null),
    );
    await _fetchRooms(buildingId: buildingId, roomsGeneration: roomsGeneration);
  }

  Future<void> _fetchRooms({
    required int buildingId,
    required int roomsGeneration,
  }) async {
    try {
      final fetched = await ref
          .read(lookupsRepositoryProvider)
          .listRooms(buildingId: buildingId);
      if (roomsGeneration != _roomsGeneration) return;
      final latest = state.asData?.value;
      if (latest == null || latest.selectedBuildingId != buildingId) return;

      state = AsyncData<EditRequestFormState>(
        latest.copyWith(
          rooms: _ensureInitialRoomIncluded(
            fetched,
            initialDetail.room,
            buildingId,
          ),
          isLoadingRooms: false,
          roomsErrorMessage: null,
        ),
      );
    } on Object catch (error) {
      if (roomsGeneration != _roomsGeneration) return;
      final latest = state.asData?.value;
      if (latest == null || latest.selectedBuildingId != buildingId) return;

      state = AsyncData<EditRequestFormState>(
        latest.copyWith(
          rooms: const <Room>[],
          isLoadingRooms: false,
          roomsErrorMessage: mapRequesterActionError(error),
        ),
      );
    }
  }

  void selectRoom(int? roomId) {
    final current = state.asData?.value;
    if (current == null || current.isSubmitting) return;
    state = AsyncData<EditRequestFormState>(
      current.copyWith(selectedRoomId: roomId, roomError: null),
    );
  }

  void selectPriority(RequestPriorityOption priority) {
    final current = state.asData?.value;
    if (current == null || current.isSubmitting) return;
    state = AsyncData<EditRequestFormState>(
      current.copyWith(selectedPriority: priority, priorityError: null),
    );
  }

  void clearTitleError() {
    final current = state.asData?.value;
    if (current == null || current.titleError == null) return;
    state = AsyncData<EditRequestFormState>(current.copyWith(titleError: null));
  }

  void clearDescriptionError() {
    final current = state.asData?.value;
    if (current == null || current.descriptionError == null) return;
    state = AsyncData<EditRequestFormState>(
      current.copyWith(descriptionError: null),
    );
  }

  /// Validates edits, builds a diff of only the changed fields, and sends
  /// `PATCH /api/v1/requests/{id}/`.
  Future<EditRequestSubmitOutcome> submit({
    required String title,
    required String description,
  }) async {
    final current = state.asData?.value;
    if (current == null || current.isSubmitting) {
      return const EditRequestSubmitOutcome(succeeded: false);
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
    } else if (trimmedTitle.length > NewRequestController.maxTitleLength) {
      titleError =
          'Title must be ${NewRequestController.maxTitleLength} characters or fewer.';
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
      state = AsyncData<EditRequestFormState>(
        current.copyWith(
          categoryError: categoryError,
          buildingError: buildingError,
          titleError: titleError,
          descriptionError: descriptionError,
          bannerErrorMessage: null,
          isNetworkFailure: false,
        ),
      );
      return const EditRequestSubmitOutcome(succeeded: false);
    }

    final changedFields = buildChangedRequestFieldsPatch(
      original: current.original,
      categoryId: current.selectedCategoryId!,
      buildingId: current.selectedBuildingId!,
      roomId: current.selectedRoomId,
      priority: current.selectedPriority.wireValue,
      title: trimmedTitle,
      description: trimmedDescription,
    );

    if (changedFields.isEmpty) {
      return EditRequestSubmitOutcome(
        succeeded: true,
        updatedDetail: current.original,
      );
    }

    final generation = _buildGeneration;
    state = AsyncData<EditRequestFormState>(
      current.copyWith(
        isSubmitting: true,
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

    try {
      final updated = await ref
          .read(requestsRepositoryProvider)
          .update(id: current.original.id, fields: changedFields);

      ref.invalidate(requestsListControllerProvider);
      final detailProvider = requestDetailControllerProvider(
        current.original.id,
      );
      if (ref.read(detailProvider.exists)) {
        ref.read(detailProvider.notifier).applyUpdatedDetail(updated);
      } else {
        ref.invalidate(detailProvider);
      }

      if (generation == _buildGeneration && state.hasValue) {
        state = AsyncData<EditRequestFormState>(
          state.requireValue.copyWith(isSubmitting: false),
        );
      }
      return EditRequestSubmitOutcome(succeeded: true, updatedDetail: updated);
    } on ApiException catch (error) {
      final friendlyMessage = mapRequesterActionError(error);
      final stateChanged = shouldRefreshAfterActionError(error);
      if (stateChanged) {
        ref.invalidate(requestsListControllerProvider);
        final detailProvider = requestDetailControllerProvider(
          current.original.id,
        );
        if (ref.read(detailProvider.exists)) {
          await ref.read(detailProvider.notifier).refresh();
        } else {
          ref.invalidate(detailProvider);
        }
      }

      if (generation == _buildGeneration && state.hasValue) {
        final serverCategory = firstFieldValidationError(
          error.details,
          'category',
        );
        final serverBuilding = firstFieldValidationError(
          error.details,
          'building',
        );
        final serverRoom = firstFieldValidationError(error.details, 'room');
        final serverPriority = firstFieldValidationError(
          error.details,
          'priority',
        );
        final serverTitle = firstFieldValidationError(error.details, 'title');
        final serverDescription = firstFieldValidationError(
          error.details,
          'description',
        );
        final nonField = firstFieldValidationError(
          error.details,
          'non_field_errors',
        );
        final hasFieldSpecificError =
            serverCategory != null ||
            serverBuilding != null ||
            serverRoom != null ||
            serverPriority != null ||
            serverTitle != null ||
            serverDescription != null;
        final bannerText =
            nonField ??
            (hasFieldSpecificError
                ? (error.message.trim().isNotEmpty
                      ? error.message.trim()
                      : null)
                : friendlyMessage);

        state = AsyncData<EditRequestFormState>(
          state.requireValue.copyWith(
            isSubmitting: false,
            categoryError: serverCategory,
            buildingError: serverBuilding,
            roomError: serverRoom,
            priorityError: serverPriority,
            titleError: serverTitle,
            descriptionError: serverDescription,
            isNetworkFailure: error.isNetworkError,
            bannerErrorMessage: bannerText,
          ),
        );
      }

      return EditRequestSubmitOutcome(
        succeeded: false,
        stateChangedError: stateChanged,
        errorMessage: friendlyMessage,
      );
    } on Object catch (error) {
      final friendlyMessage = mapRequesterActionError(error);
      if (generation == _buildGeneration && state.hasValue) {
        state = AsyncData<EditRequestFormState>(
          state.requireValue.copyWith(
            isSubmitting: false,
            isNetworkFailure: false,
            bannerErrorMessage: friendlyMessage,
          ),
        );
      }
      return EditRequestSubmitOutcome(
        succeeded: false,
        errorMessage: friendlyMessage,
      );
    }
  }
}

final editRequestControllerProvider = AsyncNotifierProvider.autoDispose
    .family<EditRequestController, EditRequestFormState, RequestDetail>(
      EditRequestController.new,
      retry: (_, _) => null,
    );

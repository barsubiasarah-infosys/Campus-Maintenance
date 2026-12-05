import 'package:flutter/foundation.dart' show immutable;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/network/api_exception.dart';
import '../../auth/application/session_controller.dart';
import '../../auth/application/session_state.dart';
import '../../technician/application/technician_jobs_controller.dart';
import '../data/requests_repository.dart';
import '../domain/request_models.dart';
import 'requester_action_errors.dart';
import 'requests_list_controller.dart';

/// Returns `true` when [error] represents an HTTP `404` or `not_found` response.
bool isRequestNotFoundError(Object error) {
  return error is ApiException &&
      (error.statusCode == 404 || error.code == 'not_found');
}

/// Result of executing a requester action on [RequestDetailController].
@immutable
class RequestActionOutcome {
  const RequestActionOutcome({
    required this.succeeded,
    this.updatedDetail,
    this.errorMessage,
  });

  final bool succeeded;
  final RequestDetail? updatedDetail;
  final String? errorMessage;
}

/// Riverpod family [AsyncNotifier] loading, refreshing, and mutating a single
/// [RequestDetail] by `requestId`.
class RequestDetailController extends AsyncNotifier<RequestDetail> {
  RequestDetailController(this.requestId);

  final int requestId;
  int _generation = 0;

  @override
  Future<RequestDetail> build() async {
    final generation = ++_generation;
    ref.onDispose(() {
      _generation++;
    });

    // Scope cached detail to the active authenticated user.
    ref.watch(
      sessionControllerProvider.select(
        (s) => s is SessionAuthenticated ? s.user.id : null,
      ),
    );

    if (requestId <= 0) {
      throw _notFoundException();
    }

    final detail = await ref.watch(requestsRepositoryProvider).get(requestId);
    if (generation != _generation) {
      return detail;
    }
    return detail;
  }

  /// Retries loading from an `ErrorState` by showing the loading skeleton.
  Future<void> retry() async {
    final generation = ++_generation;
    state = const AsyncLoading<RequestDetail>();

    try {
      if (requestId <= 0) {
        throw _notFoundException();
      }
      final detail = await ref.read(requestsRepositoryProvider).get(requestId);
      if (generation != _generation) return;
      state = AsyncData<RequestDetail>(detail);
    } on Object catch (error, stackTrace) {
      if (generation != _generation) return;
      state = AsyncError<RequestDetail>(error, stackTrace);
    }
  }

  /// Pull-to-refresh: fetches fresh detail from the server.
  ///
  /// Returns a non-null user-facing error message when a transient failure
  /// occurs after data was already loaded so the screen can keep existing
  /// content visible while notifying the user.
  Future<String?> refresh() async {
    final generation = ++_generation;
    final previousData = state.asData?.value;

    try {
      if (requestId <= 0) {
        throw _notFoundException();
      }
      final detail = await ref.read(requestsRepositoryProvider).get(requestId);
      if (generation != _generation) return null;
      state = AsyncData<RequestDetail>(detail);
      return null;
    } on Object catch (error, stackTrace) {
      if (generation != _generation) return null;
      if (previousData != null && !isRequestNotFoundError(error)) {
        state = AsyncData<RequestDetail>(previousData);
        return mapRequesterActionError(error);
      }
      state = AsyncError<RequestDetail>(error, stackTrace);
      return null;
    }
  }

  /// Applies a freshly returned [detail] from an edit or action endpoint and
  /// invalidates paginated requester and technician lists so list and detail stay in sync.
  void applyUpdatedDetail(RequestDetail detail) {
    _generation++;
    state = AsyncData<RequestDetail>(detail);
    _invalidateRequestLists();
  }

  void _invalidateRequestLists() {
    ref.invalidate(requestsListControllerProvider);
    ref.invalidate(technicianJobsControllerProvider);
  }

  /// Acknowledges completion of the request (`POST requests/{id}/acknowledge/`).
  ///
  /// Updates both the detail state and the requester list on success, and
  /// refreshes server state automatically if the server reports a stale
  /// status/permission error (`invalid_transition`, `permission_denied`, `not_found`).
  Future<RequestActionOutcome> acknowledge({
    String? note,
    int? rating,
    String? ratingFeedback,
  }) async {
    final generation = _generation;
    try {
      final updated = await ref
          .read(requestsRepositoryProvider)
          .acknowledge(
            id: requestId,
            note: note,
            rating: rating,
            ratingFeedback: ratingFeedback,
          );
      if (generation == _generation) {
        applyUpdatedDetail(updated);
      }
      return RequestActionOutcome(succeeded: true, updatedDetail: updated);
    } on Object catch (error) {
      final message = mapRequesterActionError(error);
      if (shouldRefreshAfterActionError(error)) {
        _invalidateRequestLists();
        await refresh();
      }
      return RequestActionOutcome(succeeded: false, errorMessage: message);
    }
  }

  /// Starts work on an assigned request (`POST requests/{id}/start/`).
  Future<RequestActionOutcome> startWork({String? note}) async {
    final generation = _generation;
    try {
      final updated = await ref
          .read(requestsRepositoryProvider)
          .startWork(id: requestId, note: note);
      if (generation == _generation) {
        applyUpdatedDetail(updated);
      }
      return RequestActionOutcome(succeeded: true, updatedDetail: updated);
    } on Object catch (error) {
      final message = mapRequesterActionError(error);
      if (shouldRefreshAfterActionError(error)) {
        _invalidateRequestLists();
        await refresh();
      }
      return RequestActionOutcome(succeeded: false, errorMessage: message);
    }
  }

  /// Records a technician work log note (`POST requests/{id}/worklogs/`) and
  /// refreshes the request detail so the new entry appears immediately.
  Future<RequestActionOutcome> addWorkLog({required String notes}) async {
    final trimmed = notes.trim();
    if (trimmed.isEmpty) {
      return const RequestActionOutcome(
        succeeded: false,
        errorMessage: 'Enter your work notes before saving.',
      );
    }

    try {
      await ref
          .read(requestsRepositoryProvider)
          .addWorkLog(id: requestId, notes: trimmed);
      await refresh();
      return RequestActionOutcome(
        succeeded: true,
        updatedDetail: state.asData?.value,
      );
    } on Object catch (error) {
      final message = mapRequesterActionError(error);
      if (shouldRefreshAfterActionError(error)) {
        _invalidateRequestLists();
        await refresh();
      }
      return RequestActionOutcome(succeeded: false, errorMessage: message);
    }
  }

  /// Cancels a `submitted` or `under_review` request (`POST requests/{id}/cancel/`).
  Future<RequestActionOutcome> cancelRequest({required String reason}) async {
    final trimmed = reason.trim();
    if (trimmed.isEmpty) {
      return const RequestActionOutcome(
        succeeded: false,
        errorMessage: 'Enter a reason for cancelling this request.',
      );
    }

    final generation = _generation;
    try {
      final updated = await ref
          .read(requestsRepositoryProvider)
          .cancelRequest(requestId, reason: trimmed);
      if (generation == _generation) {
        applyUpdatedDetail(updated);
      }
      return RequestActionOutcome(succeeded: true, updatedDetail: updated);
    } on Object catch (error) {
      final message = mapRequesterActionError(error);
      if (shouldRefreshAfterActionError(error)) {
        _invalidateRequestLists();
        await refresh();
      }
      return RequestActionOutcome(succeeded: false, errorMessage: message);
    }
  }

  /// Reopens/disputes a `completed` request (`POST requests/{id}/reopen/`).
  Future<RequestActionOutcome> reopenRequest({required String reason}) async {
    final trimmed = reason.trim();
    if (trimmed.isEmpty) {
      return const RequestActionOutcome(
        succeeded: false,
        errorMessage: 'Enter a reason for reopening this request.',
      );
    }

    final generation = _generation;
    try {
      final updated = await ref
          .read(requestsRepositoryProvider)
          .reopenRequest(requestId, reason: trimmed);
      if (generation == _generation) {
        applyUpdatedDetail(updated);
      }
      return RequestActionOutcome(succeeded: true, updatedDetail: updated);
    } on Object catch (error) {
      final message = mapRequesterActionError(error);
      if (shouldRefreshAfterActionError(error)) {
        _invalidateRequestLists();
        await refresh();
      }
      return RequestActionOutcome(succeeded: false, errorMessage: message);
    }
  }

  /// Deletes an attachment (`DELETE requests/{requestId}/attachments/{attachmentId}/`)
  /// and refreshes request detail.
  Future<RequestActionOutcome> deleteAttachment({
    required int attachmentId,
  }) async {
    try {
      await ref
          .read(requestsRepositoryProvider)
          .deleteAttachment(requestId: requestId, attachmentId: attachmentId);
      _invalidateRequestLists();
      await refresh();
      return RequestActionOutcome(
        succeeded: true,
        updatedDetail: state.asData?.value,
      );
    } on Object catch (error) {
      final message = mapRequesterActionError(error);
      if (shouldRefreshAfterActionError(error)) {
        _invalidateRequestLists();
        await refresh();
      }
      return RequestActionOutcome(succeeded: false, errorMessage: message);
    }
  }

  /// Updates an existing work log entry (`PATCH requests/{requestId}/worklogs/{logId}/`)
  /// and refreshes request detail.
  Future<RequestActionOutcome> updateWorkLog({
    required int logId,
    required String notes,
  }) async {
    final trimmed = notes.trim();
    if (trimmed.isEmpty) {
      return const RequestActionOutcome(
        succeeded: false,
        errorMessage: 'Enter your work notes before saving.',
      );
    }

    try {
      await ref
          .read(requestsRepositoryProvider)
          .updateWorkLog(requestId: requestId, logId: logId, notes: trimmed);
      await refresh();
      return RequestActionOutcome(
        succeeded: true,
        updatedDetail: state.asData?.value,
      );
    } on Object catch (error) {
      final message = mapRequesterActionError(error);
      if (shouldRefreshAfterActionError(error)) {
        _invalidateRequestLists();
        await refresh();
      }
      return RequestActionOutcome(succeeded: false, errorMessage: message);
    }
  }

  /// Deletes an existing work log entry (`DELETE requests/{requestId}/worklogs/{logId}/`)
  /// and refreshes request detail.
  Future<RequestActionOutcome> deleteWorkLog({required int logId}) async {
    try {
      await ref
          .read(requestsRepositoryProvider)
          .deleteWorkLog(requestId: requestId, logId: logId);
      await refresh();
      return RequestActionOutcome(
        succeeded: true,
        updatedDetail: state.asData?.value,
      );
    } on Object catch (error) {
      final message = mapRequesterActionError(error);
      if (shouldRefreshAfterActionError(error)) {
        _invalidateRequestLists();
        await refresh();
      }
      return RequestActionOutcome(succeeded: false, errorMessage: message);
    }
  }

  /// Creates a discussion comment (`POST requests/{id}/comments/`) and
  /// refreshes request detail.
  Future<RequestActionOutcome> createComment({required String body}) async {
    final trimmed = body.trim();
    if (trimmed.isEmpty) {
      return const RequestActionOutcome(
        succeeded: false,
        errorMessage: 'Enter a comment before sending.',
      );
    }

    try {
      await ref
          .read(requestsRepositoryProvider)
          .createComment(requestId: requestId, body: trimmed);
      await refresh();
      return RequestActionOutcome(
        succeeded: true,
        updatedDetail: state.asData?.value,
      );
    } on Object catch (error) {
      final message = mapRequesterActionError(error);
      if (shouldRefreshAfterActionError(error)) {
        _invalidateRequestLists();
        await refresh();
      }
      return RequestActionOutcome(succeeded: false, errorMessage: message);
    }
  }

  /// Updates an existing comment (`PATCH requests/{id}/comments/{cid}/`) and
  /// refreshes request detail.
  Future<RequestActionOutcome> updateComment({
    required int commentId,
    required String body,
  }) async {
    final trimmed = body.trim();
    if (trimmed.isEmpty) {
      return const RequestActionOutcome(
        succeeded: false,
        errorMessage: 'Enter a comment before saving.',
      );
    }

    try {
      await ref
          .read(requestsRepositoryProvider)
          .updateComment(
            requestId: requestId,
            commentId: commentId,
            body: trimmed,
          );
      await refresh();
      return RequestActionOutcome(
        succeeded: true,
        updatedDetail: state.asData?.value,
      );
    } on Object catch (error) {
      final message = mapRequesterActionError(error);
      if (shouldRefreshAfterActionError(error)) {
        _invalidateRequestLists();
        await refresh();
      }
      return RequestActionOutcome(succeeded: false, errorMessage: message);
    }
  }

  /// Deletes a comment (`DELETE requests/{id}/comments/{cid}/`) and
  /// refreshes request detail.
  Future<RequestActionOutcome> deleteComment({required int commentId}) async {
    try {
      await ref
          .read(requestsRepositoryProvider)
          .deleteComment(requestId: requestId, commentId: commentId);
      await refresh();
      return RequestActionOutcome(
        succeeded: true,
        updatedDetail: state.asData?.value,
      );
    } on Object catch (error) {
      final message = mapRequesterActionError(error);
      if (shouldRefreshAfterActionError(error)) {
        _invalidateRequestLists();
        await refresh();
      }
      return RequestActionOutcome(succeeded: false, errorMessage: message);
    }
  }

  static ApiException _notFoundException() {
    return ApiException(
      statusCode: 404,
      code: 'not_found',
      message: 'Request not found.',
    );
  }
}

final requestDetailControllerProvider = AsyncNotifierProvider.autoDispose
    .family<RequestDetailController, RequestDetail, int>(
      RequestDetailController.new,
      retry: (_, _) => null,
    );

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/network/api_exception.dart';
import '../../../core/widgets/error_state.dart';
import '../../auth/application/session_controller.dart';
import '../../auth/application/session_state.dart';
import '../data/requests_repository.dart';
import '../domain/request_models.dart';

/// Returns `true` when [error] represents an HTTP `404` or `not_found` response.
bool isRequestNotFoundError(Object error) {
  return error is ApiException &&
      (error.statusCode == 404 || error.code == 'not_found');
}

/// Riverpod family [AsyncNotifier] loading and refreshing a single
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

  /// Retries loading from an [ErrorState] by showing the loading skeleton.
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
        if (error is ApiException && error.message.trim().isNotEmpty) {
          return error.message.trim();
        }
        return ErrorState.genericMessage;
      }
      state = AsyncError<RequestDetail>(error, stackTrace);
      return null;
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
    );

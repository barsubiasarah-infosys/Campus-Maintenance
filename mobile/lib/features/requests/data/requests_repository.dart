import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/network/api_client.dart';
import '../../../core/network/paged_response.dart';
import '../../../core/widgets/photo_picker.dart';
import '../domain/request_models.dart';

typedef MultipartPhotoFactory = Future<MultipartFile> Function(
  PickedPhoto photo,
);

/// Normalizes either a single [status] wire string or a list of [statuses]
/// into the backend `?status=...` query value (comma-separated for multiples).
String? resolveRequestStatusQuery({
  String? status,
  List<RequestStatus>? statuses,
}) {
  if (statuses != null && statuses.isNotEmpty) {
    final joined = statuses
        .map((item) => item.wireValue.trim())
        .where((item) => item.isNotEmpty)
        .toSet()
        .join(',');
    if (joined.isNotEmpty) {
      return joined;
    }
  }
  final trimmedStatus = status?.trim();
  if (trimmedStatus != null && trimmedStatus.isNotEmpty) {
    return trimmedStatus;
  }
  return null;
}

/// Repository contract for `/api/v1/requests/` operations.
abstract interface class RequestsRepository {
  /// Fetches a page of service requests scoped by the server to the current user.
  Future<PagedResponse<RequestSummary>> list({
    String? status,
    List<RequestStatus>? statuses,
    String? search,
    String? priority,
    int? categoryId,
    int? buildingId,
    bool overdueOnly = false,
    String? ordering,
    int? page,
  });

  /// Fetches the next page from a server-provided pagination `next` URL.
  Future<PagedResponse<RequestSummary>> listFromUrl(String nextUrl);

  /// Fetches full service request detail (`GET /api/v1/requests/{id}/`).
  Future<RequestDetail> get(int id);

  /// Creates a new service request (`POST /api/v1/requests/`).
  Future<RequestDetail> create(CreateRequestInput input);

  /// Partially updates a submitted service request (`PATCH /api/v1/requests/{id}/`)
  /// sending only the changed [fields].
  Future<RequestDetail> update({
    required int id,
    required Map<String, Object?> fields,
  });

  /// Acknowledges resolution of a completed request (`POST /api/v1/requests/{id}/acknowledge/`).
  Future<RequestDetail> acknowledge({
    required int id,
    String? note,
    int? rating,
    String? ratingFeedback,
  });

  /// Cancels a `submitted` or `under_review` request (`POST /api/v1/requests/{id}/cancel/`).
  Future<RequestDetail> cancelRequest(int id, {required String reason});

  /// Reopens/disputes a `completed` request (`POST /api/v1/requests/{id}/reopen/`).
  Future<RequestDetail> reopenRequest(int id, {required String reason});

  /// Starts work on an assigned request (`POST /api/v1/requests/{id}/start/`).
  Future<RequestDetail> startWork({required int id, String? note});

  /// Records a technician work log entry (`POST /api/v1/requests/{id}/worklogs/`).
  Future<WorkLogItem> addWorkLog({required int id, required String notes});

  /// Updates an existing technician work log entry (`PATCH /api/v1/requests/{requestId}/worklogs/{logId}/`).
  Future<WorkLogItem> updateWorkLog({
    required int requestId,
    required int logId,
    required String notes,
  });

  /// Deletes a technician work log entry (`DELETE /api/v1/requests/{requestId}/worklogs/{logId}/`).
  Future<void> deleteWorkLog({required int requestId, required int logId});

  /// Marks an `in_progress` request as completed (`POST /api/v1/requests/{id}/complete/`).
  Future<RequestDetail> completeWork({
    required int id,
    required String completionNotes,
  });

  /// Uploads a single photo attachment (`POST /api/v1/requests/{id}/attachments/`).
  Future<RequestAttachment> uploadAttachment({
    required int requestId,
    required PickedPhoto photo,
    required String kind,
  });

  /// Deletes an attachment (`DELETE /api/v1/requests/{requestId}/attachments/{attachmentId}/`).
  Future<void> deleteAttachment({
    required int requestId,
    required int attachmentId,
  });

  /// Creates a discussion comment (`POST /api/v1/requests/{requestId}/comments/`).
  Future<RequestComment> createComment({
    required int requestId,
    required String body,
  });

  /// Updates an existing discussion comment (`PATCH /api/v1/requests/{requestId}/comments/{commentId}/`).
  Future<RequestComment> updateComment({
    required int requestId,
    required int commentId,
    required String body,
  });

  /// Deletes a discussion comment (`DELETE /api/v1/requests/{requestId}/comments/{commentId}/`).
  Future<void> deleteComment({
    required int requestId,
    required int commentId,
  });
}

/// Production [RequestsRepository] backed by M2's [ApiClient].
class ApiRequestsRepository implements RequestsRepository {
  const ApiRequestsRepository({
    required this.apiClient,
    MultipartPhotoFactory? multipartPhotoFactory,
  }) : _multipartPhotoFactory = multipartPhotoFactory ?? _defaultMultipartPhoto;

  final ApiClient apiClient;
  final MultipartPhotoFactory _multipartPhotoFactory;

  static Future<MultipartFile> _defaultMultipartPhoto(PickedPhoto photo) {
    return MultipartFile.fromFile(photo.path, filename: photo.name);
  }

  @override
  Future<PagedResponse<RequestSummary>> list({
    String? status,
    List<RequestStatus>? statuses,
    String? search,
    String? priority,
    int? categoryId,
    int? buildingId,
    bool overdueOnly = false,
    String? ordering,
    int? page,
  }) {
    final resolvedStatus = resolveRequestStatusQuery(
      status: status,
      statuses: statuses,
    );
    final queryParameters = <String, dynamic>{};
    if (resolvedStatus != null) {
      queryParameters['status'] = resolvedStatus;
    }
    final trimmedSearch = search?.trim();
    if (trimmedSearch != null && trimmedSearch.isNotEmpty) {
      queryParameters['search'] = trimmedSearch;
    }
    final trimmedPriority = priority?.trim();
    if (trimmedPriority != null && trimmedPriority.isNotEmpty) {
      queryParameters['priority'] = trimmedPriority;
    }
    if (categoryId != null) {
      queryParameters['category'] = categoryId;
    }
    if (buildingId != null) {
      queryParameters['building'] = buildingId;
    }
    if (overdueOnly) {
      queryParameters['overdue'] = 'true';
    }
    final trimmedOrdering = ordering?.trim();
    if (trimmedOrdering != null &&
        trimmedOrdering.isNotEmpty &&
        trimmedOrdering != RequestListFilters.defaultOrdering) {
      queryParameters['ordering'] = trimmedOrdering;
    }

    return apiClient.getPage<RequestSummary>(
      'requests/',
      page: page,
      queryParameters: queryParameters.isEmpty ? null : queryParameters,
      itemFromJson: RequestSummary.fromJson,
    );
  }

  @override
  Future<PagedResponse<RequestSummary>> listFromUrl(String nextUrl) {
    return apiClient.getPageFromUrl<RequestSummary>(
      nextUrl,
      itemFromJson: RequestSummary.fromJson,
    );
  }

  @override
  Future<RequestDetail> get(int id) async {
    final response = await apiClient.get<Object?>('requests/$id/');
    return RequestDetail.fromJson(response.data);
  }

  @override
  Future<RequestDetail> create(CreateRequestInput input) async {
    final response = await apiClient.post<Object?>(
      'requests/',
      data: input.toJson(),
    );
    return RequestDetail.fromJson(response.data);
  }

  @override
  Future<RequestDetail> update({
    required int id,
    required Map<String, Object?> fields,
  }) async {
    final response = await apiClient.patch<Object?>(
      'requests/$id/',
      data: fields,
    );
    return RequestDetail.fromJson(response.data);
  }

  @override
  Future<RequestDetail> acknowledge({
    required int id,
    String? note,
    int? rating,
    String? ratingFeedback,
  }) async {
    final trimmedNote = note?.trim() ?? '';
    final trimmedFeedback = ratingFeedback?.trim() ?? '';
    final payload = <String, Object>{
      if (trimmedNote.isNotEmpty) 'note': trimmedNote,
      'rating': ?rating,
      if (rating != null && trimmedFeedback.isNotEmpty)
        'rating_feedback': trimmedFeedback,
    };
    final response = await apiClient.post<Object?>(
      'requests/$id/acknowledge/',
      data: payload,
    );
    return RequestDetail.fromJson(response.data);
  }

  @override
  Future<RequestDetail> cancelRequest(int id, {required String reason}) async {
    final response = await apiClient.post<Object?>(
      'requests/$id/cancel/',
      data: <String, Object>{'reason': reason.trim()},
    );
    return RequestDetail.fromJson(response.data);
  }

  @override
  Future<RequestDetail> reopenRequest(int id, {required String reason}) async {
    final response = await apiClient.post<Object?>(
      'requests/$id/reopen/',
      data: <String, Object>{'reason': reason.trim()},
    );
    return RequestDetail.fromJson(response.data);
  }

  @override
  Future<RequestDetail> startWork({required int id, String? note}) async {
    final trimmedNote = note?.trim() ?? '';
    final payload = <String, Object>{
      if (trimmedNote.isNotEmpty) 'note': trimmedNote,
    };
    final response = await apiClient.post<Object?>(
      'requests/$id/start/',
      data: payload,
    );
    return RequestDetail.fromJson(response.data);
  }

  @override
  Future<WorkLogItem> addWorkLog({
    required int id,
    required String notes,
  }) async {
    final response = await apiClient.post<Object?>(
      'requests/$id/worklogs/',
      data: <String, Object>{'notes': notes.trim()},
    );
    return WorkLogItem.fromJson(response.data);
  }

  @override
  Future<WorkLogItem> updateWorkLog({
    required int requestId,
    required int logId,
    required String notes,
  }) async {
    final response = await apiClient.patch<Object?>(
      'requests/$requestId/worklogs/$logId/',
      data: <String, Object>{'notes': notes.trim()},
    );
    return WorkLogItem.fromJson(response.data);
  }

  @override
  Future<void> deleteWorkLog({
    required int requestId,
    required int logId,
  }) async {
    await apiClient.delete<Object?>('requests/$requestId/worklogs/$logId/');
  }

  @override
  Future<RequestDetail> completeWork({
    required int id,
    required String completionNotes,
  }) async {
    final response = await apiClient.post<Object?>(
      'requests/$id/complete/',
      data: <String, Object>{'completion_notes': completionNotes.trim()},
    );
    return RequestDetail.fromJson(response.data);
  }

  @override
  Future<RequestAttachment> uploadAttachment({
    required int requestId,
    required PickedPhoto photo,
    required String kind,
  }) async {
    final filePart = await _multipartPhotoFactory(photo);
    final formData = FormData.fromMap(<String, Object>{
      'kind': kind.trim(),
      'file': filePart,
    });

    final response = await apiClient.post<Object?>(
      'requests/$requestId/attachments/',
      data: formData,
      options: Options(contentType: Headers.multipartFormDataContentType),
    );
    return RequestAttachment.fromJson(response.data);
  }

  @override
  Future<void> deleteAttachment({
    required int requestId,
    required int attachmentId,
  }) async {
    await apiClient.delete<Object?>(
      'requests/$requestId/attachments/$attachmentId/',
    );
  }

  @override
  Future<RequestComment> createComment({
    required int requestId,
    required String body,
  }) async {
    final response = await apiClient.post<Object?>(
      'requests/$requestId/comments/',
      data: <String, Object>{'body': body.trim()},
    );
    return RequestComment.fromJson(response.data);
  }

  @override
  Future<RequestComment> updateComment({
    required int requestId,
    required int commentId,
    required String body,
  }) async {
    final response = await apiClient.patch<Object?>(
      'requests/$requestId/comments/$commentId/',
      data: <String, Object>{'body': body.trim()},
    );
    return RequestComment.fromJson(response.data);
  }

  @override
  Future<void> deleteComment({
    required int requestId,
    required int commentId,
  }) async {
    await apiClient.delete<Object?>(
      'requests/$requestId/comments/$commentId/',
    );
  }
}

final requestsRepositoryProvider = Provider<RequestsRepository>((ref) {
  return ApiRequestsRepository(apiClient: ref.watch(apiClientProvider));
});

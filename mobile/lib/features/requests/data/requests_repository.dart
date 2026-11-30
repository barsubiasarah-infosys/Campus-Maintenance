import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/network/api_client.dart';
import '../../../core/network/paged_response.dart';
import '../../../core/widgets/photo_picker.dart';
import '../domain/request_models.dart';

typedef MultipartPhotoFactory = Future<MultipartFile> Function(
  PickedPhoto photo,
);

/// Repository contract for `/api/v1/requests/` operations.
abstract interface class RequestsRepository {
  /// Fetches a page of service requests scoped by the server to the current user.
  Future<PagedResponse<RequestSummary>> list({String? status, int? page});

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
  Future<RequestDetail> acknowledge({required int id, String? note});

  /// Starts work on an assigned request (`POST /api/v1/requests/{id}/start/`).
  Future<RequestDetail> startWork({required int id, String? note});

  /// Records a technician work log entry (`POST /api/v1/requests/{id}/worklogs/`).
  Future<WorkLogItem> addWorkLog({required int id, required String notes});

  /// Marks an `in_progress` request as completed (`POST /api/v1/requests/{id}/complete/`).
  Future<RequestDetail> completeWork({
    required int id,
    required String completionNotes,
    String? note,
  });

  /// Uploads a single photo attachment (`POST /api/v1/requests/{id}/attachments/`).
  Future<RequestAttachment> uploadAttachment({
    required int requestId,
    required PickedPhoto photo,
    required String kind,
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
  Future<PagedResponse<RequestSummary>> list({String? status, int? page}) {
    final trimmedStatus = status?.trim();
    final queryParameters = <String, dynamic>{
      if (trimmedStatus != null && trimmedStatus.isNotEmpty)
        'status': trimmedStatus,
    };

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
  Future<RequestDetail> acknowledge({required int id, String? note}) async {
    final trimmedNote = note?.trim() ?? '';
    final payload = <String, Object>{
      if (trimmedNote.isNotEmpty) 'note': trimmedNote,
    };
    final response = await apiClient.post<Object?>(
      'requests/$id/acknowledge/',
      data: payload,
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
  Future<RequestDetail> completeWork({
    required int id,
    required String completionNotes,
    String? note,
  }) async {
    final trimmedNote = note?.trim() ?? '';
    final payload = <String, Object>{
      'completion_notes': completionNotes.trim(),
      if (trimmedNote.isNotEmpty) 'note': trimmedNote,
    };
    final response = await apiClient.post<Object?>(
      'requests/$id/complete/',
      data: payload,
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
}

final requestsRepositoryProvider = Provider<RequestsRepository>((ref) {
  return ApiRequestsRepository(apiClient: ref.watch(apiClientProvider));
});

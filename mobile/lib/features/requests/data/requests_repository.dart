import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/network/api_client.dart';
import '../../../core/network/paged_response.dart';
import '../domain/request_models.dart';

/// Repository contract for `/api/v1/requests/` operations.
abstract interface class RequestsRepository {
  /// Fetches a page of service requests scoped by the server to the current user.
  Future<PagedResponse<RequestSummary>> list({String? status, int? page});

  /// Fetches the next page from a server-provided pagination `next` URL.
  Future<PagedResponse<RequestSummary>> listFromUrl(String nextUrl);

  /// Fetches full service request detail (`GET /api/v1/requests/{id}/`).
  Future<RequestDetail> get(int id);
}

/// Production [RequestsRepository] backed by M2's [ApiClient].
class ApiRequestsRepository implements RequestsRepository {
  const ApiRequestsRepository({required this.apiClient});

  final ApiClient apiClient;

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
}

final requestsRepositoryProvider = Provider<RequestsRepository>((ref) {
  return ApiRequestsRepository(apiClient: ref.watch(apiClientProvider));
});

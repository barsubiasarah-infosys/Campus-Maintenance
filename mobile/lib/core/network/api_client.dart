import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../features/auth/data/session_storage.dart';
import '../config/app_config.dart';
import '../utils/url_utils.dart';
import 'api_exception.dart';
import 'auth_interceptor.dart';
import 'paged_response.dart';

/// Dio-backed HTTP client configured for the `/api/v1/` backend contract.
///
/// Never logs request bodies, response bodies, headers, or authentication tokens.
class ApiClient {
  ApiClient({
    required SessionStore sessionStore,
    String baseUrl = AppConfig.apiBaseUrl,
    bool isRelease = kReleaseMode,
    HttpClientAdapter? httpClientAdapter,
    SessionExpiredCallback? onSessionExpired,
    SessionExpirationDispatcher? expirationDispatcher,
  }) : baseUri = ensureTrailingSlashUri(
         AppConfig.validateApiBaseUrl(url: baseUrl, isRelease: isRelease),
       ) {
    final dio = Dio(
      BaseOptions(
        baseUrl: baseUri.toString(),
        connectTimeout: connectTimeout,
        receiveTimeout: receiveTimeout,
        headers: const <String, Object>{
          Headers.acceptHeader: Headers.jsonContentType,
        },
        contentType: Headers.jsonContentType,
        responseType: ResponseType.json,
        followRedirects: false,
      ),
    );

    if (httpClientAdapter != null) {
      dio.httpClientAdapter = httpClientAdapter;
    }

    dio.interceptors.add(
      AuthInterceptor(
        sessionStore: sessionStore,
        configuredBaseUri: baseUri,
        onSessionExpired: (notice) async {
          if (onSessionExpired != null) {
            await onSessionExpired(notice);
          }
          if (expirationDispatcher != null) {
            await expirationDispatcher.notify(notice);
          }
        },
      ),
    );

    _dio = dio;
  }

  static const Duration connectTimeout = Duration(seconds: 15);
  static const Duration receiveTimeout = Duration(seconds: 30);

  final Uri baseUri;
  late final Dio _dio;

  BaseOptions get options => _dio.options;

  Future<Response<T>> get<T>(
    String path, {
    Map<String, dynamic>? queryParameters,
    Options? options,
    CancelToken? cancelToken,
  }) {
    final safePath = _normalizeRelativeEndpointPath(path);
    return _guardRequest(
      () => _dio.get<T>(
        safePath,
        queryParameters: queryParameters,
        options: options,
        cancelToken: cancelToken,
      ),
    );
  }

  Future<Response<T>> post<T>(
    String path, {
    Object? data,
    Map<String, dynamic>? queryParameters,
    Options? options,
    CancelToken? cancelToken,
  }) {
    final safePath = _normalizeRelativeEndpointPath(path);
    return _guardRequest(
      () => _dio.post<T>(
        safePath,
        data: data,
        queryParameters: queryParameters,
        options: options,
        cancelToken: cancelToken,
      ),
    );
  }

  Future<Response<T>> patch<T>(
    String path, {
    Object? data,
    Map<String, dynamic>? queryParameters,
    Options? options,
    CancelToken? cancelToken,
  }) {
    final safePath = _normalizeRelativeEndpointPath(path);
    return _guardRequest(
      () => _dio.patch<T>(
        safePath,
        data: data,
        queryParameters: queryParameters,
        options: options,
        cancelToken: cancelToken,
      ),
    );
  }

  Future<Response<T>> delete<T>(
    String path, {
    Object? data,
    Map<String, dynamic>? queryParameters,
    Options? options,
    CancelToken? cancelToken,
  }) {
    final safePath = _normalizeRelativeEndpointPath(path);
    return _guardRequest(
      () => _dio.delete<T>(
        safePath,
        data: data,
        queryParameters: queryParameters,
        options: options,
        cancelToken: cancelToken,
      ),
    );
  }

  /// Loads a paginated `/api/v1/` endpoint by relative [path] and optional
  /// 1-based [page] number while preserving [queryParameters].
  Future<PagedResponse<T>> getPage<T>(
    String path, {
    required T Function(Map<String, dynamic> item) itemFromJson,
    int? page,
    Map<String, dynamic>? queryParameters,
    CancelToken? cancelToken,
  }) async {
    if (page != null && page < 1) {
      throw ApiException(
        statusCode: null,
        code: ApiException.invalidPaginationUrlCode,
        message: ApiException.invalidPaginationUrlMessage,
      );
    }

    final mergedQuery = <String, dynamic>{...?queryParameters, 'page': ?page};

    final response = await get<Object?>(
      path,
      queryParameters: mergedQuery.isEmpty ? null : mergedQuery,
      cancelToken: cancelToken,
    );
    return PagedResponse<T>.fromJson(response.data, itemFromJson);
  }

  /// Loads the next (or previous) page from a server-provided pagination URL
  /// after verifying its origin and API path match [baseUri].
  Future<PagedResponse<T>> getPageFromUrl<T>(
    String paginationUrl, {
    required T Function(Map<String, dynamic> item) itemFromJson,
    CancelToken? cancelToken,
  }) async {
    final validatedUri = tryValidatePaginationUri(
      paginationUrl,
      configuredBaseUri: baseUri,
    );
    if (validatedUri == null) {
      throw ApiException(
        statusCode: null,
        code: ApiException.invalidPaginationUrlCode,
        message: ApiException.invalidPaginationUrlMessage,
      );
    }

    final response = await _guardRequest(
      () => _dio.getUri<Object?>(validatedUri, cancelToken: cancelToken),
    );
    return PagedResponse<T>.fromJson(response.data, itemFromJson);
  }

  void close({bool force = false}) {
    _dio.close(force: force);
  }

  String _normalizeRelativeEndpointPath(String rawPath) {
    final trimmed = rawPath.trim();
    if (trimmed.isEmpty || trimmed.startsWith('//')) {
      throw ApiException(
        statusCode: null,
        code: ApiException.unknownErrorCode,
        message: ApiException.unknownErrorMessage,
      );
    }

    final parsed = Uri.tryParse(trimmed);
    if (parsed == null || parsed.userInfo.isNotEmpty) {
      throw ApiException(
        statusCode: null,
        code: ApiException.unknownErrorCode,
        message: ApiException.unknownErrorMessage,
      );
    }

    if (parsed.hasScheme || parsed.hasAuthority) {
      if (!isSameHttpOrigin(baseUri, parsed)) {
        throw ApiException(
          statusCode: null,
          code: ApiException.unknownErrorCode,
          message: ApiException.unknownErrorMessage,
        );
      }
      return parsed.toString();
    }

    return trimmed.startsWith('/') ? trimmed.substring(1) : trimmed;
  }

  Future<Response<T>> _guardRequest<T>(
    Future<Response<T>> Function() send,
  ) async {
    try {
      return await send();
    } on ApiException {
      rethrow;
    } on DioException catch (error) {
      throw ApiException.fromDioException(error);
    } on Object {
      throw ApiException(
        statusCode: null,
        code: ApiException.unknownErrorCode,
        message: ApiException.unknownErrorMessage,
      );
    }
  }
}

final sessionExpirationDispatcherProvider =
    Provider<SessionExpirationDispatcher>((ref) {
      final dispatcher = SessionExpirationDispatcher();
      ref.onDispose(dispatcher.dispose);
      return dispatcher;
    });

final apiClientProvider = Provider<ApiClient>((ref) {
  final client = ApiClient(
    sessionStore: ref.watch(sessionStorageProvider),
    expirationDispatcher: ref.watch(sessionExpirationDispatcherProvider),
  );
  ref.onDispose(client.close);
  return client;
});

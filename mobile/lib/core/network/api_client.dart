import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../features/auth/data/server_address_storage.dart';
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
    this._serverAddressStore,
    String baseUrl = AppConfig.apiBaseUrl,
    bool isRelease = kReleaseMode,
    bool? debugOverrideEnabled,
    HttpClientAdapter? httpClientAdapter,
    SessionExpiredCallback? onSessionExpired,
    SessionExpirationDispatcher? expirationDispatcher,
  }) : baseUri = ensureTrailingSlashUri(
         AppConfig.validateApiBaseUrl(url: baseUrl, isRelease: isRelease),
       ),
       _allowDebugOverride =
           kDebugMode && !isRelease && (debugOverrideEnabled ?? !isRelease) {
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

  /// Compile-time default base URI validated at startup.
  final Uri baseUri;
  final ServerAddressStore? _serverAddressStore;
  final bool _allowDebugOverride;
  late final Dio _dio;

  BaseOptions get options => _dio.options;

  Future<Uri> _resolveRequestBaseUri() async {
    if (!kDebugMode || !_allowDebugOverride) {
      return baseUri;
    }
    final store = _serverAddressStore;
    if (store == null) {
      return baseUri;
    }
    final rawOverride = await store.readOverride();
    final parsedOverride = AppConfig.tryParseDebugServerOverride(
      rawOverride,
      debugEnabled: _allowDebugOverride,
    );
    if (parsedOverride == null) {
      return baseUri;
    }
    return ensureTrailingSlashUri(parsedOverride);
  }

  Options _withActiveBaseUri(Options? options, Uri activeBaseUri) {
    final mergedExtra = <String, dynamic>{
      ...?options?.extra,
      AuthInterceptor.activeBaseUriExtraKey: activeBaseUri,
    };
    return (options ?? Options()).copyWith(extra: mergedExtra);
  }

  Future<Response<T>> get<T>(
    String path, {
    Map<String, dynamic>? queryParameters,
    Options? options,
    CancelToken? cancelToken,
  }) {
    return _guardRequest(() async {
      final activeBaseUri = await _resolveRequestBaseUri();
      final targetUri = _resolveEndpointUri(path, activeBaseUri);
      _dio.options.baseUrl = activeBaseUri.toString();
      return _dio.get<T>(
        targetUri.toString(),
        queryParameters: queryParameters,
        options: _withActiveBaseUri(options, activeBaseUri),
        cancelToken: cancelToken,
      );
    });
  }

  Future<Response<T>> post<T>(
    String path, {
    Object? data,
    Map<String, dynamic>? queryParameters,
    Options? options,
    CancelToken? cancelToken,
  }) {
    return _guardRequest(() async {
      final activeBaseUri = await _resolveRequestBaseUri();
      final targetUri = _resolveEndpointUri(path, activeBaseUri);
      _dio.options.baseUrl = activeBaseUri.toString();
      return _dio.post<T>(
        targetUri.toString(),
        data: data,
        queryParameters: queryParameters,
        options: _withActiveBaseUri(options, activeBaseUri),
        cancelToken: cancelToken,
      );
    });
  }

  Future<Response<T>> patch<T>(
    String path, {
    Object? data,
    Map<String, dynamic>? queryParameters,
    Options? options,
    CancelToken? cancelToken,
  }) {
    return _guardRequest(() async {
      final activeBaseUri = await _resolveRequestBaseUri();
      final targetUri = _resolveEndpointUri(path, activeBaseUri);
      _dio.options.baseUrl = activeBaseUri.toString();
      return _dio.patch<T>(
        targetUri.toString(),
        data: data,
        queryParameters: queryParameters,
        options: _withActiveBaseUri(options, activeBaseUri),
        cancelToken: cancelToken,
      );
    });
  }

  Future<Response<T>> delete<T>(
    String path, {
    Object? data,
    Map<String, dynamic>? queryParameters,
    Options? options,
    CancelToken? cancelToken,
  }) {
    return _guardRequest(() async {
      final activeBaseUri = await _resolveRequestBaseUri();
      final targetUri = _resolveEndpointUri(path, activeBaseUri);
      _dio.options.baseUrl = activeBaseUri.toString();
      return _dio.delete<T>(
        targetUri.toString(),
        data: data,
        queryParameters: queryParameters,
        options: _withActiveBaseUri(options, activeBaseUri),
        cancelToken: cancelToken,
      );
    });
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
  /// after verifying its origin and API path match the active base URI.
  Future<PagedResponse<T>> getPageFromUrl<T>(
    String paginationUrl, {
    required T Function(Map<String, dynamic> item) itemFromJson,
    CancelToken? cancelToken,
  }) async {
    final activeBaseUri = await _resolveRequestBaseUri();
    final validatedUri = tryValidatePaginationUri(
      paginationUrl,
      configuredBaseUri: activeBaseUri,
    );
    if (validatedUri == null) {
      throw ApiException(
        statusCode: null,
        code: ApiException.invalidPaginationUrlCode,
        message: ApiException.invalidPaginationUrlMessage,
      );
    }

    final response = await _guardRequest(() {
      _dio.options.baseUrl = activeBaseUri.toString();
      return _dio.getUri<Object?>(
        validatedUri,
        options: _withActiveBaseUri(null, activeBaseUri),
        cancelToken: cancelToken,
      );
    });
    return PagedResponse<T>.fromJson(response.data, itemFromJson);
  }

  void close({bool force = false}) {
    _dio.close(force: force);
  }

  Uri _resolveEndpointUri(String rawPath, Uri activeBaseUri) {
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
      if (!isSameHttpOrigin(activeBaseUri, parsed)) {
        throw ApiException(
          statusCode: null,
          code: ApiException.unknownErrorCode,
          message: ApiException.unknownErrorMessage,
        );
      }
      return parsed;
    }

    final relative = trimmed.startsWith('/') ? trimmed.substring(1) : trimmed;
    return activeBaseUri.resolve(relative);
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
  final debugEnabled = AppConfig.isDebugOverrideActive(
    debugEnabled: ref.watch(debugModeEnabledProvider),
  );
  final client = ApiClient(
    sessionStore: ref.watch(sessionStorageProvider),
    serverAddressStore: debugEnabled
        ? ref.watch(serverAddressStorageProvider)
        : null,
    debugOverrideEnabled: debugEnabled,
    expirationDispatcher: ref.watch(sessionExpirationDispatcherProvider),
  );
  ref.onDispose(client.close);
  return client;
});

/// Resolves the active runtime API base URL, honoring a valid debug
/// [ServerAddressStore] override when debug overrides are active and falling
/// back to [defaultBaseUrl] (`AppConfig.apiBaseUrl`) otherwise.
Future<String> resolveActiveApiBaseUrl({
  ServerAddressStore? serverAddressStore,
  bool debugEnabled = kDebugMode,
  String defaultBaseUrl = AppConfig.apiBaseUrl,
}) async {
  final debugAllowed = AppConfig.isDebugOverrideActive(
    debugEnabled: debugEnabled,
  );
  if (!debugAllowed || serverAddressStore == null) {
    return defaultBaseUrl;
  }
  final rawOverride = await serverAddressStore.readOverride();
  final parsedOverride = AppConfig.tryParseDebugServerOverride(
    rawOverride,
    debugEnabled: debugAllowed,
  );
  if (parsedOverride == null) {
    return defaultBaseUrl;
  }
  return parsedOverride.toString();
}

/// Active runtime API base URL provider kept in sync when the login screen
/// saves or resets a debug server address override.
final activeApiBaseUrlProvider = FutureProvider<String>((ref) async {
  final debugEnabled = AppConfig.isDebugOverrideActive(
    debugEnabled: ref.watch(debugModeEnabledProvider),
  );
  if (!debugEnabled) {
    return AppConfig.apiBaseUrl;
  }
  final store = ref.watch(serverAddressStorageProvider);
  return resolveActiveApiBaseUrl(
    serverAddressStore: store,
    debugEnabled: debugEnabled,
  );
});

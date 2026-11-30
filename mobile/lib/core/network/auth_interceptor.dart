import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';

import '../../features/auth/data/session_storage.dart';
import '../utils/url_utils.dart';
import 'api_exception.dart';

enum SessionExpirationReason { tokenExpired, authFailed, unauthorized }

@immutable
class SessionExpirationNotice {
  const SessionExpirationNotice({
    required this.reason,
    required this.code,
    required this.message,
    this.expiredToken,
  });

  final SessionExpirationReason reason;
  final String code;
  final String message;
  final String? expiredToken;
}

typedef SessionExpiredCallback = FutureOr<void> Function(
  SessionExpirationNotice notice,
);

/// Decoupled callback hub so `SessionController` (in M3) can subscribe to
/// session-expiration events without `ApiClient` depending on auth controllers.
class SessionExpirationDispatcher {
  SessionExpiredCallback? _listener;
  bool _disposed = false;

  void setListener(SessionExpiredCallback? listener) {
    if (_disposed) return;
    _listener = listener;
  }

  Future<void> notify(SessionExpirationNotice notice) async {
    if (_disposed) return;
    final listener = _listener;
    if (listener != null) {
      await listener(notice);
    }
  }

  void dispose() {
    _disposed = true;
    _listener = null;
  }
}

/// Attaches `Authorization: Token <key>` to same-origin non-login requests
/// and clears stored credentials before notifying the session callback on
/// non-login HTTP 401 responses (`token_expired`, `auth_failed`, or other 401).
class AuthInterceptor extends Interceptor {
  AuthInterceptor({
    required this._sessionStore,
    required Uri configuredBaseUri,
    this._onSessionExpired,
  }) : _configuredBaseUri = ensureTrailingSlashUri(configuredBaseUri);

  static const String activeBaseUriExtraKey = '_campusfix_active_base_uri';
  static const String _requestEpochExtraKey = '_campusfix_auth_epoch';
  static const String _sentTokenExtraKey = '_campusfix_sent_token';
  static const String _authorizationHeader = 'Authorization';

  final SessionStore _sessionStore;
  final Uri _configuredBaseUri;
  final SessionExpiredCallback? _onSessionExpired;

  int _clearEpoch = 0;
  bool _expirationNotified = false;
  bool _isNotifyingCallback = false;
  Future<void> _serialQueue = Future<void>.value();

  Uri _effectiveBaseUriFor(RequestOptions options) {
    final override = options.extra[activeBaseUriExtraKey];
    if (override is Uri) {
      return ensureTrailingSlashUri(override);
    }
    return _configuredBaseUri;
  }

  @override
  Future<void> onRequest(
    RequestOptions options,
    RequestInterceptorHandler handler,
  ) async {
    final requestUri = options.uri;
    final activeBaseUri = _effectiveBaseUriFor(options);

    // Never forward or attach Authorization headers to a different origin.
    if (!isSameHttpOrigin(activeBaseUri, requestUri)) {
      options.headers.remove(_authorizationHeader);
      options.extra.remove(_sentTokenExtraKey);
      handler.next(options);
      return;
    }

    // Do not attach stale tokens to the exact POST auth/login/ endpoint.
    if (_isExactLoginRequest(options, activeBaseUri)) {
      options.headers.remove(_authorizationHeader);
      options.extra.remove(_sentTokenExtraKey);
      handler.next(options);
      return;
    }

    final token = await _sessionStore.readToken();
    if (token != null && token.isNotEmpty) {
      if (_expirationNotified && !_isNotifyingCallback) {
        _expirationNotified = false;
      }
      options.headers[_authorizationHeader] = 'Token $token';
      options.extra[_sentTokenExtraKey] = token;
    } else {
      options.headers.remove(_authorizationHeader);
      options.extra.remove(_sentTokenExtraKey);
    }

    options.extra[_requestEpochExtraKey] = _clearEpoch;
    handler.next(options);
  }

  @override
  Future<void> onError(
    DioException err,
    ErrorInterceptorHandler handler,
  ) async {
    final activeBaseUri = _effectiveBaseUriFor(err.requestOptions);
    if (err.response?.statusCode != 401 ||
        _isExactLoginRequest(err.requestOptions, activeBaseUri) ||
        !isSameHttpOrigin(activeBaseUri, err.requestOptions.uri)) {
      handler.next(err);
      return;
    }

    final envelope = ApiException.tryParseErrorEnvelope(err.response?.data);
    final code = envelope?.code ?? ApiException.unknownErrorCode;
    final reason = _classifyReason(code);
    final requestEpoch = err.requestOptions.extra[_requestEpochExtraKey];
    final sentToken = err.requestOptions.extra[_sentTokenExtraKey] as String?;

    if (!_isNotifyingCallback && !_expirationNotified) {
      await _enqueueSerial(() async {
        if (_isNotifyingCallback || _expirationNotified) {
          return;
        }
        if (requestEpoch is int && requestEpoch < _clearEpoch) {
          return;
        }

        final currentStoredToken = await _sessionStore.readToken();
        if (sentToken != null) {
          // Stale 401 from an older session (or post-logout request): never
          // erase a newer session's token or fire a false expiration notice.
          if (currentStoredToken != sentToken) {
            return;
          }
        } else if (currentStoredToken != null) {
          // Request was sent unauthenticated before a new session was saved.
          return;
        }

        _clearEpoch += 1;
        _expirationNotified = true;

        // Clear stored credentials strictly before notifying the session callback.
        await _sessionStore.clear();

        final callback = _onSessionExpired;
        if (callback != null) {
          _isNotifyingCallback = true;
          try {
            await callback(
              SessionExpirationNotice(
                reason: reason,
                code: code,
                message: ApiException.sessionExpiredMessage,
                expiredToken: sentToken,
              ),
            );
          } on Object {
            // Never allow a listener error to break error propagation or stall requests.
          } finally {
            _isNotifyingCallback = false;
          }
        }
      });
    }

    final mapped = ApiException.fromDioException(
      err,
      isSessionExpired401: true,
    );
    handler.next(err.copyWith(error: mapped));
  }

  bool _isExactLoginRequest(RequestOptions options, Uri activeBaseUri) {
    if (options.method.toUpperCase() != 'POST') {
      return false;
    }
    final requestUri = options.uri;
    if (!isSameHttpOrigin(activeBaseUri, requestUri)) {
      return false;
    }
    final expectedLoginPath = _stripTrailingSlash(
      activeBaseUri.resolve('auth/login/').path,
    );
    return _stripTrailingSlash(requestUri.path) == expectedLoginPath;
  }

  static SessionExpirationReason _classifyReason(String code) {
    switch (code) {
      case ApiException.tokenExpiredCode:
        return SessionExpirationReason.tokenExpired;
      case ApiException.authFailedCode:
        return SessionExpirationReason.authFailed;
      default:
        return SessionExpirationReason.unauthorized;
    }
  }

  Future<void> _enqueueSerial(Future<void> Function() action) {
    final nextTask = _serialQueue.then((_) => action());
    _serialQueue = nextTask.catchError((Object _) {});
    return nextTask;
  }

  static String _stripTrailingSlash(String path) {
    if (path.length > 1 && path.endsWith('/')) {
      return path.substring(0, path.length - 1);
    }
    return path;
  }
}

import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/network/api_client.dart';
import '../../../../core/network/api_exception.dart';
import '../../../../core/network/auth_interceptor.dart';
import '../data/auth_repository.dart';
import '../data/session_storage.dart';
import '../domain/auth_user.dart';
import 'session_state.dart';

/// Coordinates startup session validation, login credential persistence,
/// M2 [SessionExpirationDispatcher] notifications, and logout cleanup.
class SessionController extends Notifier<SessionState> {
  bool _validationInFlight = false;
  bool _loginInFlight = false;
  bool _logoutInFlight = false;
  bool _disposed = false;
  int _sessionEpoch = 0;
  String? _activeSessionToken;

  SessionStore get _sessionStore => ref.read(sessionStorageProvider);
  AuthRepository get _authRepository => ref.read(authRepositoryProvider);

  @override
  SessionState build() {
    _disposed = false;
    _validationInFlight = false;
    _loginInFlight = false;
    _logoutInFlight = false;
    _activeSessionToken = null;
    final buildEpoch = ++_sessionEpoch;

    final dispatcher = ref.watch(sessionExpirationDispatcherProvider);
    dispatcher.setListener(_handleSessionExpired);
    ref.onDispose(() {
      _disposed = true;
      _validationInFlight = false;
      _loginInFlight = false;
      _logoutInFlight = false;
      _activeSessionToken = null;
      _sessionEpoch += 1;
      dispatcher.setListener(null);
    });

    unawaited(
      Future<void>.microtask(
        () => _validateStoredSession(expectedEpoch: buildEpoch),
      ),
    );

    return const SessionChecking();
  }

  /// Authenticates with [email] and [password], persists the returned token
  /// and `expires_at` via M2 [SessionStorage] **before** publishing an
  /// authenticated state, and throws an [ApiException] on failure.
  Future<void> login({required String email, required String password}) {
    final normalizedEmail = email.trim().toLowerCase();
    return _establishSession(
      () => _authRepository.login(email: normalizedEmail, password: password),
    );
  }

  /// Registers a new requester account, persists the returned token and
  /// `expires_at` before publishing the authenticated state, and throws an
  /// [ApiException] on failure.
  Future<void> register({
    required String firstName,
    required String lastName,
    required String email,
    required String password,
    required String confirmPassword,
  }) {
    final normalizedEmail = email.trim().toLowerCase();
    return _establishSession(
      () => _authRepository.register(
        firstName: firstName.trim(),
        lastName: lastName.trim(),
        email: normalizedEmail,
        password: password,
        confirmPassword: confirmPassword,
      ),
    );
  }

  Future<void> _establishSession(Future<LoginResult> Function() action) async {
    if (_logoutInFlight) {
      throw ApiException(
        statusCode: null,
        code: ApiException.unknownErrorCode,
        message: 'Sign-out is still in progress. Please try again.',
      );
    }

    _loginInFlight = true;
    final authEpoch = ++_sessionEpoch;

    try {
      final result = await action();

      if (_disposed || _logoutInFlight || authEpoch != _sessionEpoch) {
        return;
      }

      try {
        await _sessionStore.write(
          token: result.token,
          expiresAt: result.expiresAt,
        );
      } on Object {
        await _sessionStore.clear();
        throw ApiException(
          statusCode: null,
          code: ApiException.unknownErrorCode,
          message: 'Unable to save your session securely. Please try again.',
        );
      }

      if (_disposed || _logoutInFlight || authEpoch != _sessionEpoch) {
        await _sessionStore.clear();
        return;
      }

      _activeSessionToken = result.token;
      state = _stateForUser(result.user);
    } finally {
      _loginInFlight = false;
    }
  }

  /// Re-runs `/api/v1/auth/me/` validation after a recoverable startup failure.
  Future<void> retrySessionCheck() async {
    if (_validationInFlight || _loginInFlight || _logoutInFlight) {
      return;
    }
    final current = state;
    if (current is SessionCheckFailed) {
      state = SessionCheckFailed(message: current.message, isRetrying: true);
    } else {
      state = const SessionChecking();
    }
    await _validateStoredSession(expectedEpoch: _sessionEpoch);
  }

  /// Attempts `POST /api/v1/auth/logout/`, always clears local credentials,
  /// and transitions to [SessionUnauthenticated].
  Future<void> logout() async {
    if (_logoutInFlight) {
      return;
    }
    _logoutInFlight = true;
    _activeSessionToken = null;
    _sessionEpoch += 1;

    final current = state;
    if (current is SessionAuthenticated) {
      state = SessionAuthenticated(user: current.user, loggingOut: true);
    } else if (current is SessionUnknownRole) {
      state = SessionUnknownRole(user: current.user, loggingOut: true);
    } else if (current is SessionCheckFailed) {
      state = SessionCheckFailed(
        message: current.message,
        isRetrying: current.isRetrying,
        loggingOut: true,
      );
    }

    try {
      final token = await _sessionStore.readToken();
      if (token != null) {
        await _authRepository.logout();
      }
    } on Object {
      // Local logout must still complete when the server is unreachable or errors.
    } finally {
      await _sessionStore.clear();
      _activeSessionToken = null;
      _logoutInFlight = false;
      if (!_disposed) {
        state = const SessionUnauthenticated();
      }
    }
  }

  /// Clears any non-sensitive info banner on the login screen once edited.
  void clearUnauthenticatedMessage() {
    final current = state;
    if (current is SessionUnauthenticated && current.infoMessage != null) {
      state = const SessionUnauthenticated();
    }
  }

  /// Applies an updated [AuthUser] returned by `PATCH /api/v1/auth/me/` while
  /// keeping the active session open.
  void updateAuthenticatedUser(AuthUser updatedUser) {
    if (_disposed || _logoutInFlight) {
      return;
    }
    final current = state;
    if (current is SessionAuthenticated && current.user.id == updatedUser.id) {
      state = _stateForUser(updatedUser);
    }
  }

  /// Persists the rotated token and `expires_at` returned by
  /// `POST /api/v1/auth/change-password/` without interrupting the session.
  Future<void> applyRotatedToken({
    required String token,
    required String expiresAt,
  }) async {
    if (_disposed || _logoutInFlight) {
      return;
    }
    await _sessionStore.write(token: token, expiresAt: expiresAt);
    if (_disposed || _logoutInFlight) {
      return;
    }
    _activeSessionToken = token;
  }

  Future<void> _validateStoredSession({required int expectedEpoch}) async {
    if (_validationInFlight ||
        _loginInFlight ||
        _logoutInFlight ||
        _disposed ||
        expectedEpoch != _sessionEpoch) {
      return;
    }
    _validationInFlight = true;
    final observedEpoch = expectedEpoch;
    String? candidateToken;

    try {
      final stored = await _sessionStore.read();
      if (_disposed || observedEpoch != _sessionEpoch) {
        return;
      }

      if (stored == null) {
        _activeSessionToken = null;
        state = const SessionUnauthenticated();
        return;
      }
      candidateToken = stored.token;

      final expired = await _sessionStore.isExpired();
      if (_disposed || observedEpoch != _sessionEpoch) {
        return;
      }

      if (expired) {
        if ((await _sessionStore.readToken()) == candidateToken) {
          if (_disposed || observedEpoch != _sessionEpoch) {
            return;
          }
          await _sessionStore.clear();
        }
        if (_disposed || observedEpoch != _sessionEpoch) {
          return;
        }
        _activeSessionToken = null;
        state = const SessionUnauthenticated(
          infoMessage: ApiException.sessionExpiredMessage,
        );
        return;
      }

      final user = await _authRepository.fetchCurrentUser();
      if (_disposed || observedEpoch != _sessionEpoch) {
        return;
      }
      _activeSessionToken = candidateToken;
      state = _stateForUser(user);
    } on ApiException catch (error) {
      if (_disposed || observedEpoch != _sessionEpoch) {
        return;
      }
      if (error.statusCode == 401) {
        final currentToken = await _sessionStore.readToken();
        if (_disposed || observedEpoch != _sessionEpoch) {
          return;
        }
        if (currentToken != null &&
            (candidateToken == null || currentToken == candidateToken)) {
          await _sessionStore.clear();
        }
        if (_disposed || observedEpoch != _sessionEpoch) {
          return;
        }
        _activeSessionToken = null;
        const target = SessionUnauthenticated(
          infoMessage: ApiException.sessionExpiredMessage,
        );
        if (state != target) {
          state = target;
        }
        return;
      }

      // Temporary network or server problem: preserve stored credentials!
      state = SessionCheckFailed(message: error.message);
    } on Object {
      if (_disposed || observedEpoch != _sessionEpoch) {
        return;
      }
      state = const SessionCheckFailed(
        message: ApiException.unknownErrorMessage,
      );
    } finally {
      _validationInFlight = false;
    }
  }

  Future<void> _handleSessionExpired(SessionExpirationNotice notice) async {
    if (_disposed || _logoutInFlight) {
      return;
    }

    final expiredToken = notice.expiredToken;
    if (expiredToken != null &&
        _activeSessionToken != null &&
        _activeSessionToken != expiredToken) {
      // Stale expiration callback for a superseded session; ignore.
      return;
    }

    final observedEpochBeforeRead = _sessionEpoch;
    final currentStoredToken = await _sessionStore.readToken();
    if (_disposed ||
        _logoutInFlight ||
        observedEpochBeforeRead != _sessionEpoch) {
      return;
    }

    if (expiredToken != null &&
        currentStoredToken != null &&
        currentStoredToken != expiredToken) {
      // A newer session token is already stored; never clobber it.
      return;
    }

    if (_loginInFlight) {
      // Do not cancel an in-flight login request due to an earlier request's 401.
      return;
    }

    final clearEpoch = ++_sessionEpoch;
    if (currentStoredToken != null &&
        (expiredToken == null || currentStoredToken == expiredToken)) {
      await _sessionStore.clear();
      if (_disposed || _logoutInFlight || clearEpoch != _sessionEpoch) {
        return;
      }
    }

    _activeSessionToken = null;
    final nextState = SessionUnauthenticated(infoMessage: notice.message);
    if (state != nextState) {
      state = nextState;
    }
  }

  static SessionState _stateForUser(AuthUser user) {
    if (!user.hasRecognizedRole) {
      return SessionUnknownRole(user: user);
    }
    return SessionAuthenticated(user: user);
  }
}

final sessionControllerProvider =
    NotifierProvider<SessionController, SessionState>(SessionController.new);

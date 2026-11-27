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
  bool _initialValidationStarted = false;
  bool _validationInFlight = false;
  bool _logoutInFlight = false;
  bool _disposed = false;
  int _sessionEpoch = 0;

  SessionStore get _sessionStore => ref.read(sessionStorageProvider);
  AuthRepository get _authRepository => ref.read(authRepositoryProvider);

  @override
  SessionState build() {
    _disposed = false;
    final dispatcher = ref.watch(sessionExpirationDispatcherProvider);
    dispatcher.setListener(_handleSessionExpired);
    ref.onDispose(() {
      _disposed = true;
      dispatcher.setListener(null);
    });

    if (!_initialValidationStarted) {
      _initialValidationStarted = true;
      unawaited(Future<void>.microtask(_validateStoredSession));
    }

    return const SessionChecking();
  }

  /// Authenticates with [email] and [password], persists the returned token
  /// and `expires_at` via M2 [SessionStorage] **before** publishing an
  /// authenticated state, and throws an [ApiException] on failure.
  Future<void> login({required String email, required String password}) async {
    final normalizedEmail = email.trim().toLowerCase();
    final result = await _authRepository.login(
      email: normalizedEmail,
      password: password,
    );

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

    if (_disposed) return;
    _sessionEpoch += 1;
    state = _stateForUser(result.user);
  }

  /// Re-runs `/api/v1/auth/me/` validation after a recoverable startup failure.
  Future<void> retrySessionCheck() async {
    if (_validationInFlight || _logoutInFlight) {
      return;
    }
    final current = state;
    if (current is SessionCheckFailed) {
      state = SessionCheckFailed(message: current.message, isRetrying: true);
    } else {
      state = const SessionChecking();
    }
    await _validateStoredSession();
  }

  /// Attempts `POST /api/v1/auth/logout/`, always clears local credentials,
  /// and transitions to [SessionUnauthenticated].
  Future<void> logout() async {
    if (_logoutInFlight) {
      return;
    }
    _logoutInFlight = true;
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

  Future<void> _validateStoredSession() async {
    if (_validationInFlight || _logoutInFlight || _disposed) {
      return;
    }
    _validationInFlight = true;
    final observedEpoch = _sessionEpoch;

    try {
      final stored = await _sessionStore.read();
      if (_disposed || observedEpoch != _sessionEpoch) {
        return;
      }

      if (stored == null) {
        state = const SessionUnauthenticated();
        return;
      }

      final expired = await _sessionStore.isExpired();
      if (_disposed || observedEpoch != _sessionEpoch) {
        return;
      }

      if (expired) {
        await _sessionStore.clear();
        if (_disposed || observedEpoch != _sessionEpoch) {
          return;
        }
        state = const SessionUnauthenticated(
          infoMessage: ApiException.sessionExpiredMessage,
        );
        return;
      }

      final user = await _authRepository.fetchCurrentUser();
      if (_disposed || observedEpoch != _sessionEpoch) {
        return;
      }
      state = _stateForUser(user);
    } on ApiException catch (error) {
      if (_disposed || observedEpoch != _sessionEpoch) {
        return;
      }
      if (error.statusCode == 401) {
        // Ensure credentials are cleared even when using a test fake repository
        // without Dio's AuthInterceptor, while avoiding duplicate transitions.
        if ((await _sessionStore.readToken()) != null) {
          await _sessionStore.clear();
        }
        if (_disposed) return;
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

    _sessionEpoch += 1;

    if ((await _sessionStore.readToken()) != null) {
      await _sessionStore.clear();
    }
    if (_disposed) return;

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

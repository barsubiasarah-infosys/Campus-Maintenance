import 'package:flutter/foundation.dart';

import '../domain/auth_user.dart';

/// Exhaustive authentication and session lifecycle states.
@immutable
sealed class SessionState {
  const SessionState();

  bool get isLoggingOut => false;
}

/// Initial stored-session validation or manual retry is in progress.
final class SessionChecking extends SessionState {
  const SessionChecking();
}

/// No active authenticated session exists.
final class SessionUnauthenticated extends SessionState {
  const SessionUnauthenticated({this.infoMessage});

  final String? infoMessage;

  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        (other is SessionUnauthenticated && other.infoMessage == infoMessage);
  }

  @override
  int get hashCode => infoMessage.hashCode;
}

/// User is authenticated with a recognized role (`requester`, `technician`, or `admin`).
final class SessionAuthenticated extends SessionState {
  const SessionAuthenticated({required this.user, this.loggingOut = false});

  final AuthUser user;
  final bool loggingOut;

  @override
  bool get isLoggingOut => loggingOut;

  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        (other is SessionAuthenticated &&
            other.user == user &&
            other.loggingOut == loggingOut);
  }

  @override
  int get hashCode => Object.hash(user, loggingOut);
}

/// User authenticated with an unrecognized server role; routed to an explicit
/// access-denied screen rather than defaulting to `RequesterShell`.
final class SessionUnknownRole extends SessionState {
  const SessionUnknownRole({required this.user, this.loggingOut = false});

  final AuthUser user;
  final bool loggingOut;

  @override
  bool get isLoggingOut => loggingOut;

  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        (other is SessionUnknownRole &&
            other.user == user &&
            other.loggingOut == loggingOut);
  }

  @override
  int get hashCode => Object.hash(user, loggingOut);
}

/// Startup `/auth/me/` failed due to a temporary network or server issue while
/// valid stored credentials remain intact for retry.
final class SessionCheckFailed extends SessionState {
  const SessionCheckFailed({
    required this.message,
    this.isRetrying = false,
    this.loggingOut = false,
  });

  final String message;
  final bool isRetrying;
  final bool loggingOut;

  @override
  bool get isLoggingOut => loggingOut;

  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        (other is SessionCheckFailed &&
            other.message == message &&
            other.isRetrying == isRetrying &&
            other.loggingOut == loggingOut);
  }

  @override
  int get hashCode => Object.hash(message, isRetrying, loggingOut);
}

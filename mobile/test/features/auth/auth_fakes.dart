import 'package:campusfix/features/auth/data/auth_repository.dart';
import 'package:campusfix/features/auth/data/session_storage.dart';
import 'package:campusfix/features/auth/domain/auth_user.dart';

const String kValidFutureExpiry = '2099-12-31T23:59:59+08:00';
const String kExpiredPastExpiry = '2020-01-01T00:00:00Z';

AuthUser buildTestUser({
  int id = 4,
  String email = 'requester1@campusfix.test',
  String firstName = 'Andrea',
  String lastName = 'Cruz',
  String role = 'requester',
  String phone = '09171000004',
  String department = 'College of Science',
}) {
  return AuthUser(
    id: id,
    email: email,
    firstName: firstName,
    lastName: lastName,
    role: UserRole.fromWire(role),
    rawRole: role,
    phone: phone,
    department: department,
  );
}

class RecordedLoginCall {
  const RecordedLoginCall({required this.email, required this.password});

  final String email;
  final String password;
}

class FakeAuthRepository implements AuthRepository {
  FakeAuthRepository({this._onLogin, this._onFetchCurrentUser, this._onLogout});

  Future<LoginResult> Function(String email, String password)? _onLogin;
  Future<AuthUser> Function()? _onFetchCurrentUser;
  Future<void> Function()? _onLogout;

  final List<RecordedLoginCall> loginCalls = <RecordedLoginCall>[];
  int fetchCurrentUserCalls = 0;
  int logoutCalls = 0;

  set onLogin(
    Future<LoginResult> Function(String email, String password)? handler,
  ) {
    _onLogin = handler;
  }

  set onFetchCurrentUser(Future<AuthUser> Function()? handler) {
    _onFetchCurrentUser = handler;
  }

  set onLogout(Future<void> Function()? handler) {
    _onLogout = handler;
  }

  @override
  Future<LoginResult> login({required String email, required String password}) {
    final normalized = email.trim().toLowerCase();
    loginCalls.add(RecordedLoginCall(email: normalized, password: password));
    final handler = _onLogin;
    if (handler == null) {
      throw UnimplementedError('FakeAuthRepository.onLogin was not configured');
    }
    return handler(normalized, password);
  }

  @override
  Future<AuthUser> fetchCurrentUser() {
    fetchCurrentUserCalls += 1;
    final handler = _onFetchCurrentUser;
    if (handler == null) {
      throw UnimplementedError(
        'FakeAuthRepository.onFetchCurrentUser was not configured',
      );
    }
    return handler();
  }

  @override
  Future<void> logout() async {
    logoutCalls += 1;
    final handler = _onLogout;
    if (handler != null) {
      await handler();
    }
  }
}

/// Wraps a [SessionStore] and simulates secure-storage write failures while
/// allowing inspection of every key/value written.
class InspectableSessionStore implements SessionStore {
  InspectableSessionStore({SessionStore? delegate, this.throwOnWrite = false})
    : _delegate = delegate ?? SessionStorage.inMemory();

  final SessionStore _delegate;
  bool throwOnWrite;
  int writeCount = 0;
  int clearCount = 0;
  final List<String> writtenValues = <String>[];

  @override
  Future<StoredSession?> read() => _delegate.read();

  @override
  Future<String?> readToken() => _delegate.readToken();

  @override
  Future<String?> readExpiresAt() => _delegate.readExpiresAt();

  @override
  Future<void> write({required String token, required String expiresAt}) async {
    writeCount += 1;
    if (throwOnWrite) {
      throw StateError('Simulated secure storage failure');
    }
    writtenValues
      ..add(token)
      ..add(expiresAt);
    await _delegate.write(token: token, expiresAt: expiresAt);
  }

  @override
  Future<void> clear() async {
    clearCount += 1;
    await _delegate.clear();
  }

  @override
  Future<bool> isExpired({DateTime? now}) => _delegate.isExpired(now: now);
}

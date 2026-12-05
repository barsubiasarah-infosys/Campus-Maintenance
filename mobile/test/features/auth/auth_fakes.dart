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

class RecordedRegisterCall {
  const RecordedRegisterCall({
    required this.firstName,
    required this.lastName,
    required this.email,
    required this.password,
    required this.confirmPassword,
  });

  final String firstName;
  final String lastName;
  final String email;
  final String password;
  final String confirmPassword;
}

class FakeAuthRepository implements AuthRepository {
  FakeAuthRepository({
    this.onLogin,
    this.onRegister,
    this.onFetchCurrentUser,
    this.onLogout,
    this.onUpdateCurrentUser,
    this.onChangePassword,
  });

  Future<LoginResult> Function(String email, String password)? onLogin;
  Future<LoginResult> Function({
    required String firstName,
    required String lastName,
    required String email,
    required String password,
    required String confirmPassword,
  })?
  onRegister;
  Future<AuthUser> Function()? onFetchCurrentUser;
  Future<void> Function()? onLogout;
  Future<AuthUser> Function({
    required String firstName,
    required String lastName,
    required String phone,
    required String department,
  })?
  onUpdateCurrentUser;
  Future<PasswordChangeResult> Function({
    required String oldPassword,
    required String newPassword,
    required String confirmPassword,
  })?
  onChangePassword;

  final List<RecordedLoginCall> loginCalls = <RecordedLoginCall>[];
  final List<RecordedRegisterCall> registerCalls = <RecordedRegisterCall>[];
  final List<
    ({String firstName, String lastName, String phone, String department})
  >
  updateProfileCalls =
      <
        ({String firstName, String lastName, String phone, String department})
      >[];
  final List<
    ({String oldPassword, String newPassword, String confirmPassword})
  >
  changePasswordCalls =
      <({String oldPassword, String newPassword, String confirmPassword})>[];
  int fetchCurrentUserCalls = 0;
  int logoutCalls = 0;

  @override
  Future<LoginResult> login({required String email, required String password}) {
    final normalized = email.trim().toLowerCase();
    loginCalls.add(RecordedLoginCall(email: normalized, password: password));
    final handler = onLogin;
    if (handler == null) {
      throw UnimplementedError('FakeAuthRepository.onLogin was not configured');
    }
    return handler(normalized, password);
  }

  @override
  Future<LoginResult> register({
    required String firstName,
    required String lastName,
    required String email,
    required String password,
    required String confirmPassword,
  }) {
    final trimmedFirstName = firstName.trim();
    final trimmedLastName = lastName.trim();
    final normalizedEmail = email.trim().toLowerCase();
    registerCalls.add(
      RecordedRegisterCall(
        firstName: trimmedFirstName,
        lastName: trimmedLastName,
        email: normalizedEmail,
        password: password,
        confirmPassword: confirmPassword,
      ),
    );
    final handler = onRegister;
    if (handler == null) {
      throw UnimplementedError(
        'FakeAuthRepository.onRegister was not configured',
      );
    }
    return handler(
      firstName: trimmedFirstName,
      lastName: trimmedLastName,
      email: normalizedEmail,
      password: password,
      confirmPassword: confirmPassword,
    );
  }

  @override
  Future<AuthUser> fetchCurrentUser() {
    fetchCurrentUserCalls += 1;
    final handler = onFetchCurrentUser;
    if (handler == null) {
      throw UnimplementedError(
        'FakeAuthRepository.onFetchCurrentUser was not configured',
      );
    }
    return handler();
  }

  @override
  Future<AuthUser> updateCurrentUser({
    required String firstName,
    required String lastName,
    required String phone,
    required String department,
  }) {
    updateProfileCalls.add((
      firstName: firstName,
      lastName: lastName,
      phone: phone,
      department: department,
    ));
    final handler = onUpdateCurrentUser;
    if (handler == null) {
      throw UnimplementedError(
        'FakeAuthRepository.onUpdateCurrentUser was not configured',
      );
    }
    return handler(
      firstName: firstName,
      lastName: lastName,
      phone: phone,
      department: department,
    );
  }

  @override
  Future<PasswordChangeResult> changePassword({
    required String oldPassword,
    required String newPassword,
    required String confirmPassword,
  }) {
    changePasswordCalls.add((
      oldPassword: oldPassword,
      newPassword: newPassword,
      confirmPassword: confirmPassword,
    ));
    final handler = onChangePassword;
    if (handler == null) {
      throw UnimplementedError(
        'FakeAuthRepository.onChangePassword was not configured',
      );
    }
    return handler(
      oldPassword: oldPassword,
      newPassword: newPassword,
      confirmPassword: confirmPassword,
    );
  }

  @override
  Future<void> logout() async {
    logoutCalls += 1;
    final handler = onLogout;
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

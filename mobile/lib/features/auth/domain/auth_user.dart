import 'package:flutter/foundation.dart';

import '../../../../core/network/api_exception.dart';
import '../../../../core/utils/date_time_utils.dart';

/// Recognized application roles from `openapi.yaml` (`RoleEnum`), plus an
/// explicit [unknown] sentinel so unrecognized server roles never default to
/// [requester].
enum UserRole {
  requester('requester'),
  technician('technician'),
  admin('admin'),
  unknown('unknown');

  const UserRole(this.wireValue);

  final String wireValue;

  bool get isRecognized => this != UserRole.unknown;

  static UserRole fromWire(String raw) {
    switch (raw.trim()) {
      case 'requester':
        return UserRole.requester;
      case 'technician':
        return UserRole.technician;
      case 'admin':
        return UserRole.admin;
      default:
        return UserRole.unknown;
    }
  }
}

/// Typed representation of `UserMe` from `docs/api/openapi.yaml`.
@immutable
class AuthUser {
  const AuthUser({
    required this.id,
    required this.email,
    required this.firstName,
    required this.lastName,
    required this.role,
    required this.rawRole,
    this.phone = '',
    this.department = '',
  });

  factory AuthUser.fromJson(Object? rawJson) {
    final map = _requireStringKeyMap(rawJson);

    final id = map['id'];
    final email = map['email'];
    final firstName = map['first_name'];
    final lastName = map['last_name'];
    final rawRole = map['role'];
    final phone = map['phone'];
    final department = map['department'];

    if (id is! int ||
        email is! String ||
        email.trim().isEmpty ||
        firstName is! String ||
        lastName is! String ||
        rawRole is! String ||
        rawRole.trim().isEmpty) {
      throw _invalidPayloadException();
    }

    if (phone != null && phone is! String) {
      throw _invalidPayloadException();
    }
    if (department != null && department is! String) {
      throw _invalidPayloadException();
    }

    final normalizedRole = rawRole.trim();
    return AuthUser(
      id: id,
      email: email.trim(),
      firstName: firstName.trim(),
      lastName: lastName.trim(),
      role: UserRole.fromWire(normalizedRole),
      rawRole: normalizedRole,
      phone: (phone as String?)?.trim() ?? '',
      department: (department as String?)?.trim() ?? '',
    );
  }

  final int id;
  final String email;
  final String firstName;
  final String lastName;
  final UserRole role;
  final String rawRole;
  final String phone;
  final String department;

  bool get hasRecognizedRole => role.isRecognized;

  String get fullName {
    final combined = '$firstName $lastName'.trim();
    return combined.isEmpty ? email : combined;
  }

  String get roleLabel {
    switch (role) {
      case UserRole.requester:
        return 'Requester';
      case UserRole.technician:
        return 'Technician';
      case UserRole.admin:
        return 'Administrator';
      case UserRole.unknown:
        return rawRole;
    }
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is AuthUser &&
        other.id == id &&
        other.email == email &&
        other.firstName == firstName &&
        other.lastName == lastName &&
        other.role == role &&
        other.rawRole == rawRole &&
        other.phone == phone &&
        other.department == department;
  }

  @override
  int get hashCode => Object.hash(
    id,
    email,
    firstName,
    lastName,
    role,
    rawRole,
    phone,
    department,
  );
}

/// Typed representation of `LoginResponse` from `docs/api/openapi.yaml`.
@immutable
class LoginResult {
  const LoginResult({
    required this.token,
    required this.expiresAt,
    required this.user,
  });

  factory LoginResult.fromJson(Object? rawJson) {
    final map = _requireStringKeyMap(rawJson);

    final rawToken = map['token'];
    final rawExpiresAt = map['expires_at'];
    if (rawToken is! String || rawExpiresAt is! String) {
      throw _invalidPayloadException();
    }

    final token = rawToken.trim();
    final expiresAt = rawExpiresAt.trim();
    if (token.isEmpty || parseTimezoneAwareIso8601Utc(expiresAt) == null) {
      throw _invalidPayloadException();
    }

    final user = AuthUser.fromJson(map['user']);
    return LoginResult(token: token, expiresAt: expiresAt, user: user);
  }

  final String token;
  final String expiresAt;
  final AuthUser user;
}

/// Typed representation of `TokenResponse` returned by
/// `POST /api/v1/auth/change-password/` in `docs/api/openapi.yaml`.
@immutable
class PasswordChangeResult {
  const PasswordChangeResult({required this.token, required this.expiresAt});

  factory PasswordChangeResult.fromJson(Object? rawJson) {
    final map = _requireStringKeyMap(rawJson);
    final rawToken = map['token'];
    final rawExpiresAt = map['expires_at'];
    if (rawToken is! String || rawExpiresAt is! String) {
      throw _invalidPayloadException();
    }

    final token = rawToken.trim();
    final expiresAt = rawExpiresAt.trim();
    if (token.isEmpty || parseTimezoneAwareIso8601Utc(expiresAt) == null) {
      throw _invalidPayloadException();
    }
    return PasswordChangeResult(token: token, expiresAt: expiresAt);
  }

  final String token;
  final String expiresAt;
}

Map<String, dynamic> _requireStringKeyMap(Object? raw) {
  if (raw is Map<String, dynamic>) {
    return raw;
  }
  if (raw is Map) {
    final converted = <String, dynamic>{};
    for (final entry in raw.entries) {
      if (entry.key is! String) {
        throw _invalidPayloadException();
      }
      converted[entry.key as String] = entry.value;
    }
    return converted;
  }
  throw _invalidPayloadException();
}

ApiException _invalidPayloadException() {
  return ApiException(
    statusCode: null,
    code: ApiException.unknownErrorCode,
    message: ApiException.unknownErrorMessage,
  );
}

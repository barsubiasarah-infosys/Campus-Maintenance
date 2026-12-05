import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/network/api_client.dart';
import '../domain/auth_user.dart';

/// Contract for authentication and current-user profile operations backed by
/// `/api/v1/auth/`.
abstract interface class AuthRepository {
  Future<LoginResult> login({required String email, required String password});

  /// Self-registers a new requester account (`POST /api/v1/auth/register/`).
  Future<LoginResult> register({
    required String firstName,
    required String lastName,
    required String email,
    required String password,
    required String confirmPassword,
  });

  Future<AuthUser> fetchCurrentUser();

  /// Updates writable current-user profile fields (`PATCH /api/v1/auth/me/`).
  ///
  /// `email` and `role` are read-only on the server and are never sent.
  Future<AuthUser> updateCurrentUser({
    required String firstName,
    required String lastName,
    required String phone,
    required String department,
  });

  /// Rotates the current user's password and token
  /// (`POST /api/v1/auth/change-password/`).
  Future<PasswordChangeResult> changePassword({
    required String oldPassword,
    required String newPassword,
    required String confirmPassword,
  });

  Future<void> logout();
}

/// Production [AuthRepository] using the shared M2 [ApiClient].
class ApiAuthRepository implements AuthRepository {
  const ApiAuthRepository({required this.apiClient});

  final ApiClient apiClient;

  @override
  Future<LoginResult> login({
    required String email,
    required String password,
  }) async {
    final normalizedEmail = email.trim().toLowerCase();
    final response = await apiClient.post<Object?>(
      'auth/login/',
      data: <String, String>{'email': normalizedEmail, 'password': password},
    );
    return LoginResult.fromJson(response.data);
  }

  @override
  Future<LoginResult> register({
    required String firstName,
    required String lastName,
    required String email,
    required String password,
    required String confirmPassword,
  }) async {
    final normalizedEmail = email.trim().toLowerCase();
    final response = await apiClient.post<Object?>(
      'auth/register/',
      data: <String, String>{
        'first_name': firstName.trim(),
        'last_name': lastName.trim(),
        'email': normalizedEmail,
        'password': password,
        'confirm_password': confirmPassword,
      },
    );
    return LoginResult.fromJson(response.data);
  }

  @override
  Future<AuthUser> fetchCurrentUser() async {
    final response = await apiClient.get<Object?>('auth/me/');
    return AuthUser.fromJson(response.data);
  }

  @override
  Future<AuthUser> updateCurrentUser({
    required String firstName,
    required String lastName,
    required String phone,
    required String department,
  }) async {
    final response = await apiClient.patch<Object?>(
      'auth/me/',
      data: <String, String>{
        'first_name': firstName.trim(),
        'last_name': lastName.trim(),
        'phone': phone.trim(),
        'department': department.trim(),
      },
    );
    return AuthUser.fromJson(response.data);
  }

  @override
  Future<PasswordChangeResult> changePassword({
    required String oldPassword,
    required String newPassword,
    required String confirmPassword,
  }) async {
    final response = await apiClient.post<Object?>(
      'auth/change-password/',
      data: <String, String>{
        'old_password': oldPassword,
        'new_password': newPassword,
        'confirm_password': confirmPassword,
      },
    );
    return PasswordChangeResult.fromJson(response.data);
  }

  @override
  Future<void> logout() async {
    await apiClient.post<Object?>('auth/logout/');
  }
}

final authRepositoryProvider = Provider<AuthRepository>((ref) {
  return ApiAuthRepository(apiClient: ref.watch(apiClientProvider));
});

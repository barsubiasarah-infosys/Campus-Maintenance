import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/network/api_client.dart';
import '../domain/auth_user.dart';

/// Contract for authentication API operations backed by `/api/v1/auth/`.
abstract interface class AuthRepository {
  Future<LoginResult> login({required String email, required String password});

  Future<AuthUser> fetchCurrentUser();

  Future<void> logout();
}

/// Production [AuthRepository] using the shared M2 [ApiClient].
class ApiAuthRepository implements AuthRepository {
  const ApiAuthRepository({required this._apiClient});

  final ApiClient _apiClient;

  @override
  Future<LoginResult> login({
    required String email,
    required String password,
  }) async {
    final normalizedEmail = email.trim().toLowerCase();
    final response = await _apiClient.post<Object?>(
      'auth/login/',
      data: <String, String>{'email': normalizedEmail, 'password': password},
    );
    return LoginResult.fromJson(response.data);
  }

  @override
  Future<AuthUser> fetchCurrentUser() async {
    final response = await _apiClient.get<Object?>('auth/me/');
    return AuthUser.fromJson(response.data);
  }

  @override
  Future<void> logout() async {
    await _apiClient.post<Object?>('auth/logout/');
  }
}

final authRepositoryProvider = Provider<AuthRepository>((ref) {
  return ApiAuthRepository(apiClient: ref.watch(apiClientProvider));
});

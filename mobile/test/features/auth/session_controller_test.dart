import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:campusfix/core/network/api_client.dart';
import 'package:campusfix/core/network/api_exception.dart';
import 'package:campusfix/core/network/auth_interceptor.dart';
import 'package:campusfix/features/auth/application/session_controller.dart';
import 'package:campusfix/features/auth/application/session_state.dart';
import 'package:campusfix/features/auth/data/auth_repository.dart';
import 'package:campusfix/features/auth/data/session_storage.dart';
import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'auth_fakes.dart';

class _StubAdapter implements HttpClientAdapter {
  _StubAdapter(this._handler);

  final Future<ResponseBody> Function(RequestOptions options) _handler;
  final List<RequestOptions> requests = <RequestOptions>[];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requests.add(options);
    return _handler(options);
  }

  @override
  void close({bool force = false}) {}
}

Future<void> _pumpMicrotasks() async {
  await Future<void>.delayed(Duration.zero);
  await Future<void>.delayed(Duration.zero);
}

void main() {
  group('ApiAuthRepository OpenAPI contract', () {
    test(
      'uses M2 ApiClient for POST auth/login/, GET auth/me/, POST auth/logout/',
      () async {
        final storage = SessionStorage.inMemory();
        final adapter = _StubAdapter((options) async {
          if (options.method == 'POST' &&
              options.uri.path == '/api/v1/auth/login/') {
            return ResponseBody.fromString(
              jsonEncode(<String, Object?>{
                'token': 'tok_live_contract',
                'expires_at': kValidFutureExpiry,
                'user': <String, Object?>{
                  'id': 4,
                  'email': 'requester1@campusfix.test',
                  'first_name': 'Andrea',
                  'last_name': 'Cruz',
                  'role': 'requester',
                  'phone': '09171000004',
                  'department': 'College of Science',
                },
              }),
              200,
              headers: <String, List<String>>{
                Headers.contentTypeHeader: <String>[Headers.jsonContentType],
              },
            );
          }
          if (options.method == 'GET' &&
              options.uri.path == '/api/v1/auth/me/') {
            return ResponseBody.fromString(
              jsonEncode(<String, Object?>{
                'id': 4,
                'email': 'requester1@campusfix.test',
                'first_name': 'Andrea',
                'last_name': 'Cruz',
                'role': 'requester',
                'phone': '09171000004',
                'department': 'College of Science',
              }),
              200,
              headers: <String, List<String>>{
                Headers.contentTypeHeader: <String>[Headers.jsonContentType],
              },
            );
          }
          if (options.method == 'POST' &&
              options.uri.path == '/api/v1/auth/logout/') {
            return ResponseBody.fromString('', 204);
          }
          throw StateError(
            'Unexpected request ${options.method} ${options.uri}',
          );
        });

        final apiClient = ApiClient(
          sessionStore: storage,
          baseUrl: 'http://localhost:8000/api/v1',
          isRelease: false,
          httpClientAdapter: adapter,
        );
        addTearDown(apiClient.close);

        final repo = ApiAuthRepository(apiClient: apiClient);

        final loginResult = await repo.login(
          email: '  Requester1@CampusFix.TEST ',
          password: 'demo-password',
        );
        expect(loginResult.token, 'tok_live_contract');
        expect(adapter.requests.first.data, <String, String>{
          'email': 'requester1@campusfix.test',
          'password': 'demo-password',
        });

        await storage.write(
          token: loginResult.token,
          expiresAt: loginResult.expiresAt,
        );

        final me = await repo.fetchCurrentUser();
        expect(me.email, 'requester1@campusfix.test');
        expect(
          adapter.requests[1].headers['Authorization'],
          'Token tok_live_contract',
        );

        await repo.logout();
        expect(adapter.requests[2].uri.path, '/api/v1/auth/logout/');
      },
    );
  });

  group('SessionController startup reliability', () {
    test(
      'transitions to SessionUnauthenticated when no stored credentials exist',
      () async {
        final storage = SessionStorage.inMemory();
        final repo = FakeAuthRepository();
        final container = ProviderContainer(
          overrides: [
            sessionStorageProvider.overrideWithValue(storage),
            authRepositoryProvider.overrideWithValue(repo),
          ],
        );
        addTearDown(container.dispose);

        expect(
          container.read(sessionControllerProvider),
          isA<SessionChecking>(),
        );
        await _pumpMicrotasks();

        expect(
          container.read(sessionControllerProvider),
          const SessionUnauthenticated(),
        );
        expect(repo.fetchCurrentUserCalls, 0);
      },
    );

    test(
      'clears expired stored credentials and transitions to unauthenticated',
      () async {
        final storage = SessionStorage.inMemory(
          initialValues: const <String, String>{
            SessionStorage.tokenKey: 'expired_tok',
            SessionStorage.expiresAtKey: kExpiredPastExpiry,
          },
        );
        final repo = FakeAuthRepository();
        final container = ProviderContainer(
          overrides: [
            sessionStorageProvider.overrideWithValue(storage),
            authRepositoryProvider.overrideWithValue(repo),
          ],
        );
        addTearDown(container.dispose);

        container.read(sessionControllerProvider);
        await _pumpMicrotasks();

        expect(await storage.readToken(), isNull);
        expect(
          container.read(sessionControllerProvider),
          const SessionUnauthenticated(
            infoMessage: ApiException.sessionExpiredMessage,
          ),
        );
        expect(repo.fetchCurrentUserCalls, 0);
      },
    );

    test(
      'clears malformed stored expiry and never treats it as valid',
      () async {
        final storage = SessionStorage.inMemory(
          initialValues: const <String, String>{
            SessionStorage.tokenKey: 'tok_bad_expiry',
            SessionStorage.expiresAtKey: 'not-an-iso-timestamp',
          },
        );
        final repo = FakeAuthRepository();
        final container = ProviderContainer(
          overrides: [
            sessionStorageProvider.overrideWithValue(storage),
            authRepositoryProvider.overrideWithValue(repo),
          ],
        );
        addTearDown(container.dispose);

        container.read(sessionControllerProvider);
        await _pumpMicrotasks();

        expect(await storage.readToken(), isNull);
        expect(
          container.read(sessionControllerProvider),
          isA<SessionUnauthenticated>(),
        );
        expect(repo.fetchCurrentUserCalls, 0);
      },
    );

    test(
      'calls /auth/me/ exactly once when valid stored credentials exist',
      () async {
        final storage = SessionStorage.inMemory(
          initialValues: const <String, String>{
            SessionStorage.tokenKey: 'valid_tok',
            SessionStorage.expiresAtKey: kValidFutureExpiry,
          },
        );
        final expectedUser = buildTestUser();
        final repo = FakeAuthRepository(
          onFetchCurrentUser: () async => expectedUser,
        );
        final container = ProviderContainer(
          overrides: [
            sessionStorageProvider.overrideWithValue(storage),
            authRepositoryProvider.overrideWithValue(repo),
          ],
        );
        addTearDown(container.dispose);

        // Read multiple times while startup check runs; must only issue 1 request.
        container.read(sessionControllerProvider);
        container.read(sessionControllerProvider);
        await _pumpMicrotasks();

        expect(repo.fetchCurrentUserCalls, 1);
        expect(
          container.read(sessionControllerProvider),
          SessionAuthenticated(user: expectedUser),
        );
      },
    );

    test('clears session and transitions to unauthenticated on 401 during /auth/me/', () async {
      final storage = SessionStorage.inMemory(
        initialValues: const <String, String>{
          SessionStorage.tokenKey: 'revoked_tok',
          SessionStorage.expiresAtKey: kValidFutureExpiry,
        },
      );
      final repo = FakeAuthRepository(
        onFetchCurrentUser: () async {
          throw ApiException(
            statusCode: 401,
            code: ApiException.tokenExpiredCode,
            message: ApiException.sessionExpiredMessage,
          );
        },
      );
      final container = ProviderContainer(
        overrides: [
          sessionStorageProvider.overrideWithValue(storage),
          authRepositoryProvider.overrideWithValue(repo),
        ],
      );
      addTearDown(container.dispose);

      container.read(sessionControllerProvider);
      await _pumpMicrotasks();

      expect(await storage.readToken(), isNull);
      expect(
        container.read(sessionControllerProvider),
        const SessionUnauthenticated(
          infoMessage: ApiException.sessionExpiredMessage,
        ),
      );
    });

    test('preserves valid stored credentials on temporary network failure and recovers on retry', () async {
      final storage = SessionStorage.inMemory(
        initialValues: const <String, String>{
          SessionStorage.tokenKey: 'preserved_tok',
          SessionStorage.expiresAtKey: kValidFutureExpiry,
        },
      );
      var shouldFailNetwork = true;
      final expectedUser = buildTestUser(role: 'technician');
      final repo = FakeAuthRepository(
        onFetchCurrentUser: () async {
          if (shouldFailNetwork) {
            throw ApiException(
              statusCode: null,
              code: ApiException.networkErrorCode,
              message: ApiException.networkErrorMessage,
            );
          }
          return expectedUser;
        },
      );

      final container = ProviderContainer(
        overrides: [
          sessionStorageProvider.overrideWithValue(storage),
          authRepositoryProvider.overrideWithValue(repo),
        ],
      );
      addTearDown(container.dispose);

      container.read(sessionControllerProvider);
      await _pumpMicrotasks();

      // Stored credentials MUST remain intact!
      expect(await storage.readToken(), 'preserved_tok');
      expect(await storage.readExpiresAt(), kValidFutureExpiry);
      expect(
        container.read(sessionControllerProvider),
        const SessionCheckFailed(message: ApiException.networkErrorMessage),
      );

      // Retry now succeeds and transitions to SessionAuthenticated.
      shouldFailNetwork = false;
      await container
          .read(sessionControllerProvider.notifier)
          .retrySessionCheck();

      expect(repo.fetchCurrentUserCalls, 2);
      expect(
        container.read(sessionControllerProvider),
        SessionAuthenticated(user: expectedUser),
      );
    });
  });

  group('SessionExpirationDispatcher integration and Logout reliability', () {
    test('connects to M2 SessionExpirationDispatcher without duplicate state transitions', () async {
      final storage = SessionStorage.inMemory(
        initialValues: const <String, String>{
          SessionStorage.tokenKey: 'active_tok',
          SessionStorage.expiresAtKey: kValidFutureExpiry,
        },
      );
      final dispatcher = SessionExpirationDispatcher();
      final repo = FakeAuthRepository(
        onFetchCurrentUser: () async => buildTestUser(),
      );

      final recordedStates = <SessionState>[];
      final container = ProviderContainer(
        overrides: [
          sessionStorageProvider.overrideWithValue(storage),
          sessionExpirationDispatcherProvider.overrideWithValue(dispatcher),
          authRepositoryProvider.overrideWithValue(repo),
        ],
      );
      addTearDown(container.dispose);

      container.listen<SessionState>(
        sessionControllerProvider,
        (_, next) => recordedStates.add(next),
        fireImmediately: true,
      );
      await _pumpMicrotasks();

      expect(
        container.read(sessionControllerProvider),
        isA<SessionAuthenticated>(),
      );

      const notice = SessionExpirationNotice(
        reason: SessionExpirationReason.tokenExpired,
        code: ApiException.tokenExpiredCode,
        message: ApiException.sessionExpiredMessage,
      );

      // Clear before callback (matching M2 AuthInterceptor), then fire twice.
      await storage.clear();
      await dispatcher.notify(notice);
      await dispatcher.notify(notice);

      expect(await storage.readToken(), isNull);
      expect(
        container.read(sessionControllerProvider),
        const SessionUnauthenticated(
          infoMessage: ApiException.sessionExpiredMessage,
        ),
      );

      final unauthTransitions = recordedStates
          .whereType<SessionUnauthenticated>()
          .toList();
      expect(unauthTransitions, hasLength(1));
    });

    test('logout clears local credentials on both success and server failure, preventing duplicates', () async {
      final storage = InspectableSessionStore(
        delegate: SessionStorage.inMemory(
          initialValues: const <String, String>{
            SessionStorage.tokenKey: 'tok_logout',
            SessionStorage.expiresAtKey: kValidFutureExpiry,
          },
        ),
      );
      final logoutCompleter = Completer<void>();
      final repo = FakeAuthRepository(
        onFetchCurrentUser: () async => buildTestUser(),
        onLogout: () => logoutCompleter.future,
      );

      final container = ProviderContainer(
        overrides: [
          sessionStorageProvider.overrideWithValue(storage),
          authRepositoryProvider.overrideWithValue(repo),
        ],
      );
      addTearDown(container.dispose);

      container.read(sessionControllerProvider);
      await _pumpMicrotasks();
      expect(
        container.read(sessionControllerProvider),
        isA<SessionAuthenticated>(),
      );

      final notifier = container.read(sessionControllerProvider.notifier);

      // Fire two concurrent logout calls; second must be ignored.
      final firstLogout = notifier.logout();
      final secondLogout = notifier.logout();
      await _pumpMicrotasks();

      expect(repo.logoutCalls, 1);

      // Simulate server unreachable during logout!
      logoutCompleter.completeError(
        ApiException(
          statusCode: null,
          code: ApiException.networkErrorCode,
          message: ApiException.networkErrorMessage,
        ),
      );
      await Future.wait(<Future<void>>[firstLogout, secondLogout]);

      expect(await storage.readToken(), isNull);
      expect(
        container.read(sessionControllerProvider),
        const SessionUnauthenticated(),
      );
    });
  });
}

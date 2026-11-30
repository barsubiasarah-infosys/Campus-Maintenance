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
import 'package:campusfix/features/auth/domain/auth_user.dart';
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

    test('uses M2 ApiClient for POST auth/register/', () async {
      final storage = SessionStorage.inMemory();
      final adapter = _StubAdapter((options) async {
        if (options.method == 'POST' &&
            options.uri.path == '/api/v1/auth/register/') {
          return ResponseBody.fromString(
            jsonEncode(<String, Object?>{
              'token': 'tok_register_contract',
              'expires_at': kValidFutureExpiry,
              'user': <String, Object?>{
                'id': 15,
                'email': 'elena.ramos@campusfix.test',
                'first_name': 'Elena',
                'last_name': 'Ramos',
                'role': 'requester',
                'phone': '',
                'department': '',
              },
            }),
            201,
            headers: <String, List<String>>{
              Headers.contentTypeHeader: <String>[Headers.jsonContentType],
            },
          );
        }
        throw StateError('Unexpected request ${options.method} ${options.uri}');
      });

      final apiClient = ApiClient(
        sessionStore: storage,
        baseUrl: 'http://localhost:8000/api/v1',
        isRelease: false,
        httpClientAdapter: adapter,
      );
      addTearDown(apiClient.close);

      final repo = ApiAuthRepository(apiClient: apiClient);
      final result = await repo.register(
        firstName: '  Elena ',
        lastName: ' Ramos ',
        email: '  Elena.Ramos@CampusFix.Test ',
        password: 'StrongPass#9042!',
        confirmPassword: 'StrongPass#9042!',
      );

      expect(result.token, 'tok_register_contract');
      expect(result.user.role, UserRole.requester);
      expect(result.user.email, 'elena.ramos@campusfix.test');
      expect(adapter.requests.single.data, <String, String>{
        'first_name': 'Elena',
        'last_name': 'Ramos',
        'email': 'elena.ramos@campusfix.test',
        'password': 'StrongPass#9042!',
        'confirm_password': 'StrongPass#9042!',
      });
    });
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

  group('Post-M3 audit race and lifecycle regressions', () {
    test('full-stack stale 401 from User A after logout and User B login never invalidates User B', () async {
      final storage = SessionStorage.inMemory(
        initialValues: const <String, String>{
          SessionStorage.tokenKey: 'token_user_a',
          SessionStorage.expiresAtKey: kValidFutureExpiry,
        },
      );
      final dispatcher = SessionExpirationDispatcher();
      final slowDispatched = Completer<void>();
      final slowRequestCompleter = Completer<ResponseBody>();

      final adapter = _StubAdapter((options) async {
        final path = options.uri.path;
        if (options.method == 'GET' && path == '/api/v1/auth/me/') {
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
        if (options.method == 'GET' && path == '/api/v1/requests/slow/') {
          if (!slowDispatched.isCompleted) {
            slowDispatched.complete();
          }
          return slowRequestCompleter.future;
        }
        if (options.method == 'POST' && path == '/api/v1/auth/logout/') {
          return ResponseBody.fromString('', 204);
        }
        if (options.method == 'POST' && path == '/api/v1/auth/login/') {
          return ResponseBody.fromString(
            jsonEncode(<String, Object?>{
              'token': 'token_user_b',
              'expires_at': kValidFutureExpiry,
              'user': <String, Object?>{
                'id': 2,
                'email': 'tech1@campusfix.test',
                'first_name': 'Marco',
                'last_name': 'Santos',
                'role': 'technician',
                'phone': '09171000002',
                'department': 'Maintenance',
              },
            }),
            200,
            headers: <String, List<String>>{
              Headers.contentTypeHeader: <String>[Headers.jsonContentType],
            },
          );
        }
        throw StateError('Unexpected ${options.method} $path');
      });

      final apiClient = ApiClient(
        sessionStore: storage,
        baseUrl: 'http://localhost:8000/api/v1',
        isRelease: false,
        httpClientAdapter: adapter,
        expirationDispatcher: dispatcher,
      );
      addTearDown(apiClient.close);

      final container = ProviderContainer(
        overrides: [
          sessionStorageProvider.overrideWithValue(storage),
          sessionExpirationDispatcherProvider.overrideWithValue(dispatcher),
          apiClientProvider.overrideWithValue(apiClient),
        ],
      );
      addTearDown(container.dispose);

      final initialAuthReady = Completer<void>();
      final sub = container.listen<SessionState>(sessionControllerProvider, (
        _,
        next,
      ) {
        if (next is SessionAuthenticated && !initialAuthReady.isCompleted) {
          initialAuthReady.complete();
        }
      }, fireImmediately: true);
      addTearDown(sub.close);

      await initialAuthReady.future;
      expect(
        container.read(sessionControllerProvider),
        isA<SessionAuthenticated>(),
      );

      // 1. User A fires a slow authenticated request with token_user_a.
      final slowCall = apiClient
          .get<Object?>('requests/slow/')
          .then<Object?>((_) => null, onError: (Object e) => e);
      await slowDispatched.future;
      expect(
        adapter.requests.last.headers['Authorization'],
        'Token token_user_a',
      );

      // 2. User A signs out cleanly, then User B signs in.
      final notifier = container.read(sessionControllerProvider.notifier);
      await notifier.logout();
      await notifier.login(
        email: 'tech1@campusfix.test',
        password: 'demo-password',
      );

      final stateAfterUserBLogin = container.read(sessionControllerProvider);
      expect(stateAfterUserBLogin, isA<SessionAuthenticated>());
      expect(
        (stateAfterUserBLogin as SessionAuthenticated).user.email,
        'tech1@campusfix.test',
      );
      expect(await storage.readToken(), 'token_user_b');

      // 3. User A's pre-logout slow request now returns 401 token_expired.
      slowRequestCompleter.complete(
        ResponseBody.fromString(
          jsonEncode(<String, Object?>{
            'error': <String, Object?>{
              'code': 'token_expired',
              'message': 'Token has expired.',
              'details': const <String, Object?>{},
            },
          }),
          401,
          headers: <String, List<String>>{
            Headers.contentTypeHeader: <String>[Headers.jsonContentType],
          },
        ),
      );
      final slowError = await slowCall;
      await _pumpMicrotasks();

      expect(slowError, isA<ApiException>());
      // User B MUST remain authenticated with token_user_b intact!
      expect(await storage.readToken(), 'token_user_b');
      final survivingState = container.read(sessionControllerProvider);
      expect(survivingState, isA<SessionAuthenticated>());
      expect(
        (survivingState as SessionAuthenticated).user.email,
        'tech1@campusfix.test',
      );
    });

    test('concurrent logout cancels an in-flight login without persisting credentials or authenticating', () async {
      final storage = SessionStorage.inMemory();
      final loginCompleter = Completer<void>();
      final repo = FakeAuthRepository(
        onLogin: (email, password) async {
          await loginCompleter.future;
          return LoginResult(
            token: 'tok_should_not_persist',
            expiresAt: kValidFutureExpiry,
            user: buildTestUser(),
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

      final notifier = container.read(sessionControllerProvider.notifier);
      final inFlightLogin = notifier.login(
        email: 'requester1@campusfix.test',
        password: 'password123',
      );
      await _pumpMicrotasks();

      // Logout executes before the in-flight login resolves.
      await notifier.logout();

      loginCompleter.complete();
      await inFlightLogin;

      expect(await storage.readToken(), isNull);
      expect(
        container.read(sessionControllerProvider),
        const SessionUnauthenticated(),
      );
    });

    test('stale startup 401 resolving after a fresh login does not overwrite the new session', () async {
      final storage = SessionStorage.inMemory(
        initialValues: const <String, String>{
          SessionStorage.tokenKey: 'stale_startup_tok',
          SessionStorage.expiresAtKey: kValidFutureExpiry,
        },
      );
      final startupMeCompleter = Completer<void>();
      final freshUser = buildTestUser(
        id: 2,
        email: 'tech1@campusfix.test',
        role: 'technician',
      );

      final repo = FakeAuthRepository(
        onFetchCurrentUser: () async {
          await startupMeCompleter.future;
          throw ApiException(
            statusCode: 401,
            code: ApiException.tokenExpiredCode,
            message: ApiException.sessionExpiredMessage,
          );
        },
        onLogin: (email, password) async => LoginResult(
          token: 'fresh_login_tok',
          expiresAt: kValidFutureExpiry,
          user: freshUser,
        ),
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

      // New login completes before the stale startup /auth/me/ rejects with 401.
      await container
          .read(sessionControllerProvider.notifier)
          .login(email: 'tech1@campusfix.test', password: 'secret');
      expect(await storage.readToken(), 'fresh_login_tok');

      startupMeCompleter.complete();
      await _pumpMicrotasks();

      expect(await storage.readToken(), 'fresh_login_tok');
      expect(
        container.read(sessionControllerProvider),
        SessionAuthenticated(user: freshUser),
      );
    });

    test('invalidating sessionControllerProvider re-validates session instead of hanging in SessionChecking', () async {
      final storage = SessionStorage.inMemory(
        initialValues: const <String, String>{
          SessionStorage.tokenKey: 'tok_rebuild',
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

      container.read(sessionControllerProvider);
      await _pumpMicrotasks();
      expect(repo.fetchCurrentUserCalls, 1);
      expect(
        container.read(sessionControllerProvider),
        SessionAuthenticated(user: expectedUser),
      );

      // Invalidate provider; preserved Notifier must re-run validation cleanly.
      container.invalidate(sessionControllerProvider);
      expect(container.read(sessionControllerProvider), isA<SessionChecking>());
      await _pumpMicrotasks();

      expect(repo.fetchCurrentUserCalls, 2);
      expect(
        container.read(sessionControllerProvider),
        SessionAuthenticated(user: expectedUser),
      );
    });

    test('register persists token before publishing SessionAuthenticated and clears on storage error', () async {
      final store = InspectableSessionStore();
      final newUser = buildTestUser(
        id: 25,
        email: 'elena.ramos@campusfix.test',
        firstName: 'Elena',
        lastName: 'Ramos',
        role: 'requester',
      );
      final repo = FakeAuthRepository(
        onRegister:
            ({
              required firstName,
              required lastName,
              required email,
              required password,
              required confirmPassword,
            }) async => LoginResult(
              token: 'tok_registered_session',
              expiresAt: kValidFutureExpiry,
              user: newUser,
            ),
      );

      final container = ProviderContainer(
        overrides: [
          sessionStorageProvider.overrideWithValue(store),
          authRepositoryProvider.overrideWithValue(repo),
        ],
      );
      addTearDown(container.dispose);

      container.read(sessionControllerProvider);
      await _pumpMicrotasks();
      expect(
        container.read(sessionControllerProvider),
        const SessionUnauthenticated(),
      );

      // Storage write failure must prevent SessionAuthenticated.
      store.throwOnWrite = true;
      await expectLater(
        container
            .read(sessionControllerProvider.notifier)
            .register(
              firstName: 'Elena',
              lastName: 'Ramos',
              email: 'elena.ramos@campusfix.test',
              password: 'StrongPass#9042!',
              confirmPassword: 'StrongPass#9042!',
            ),
        throwsA(isA<ApiException>()),
      );
      expect(
        container.read(sessionControllerProvider),
        const SessionUnauthenticated(),
      );

      // Successful registration writes token and signs user in cleanly.
      store.throwOnWrite = false;
      await container
          .read(sessionControllerProvider.notifier)
          .register(
            firstName: 'Elena',
            lastName: 'Ramos',
            email: 'elena.ramos@campusfix.test',
            password: 'StrongPass#9042!',
            confirmPassword: 'StrongPass#9042!',
          );
      expect(await store.readToken(), 'tok_registered_session');
      expect(await store.readExpiresAt(), kValidFutureExpiry);
      expect(
        container.read(sessionControllerProvider),
        SessionAuthenticated(user: newUser),
      );
    });
  });
}

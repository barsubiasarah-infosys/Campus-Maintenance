import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:campusfix/core/network/api_client.dart';
import 'package:campusfix/core/network/api_exception.dart';
import 'package:campusfix/core/network/auth_interceptor.dart';
import 'package:campusfix/core/network/paged_response.dart';
import 'package:campusfix/features/auth/data/server_address_storage.dart';
import 'package:campusfix/features/auth/data/session_storage.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';

typedef AdapterHandler = Future<ResponseBody> Function(RequestOptions options);

class FakeHttpClientAdapter implements HttpClientAdapter {
  FakeHttpClientAdapter(this._handler);

  final AdapterHandler _handler;
  final List<RequestOptions> recordedRequests = <RequestOptions>[];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    recordedRequests.add(options);
    return _handler(options);
  }

  @override
  void close({bool force = false}) {}
}

ResponseBody jsonResponse(Object body, {int statusCode = 200}) {
  return ResponseBody.fromString(
    jsonEncode(body),
    statusCode,
    headers: <String, List<String>>{
      Headers.contentTypeHeader: <String>[Headers.jsonContentType],
    },
  );
}

class _TrackingSessionStore implements SessionStore {
  _TrackingSessionStore({required this._delegate, required this.events});

  final SessionStore _delegate;
  final List<String> events;

  @override
  Future<void> clear() async {
    events.add('clear');
    await _delegate.clear();
  }

  @override
  Future<bool> isExpired({DateTime? now}) => _delegate.isExpired(now: now);

  @override
  Future<StoredSession?> read() => _delegate.read();

  @override
  Future<String?> readExpiresAt() => _delegate.readExpiresAt();

  @override
  Future<String?> readToken() => _delegate.readToken();

  @override
  Future<void> write({required String token, required String expiresAt}) =>
      _delegate.write(token: token, expiresAt: expiresAt);
}

void main() {
  group('ApiClient configuration and Authorization header', () {
    test(
      'sets timeouts, JSON headers, and attaches Token header when present',
      () async {
        final storage = SessionStorage.inMemory();
        await storage.write(
          token: 'secret_tok_123',
          expiresAt: '2099-01-01T00:00:00Z',
        );

        final adapter = FakeHttpClientAdapter(
          (options) async => jsonResponse(<String, Object>{'ok': true}),
        );
        final client = ApiClient(
          sessionStore: storage,
          baseUrl: 'http://localhost:8000/api/v1',
          isRelease: false,
          httpClientAdapter: adapter,
        );
        addTearDown(client.close);

        expect(client.options.connectTimeout, const Duration(seconds: 15));
        expect(client.options.receiveTimeout, const Duration(seconds: 30));
        expect(
          client.options.headers[Headers.acceptHeader],
          'application/json',
        );
        expect(client.options.contentType, 'application/json');

        await client.get<Map<String, dynamic>>('requests/');

        expect(adapter.recordedRequests, hasLength(1));
        final sent = adapter.recordedRequests.single;
        expect(sent.uri.toString(), 'http://localhost:8000/api/v1/requests/');
        expect(sent.headers['Authorization'], 'Token secret_tok_123');
      },
    );

    test('never forwards Authorization header to a different origin', () async {
      final storage = SessionStorage.inMemory();
      await storage.write(
        token: 'secret_tok_123',
        expiresAt: '2099-01-01T00:00:00Z',
      );

      final adapter = FakeHttpClientAdapter(
        (options) async => jsonResponse(<String, Object>{'ok': true}),
      );
      final client = ApiClient(
        sessionStore: storage,
        baseUrl: 'http://localhost:8000/api/v1',
        isRelease: false,
        httpClientAdapter: adapter,
      );
      addTearDown(client.close);

      await expectLater(
        () => client.get<Object?>('https://evil.example.com/api/v1/requests/'),
        throwsA(isA<ApiException>()),
      );
      expect(adapter.recordedRequests, isEmpty);

      // Defense-in-depth check directly on AuthInterceptor if invoked with cross-origin URI.
      final dio = Dio(BaseOptions(baseUrl: 'http://localhost:8000/api/v1/'))
        ..httpClientAdapter = adapter
        ..interceptors.add(
          AuthInterceptor(
            sessionStore: storage,
            configuredBaseUri: Uri.parse('http://localhost:8000/api/v1/'),
          ),
        );
      addTearDown(dio.close);

      await dio.getUri<Object?>(
        Uri.parse('https://evil.example.com/public'),
        options: Options(
          headers: <String, Object>{'Authorization': 'Token leaked'},
        ),
      );
      expect(adapter.recordedRequests, hasLength(1));
      expect(
        adapter.recordedRequests.single.headers.containsKey('Authorization'),
        isFalse,
      );
    });
  });

  group('Error envelope, timeouts, and unparseable responses', () {
    test('maps standard API error envelope preserving status, code, message, details', () async {
      final adapter = FakeHttpClientAdapter(
        (options) async => jsonResponse(<String, Object>{
          'error': <String, Object>{
            'code': 'validation_error',
            'message': 'Invalid input.',
            'details': <String, Object>{
              'title': <String>['This field is required.'],
            },
          },
        }, statusCode: 400),
      );
      final client = ApiClient(
        sessionStore: SessionStorage.inMemory(),
        baseUrl: 'http://localhost:8000/api/v1',
        isRelease: false,
        httpClientAdapter: adapter,
      );
      addTearDown(client.close);

      await expectLater(
        () => client.post<Object?>('requests/', data: const <String, Object>{}),
        throwsA(
          isA<ApiException>()
              .having((e) => e.statusCode, 'statusCode', 400)
              .having((e) => e.code, 'code', 'validation_error')
              .having((e) => e.message, 'message', 'Invalid input.')
              .having((e) => e.details['title'], 'details.title', <String>[
                'This field is required.',
              ]),
        ),
      );
    });

    test(
      'maps connection error and all timeout types to network_error',
      () async {
        DioException buildFailure(
          DioExceptionType type,
          RequestOptions options,
        ) {
          switch (type) {
            case DioExceptionType.connectionTimeout:
              return DioException.connectionTimeout(
                timeout: const Duration(seconds: 15),
                requestOptions: options,
              );
            case DioExceptionType.sendTimeout:
              return DioException.sendTimeout(
                timeout: const Duration(seconds: 15),
                requestOptions: options,
              );
            case DioExceptionType.receiveTimeout:
              return DioException.receiveTimeout(
                timeout: const Duration(seconds: 30),
                requestOptions: options,
              );
            case DioExceptionType.transformTimeout:
              return DioException.transformTimeout(
                timeout: const Duration(seconds: 10),
                requestOptions: options,
              );
            case DioExceptionType.connectionError:
              return DioException.connectionError(
                requestOptions: options,
                reason: 'Connection refused',
              );
            default:
              throw StateError('Unexpected type $type');
          }
        }

        const networkTypes = <DioExceptionType>[
          DioExceptionType.connectionTimeout,
          DioExceptionType.sendTimeout,
          DioExceptionType.receiveTimeout,
          DioExceptionType.transformTimeout,
          DioExceptionType.connectionError,
        ];

        for (final type in networkTypes) {
          final adapter = FakeHttpClientAdapter((options) async {
            throw buildFailure(type, options);
          });
          final client = ApiClient(
            sessionStore: SessionStorage.inMemory(),
            baseUrl: 'http://localhost:8000/api/v1',
            isRelease: false,
            httpClientAdapter: adapter,
          );
          addTearDown(client.close);

          await expectLater(
            () => client.get<Object?>('buildings/'),
            throwsA(
              isA<ApiException>()
                  .having((e) => e.statusCode, 'statusCode', isNull)
                  .having((e) => e.code, 'code', 'network_error')
                  .having(
                    (e) => e.message,
                    'message',
                    "Can't reach the server. Check your connection.",
                  ),
            ),
            reason: 'Expected $type to map to network_error',
          );
        }
      },
    );

    test(
      'maps unparseable bodies to unknown_error without leaking raw content',
      () async {
        final adapter = FakeHttpClientAdapter(
          (options) async => ResponseBody.fromString(
            '<html><body>502 Bad Gateway - internal secret trace</body></html>',
            502,
            headers: <String, List<String>>{
              Headers.contentTypeHeader: <String>['text/html'],
            },
          ),
        );
        final client = ApiClient(
          sessionStore: SessionStorage.inMemory(),
          baseUrl: 'http://localhost:8000/api/v1',
          isRelease: false,
          httpClientAdapter: adapter,
        );
        addTearDown(client.close);

        try {
          await client.get<Object?>('requests/');
          fail('Expected ApiException');
        } on ApiException catch (error) {
          expect(error.statusCode, 502);
          expect(error.code, 'unknown_error');
          expect(error.message, 'Something went wrong. Please try again.');
          expect(error.toString(), isNot(contains('secret trace')));
        }
      },
    );
  });

  group('401 handling, login exclusion, and duplicate/recursion protection', () {
    test(
      'excludes exact POST auth/login/ from session clear and callback',
      () async {
        final storage = SessionStorage.inMemory();
        await storage.write(
          token: 'existing_token',
          expiresAt: '2099-01-01T00:00:00Z',
        );
        final notices = <SessionExpirationNotice>[];

        final adapter = FakeHttpClientAdapter(
          (options) async => jsonResponse(<String, Object>{
            'error': <String, Object>{
              'code': 'auth_failed',
              'message': 'Invalid email or password.',
              'details': const <String, Object>{},
            },
          }, statusCode: 401),
        );
        final client = ApiClient(
          sessionStore: storage,
          baseUrl: 'http://localhost:8000/api/v1',
          isRelease: false,
          httpClientAdapter: adapter,
          onSessionExpired: notices.add,
        );
        addTearDown(client.close);

        await expectLater(
          () => client.post<Object?>(
            'auth/login/',
            data: const <String, String>{
              'email': 'requester1@campusfix.test',
              'password': 'wrong',
            },
          ),
          throwsA(
            isA<ApiException>()
                .having((e) => e.statusCode, 'statusCode', 401)
                .having((e) => e.code, 'code', 'auth_failed')
                .having(
                  (e) => e.message,
                  'message',
                  'Invalid email or password.',
                ),
          ),
        );

        // Login request must not attach stale Authorization header, clear storage, or notify.
        expect(
          adapter.recordedRequests.single.headers.containsKey('Authorization'),
          isFalse,
        );
        expect(notices, isEmpty);
        expect(await storage.readToken(), 'existing_token');
      },
    );

    test(
      'does not exclude non-POST method on auth/login/ from 401 handling',
      () async {
        final storage = SessionStorage.inMemory();
        await storage.write(
          token: 'tok_get_login',
          expiresAt: '2099-01-01T00:00:00Z',
        );
        final notices = <SessionExpirationNotice>[];

        final adapter = FakeHttpClientAdapter(
          (options) async => jsonResponse(<String, Object>{
            'error': <String, Object>{
              'code': 'auth_failed',
              'message': 'Authentication credentials were not provided.',
              'details': const <String, Object>{},
            },
          }, statusCode: 401),
        );
        final client = ApiClient(
          sessionStore: storage,
          baseUrl: 'http://localhost:8000/api/v1',
          isRelease: false,
          httpClientAdapter: adapter,
          onSessionExpired: notices.add,
        );
        addTearDown(client.close);

        await expectLater(
          () => client.get<Object?>('auth/login/'),
          throwsA(
            isA<ApiException>()
                .having((e) => e.statusCode, 'statusCode', 401)
                .having(
                  (e) => e.message,
                  'message',
                  'Your session expired. Please sign in again.',
                ),
          ),
        );

        expect(await storage.readToken(), isNull);
        expect(notices, hasLength(1));
      },
    );

    test('clears credentials before callback for both token_expired and auth_failed', () async {
      for (final authCode in <String>['token_expired', 'auth_failed']) {
        final events = <String>[];
        final backingStore = SessionStorage.inMemory();
        await backingStore.write(
          token: 'tok_$authCode',
          expiresAt: '2099-01-01T00:00:00Z',
        );
        final trackedStore = _TrackingSessionStore(
          delegate: backingStore,
          events: events,
        );
        final notices = <SessionExpirationNotice>[];

        final adapter = FakeHttpClientAdapter(
          (options) async => jsonResponse(<String, Object>{
            'error': <String, Object>{
              'code': authCode,
              'message': 'Backend auth message.',
              'details': const <String, Object>{},
            },
          }, statusCode: 401),
        );
        final client = ApiClient(
          sessionStore: trackedStore,
          baseUrl: 'http://localhost:8000/api/v1',
          isRelease: false,
          httpClientAdapter: adapter,
          onSessionExpired: (notice) async {
            // Token must already be cleared before callback runs.
            expect(await backingStore.readToken(), isNull);
            events.add('callback:${notice.code}');
            notices.add(notice);
          },
        );
        addTearDown(client.close);

        await expectLater(
          () => client.get<Object?>('auth/me/'),
          throwsA(
            isA<ApiException>()
                .having((e) => e.statusCode, 'statusCode', 401)
                .having((e) => e.code, 'code', authCode)
                .having(
                  (e) => e.message,
                  'message',
                  'Your session expired. Please sign in again.',
                ),
          ),
        );

        expect(events, <String>['clear', 'callback:$authCode']);
        expect(notices, hasLength(1));
        expect(
          notices.single.reason,
          authCode == 'token_expired'
              ? SessionExpirationReason.tokenExpired
              : SessionExpirationReason.authFailed,
        );
      }
    });

    test(
      'suppresses duplicate 401 notifications and prevents recursive 401 loops',
      () async {
        final storage = SessionStorage.inMemory();
        await storage.write(
          token: 'tok_burst',
          expiresAt: '2099-01-01T00:00:00Z',
        );
        final notices = <SessionExpirationNotice>[];
        late ApiClient client;

        final adapter = FakeHttpClientAdapter(
          (options) async => jsonResponse(<String, Object>{
            'error': <String, Object>{
              'code': 'token_expired',
              'message': 'Token has expired.',
              'details': const <String, Object>{},
            },
          }, statusCode: 401),
        );

        client = ApiClient(
          sessionStore: storage,
          baseUrl: 'http://localhost:8000/api/v1',
          isRelease: false,
          httpClientAdapter: adapter,
          onSessionExpired: (notice) async {
            notices.add(notice);
            // Attempt a nested call that also 401s; must not trigger recursion.
            try {
              await client.post<Object?>('auth/logout/');
            } on ApiException {
              // Expected 401 on nested logout attempt.
            }
          },
        );
        addTearDown(client.close);

        // Fire 3 concurrent requests that all receive 401.
        final results = await Future.wait<Object?>(<Future<Object?>>[
          client
              .get<Object?>('auth/me/')
              .then<Object?>((_) => null, onError: (Object e) => e),
          client
              .get<Object?>('requests/')
              .then<Object?>((_) => null, onError: (Object e) => e),
          client
              .get<Object?>('notifications/unread-count/')
              .then<Object?>((_) => null, onError: (Object e) => e),
        ]);

        for (final err in results) {
          expect(err, isA<ApiException>());
          expect((err as ApiException).statusCode, 401);
          expect(err.message, 'Your session expired. Please sign in again.');
        }
        expect(notices, hasLength(1));

        // Another 401 while still logged out must not re-notify.
        await expectLater(
          () => client.get<Object?>('requests/'),
          throwsA(isA<ApiException>()),
        );
        expect(notices, hasLength(1));

        // Re-authenticating with a fresh session re-arms notification once.
        await storage.write(
          token: 'tok_burst',
          expiresAt: '2099-01-01T00:00:00Z',
        );
        await expectLater(
          () => client.get<Object?>('requests/'),
          throwsA(isA<ApiException>()),
        );
        expect(notices, hasLength(2));
      },
    );

    test('stale 401 from previous token or unauthenticated call never clears a newer token', () async {
      final storage = SessionStorage.inMemory();
      await storage.write(
        token: 'token_user_a',
        expiresAt: '2099-01-01T00:00:00Z',
      );

      final slowDispatched = Completer<void>();
      final slowRequestGate = Completer<ResponseBody>();
      final unauthDispatched = Completer<void>();
      final unauthRequestGate = Completer<ResponseBody>();
      final notices = <SessionExpirationNotice>[];

      final adapter = FakeHttpClientAdapter((options) {
        if (options.uri.path.endsWith('/slow/')) {
          if (!slowDispatched.isCompleted) {
            slowDispatched.complete();
          }
          return slowRequestGate.future;
        }
        if (options.uri.path.endsWith('/unauth-probe/')) {
          if (!unauthDispatched.isCompleted) {
            unauthDispatched.complete();
          }
          return unauthRequestGate.future;
        }
        return Future<ResponseBody>.value(
          jsonResponse(<String, Object>{'ok': true}),
        );
      });

      final client = ApiClient(
        sessionStore: storage,
        baseUrl: 'http://localhost:8000/api/v1',
        isRelease: false,
        httpClientAdapter: adapter,
        onSessionExpired: notices.add,
      );
      addTearDown(client.close);

      // 1. Start slow request carrying token_user_a and wait until dispatched.
      final slowFuture = client
          .get<Object?>('requests/slow/')
          .then<Object?>((_) => null, onError: (Object e) => e);
      await slowDispatched.future;
      expect(
        adapter.recordedRequests[0].headers['Authorization'],
        'Token token_user_a',
      );

      // 2. Clear session (normal logout) and start an unauthenticated probe.
      await storage.clear();
      final unauthFuture = client
          .get<Object?>('requests/unauth-probe/')
          .then<Object?>((_) => null, onError: (Object e) => e);
      await unauthDispatched.future;
      expect(
        adapter.recordedRequests[1].headers.containsKey('Authorization'),
        isFalse,
      );

      // 3. User B signs in and stores token_user_b before either old call completes.
      await storage.write(
        token: 'token_user_b',
        expiresAt: '2099-01-01T00:00:00Z',
      );

      // 4. Both older requests now resolve with HTTP 401.
      ResponseBody unauthorizedBody() => jsonResponse(<String, Object>{
        'error': <String, Object>{
          'code': 'token_expired',
          'message': 'Token has expired.',
          'details': const <String, Object>{},
        },
      }, statusCode: 401);

      slowRequestGate.complete(unauthorizedBody());
      unauthRequestGate.complete(unauthorizedBody());

      final slowResult = await slowFuture;
      final unauthResult = await unauthFuture;

      expect(slowResult, isA<ApiException>());
      expect(unauthResult, isA<ApiException>());

      // User B's token must remain intact and zero expiration callbacks may fire!
      expect(await storage.readToken(), 'token_user_b');
      expect(notices, isEmpty);
    });
  });

  group('PagedResponse and pagination security', () {
    test(
      'parses PagedResponse and loads by page number and valid next URL',
      () async {
        final adapter = FakeHttpClientAdapter((options) async {
          final page = options.uri.queryParameters['page'] ?? '1';
          if (page == '1') {
            return jsonResponse(<String, Object?>{
              'count': 3,
              'next': 'http://localhost:8000/api/v1/requests/?page=2&status=submitted&ordering=-created_at',
              'previous': null,
              'results': <Map<String, Object>>[
                <String, Object>{'id': 1, 'reference_no': 'MR-2026-0001'},
                <String, Object>{'id': 2, 'reference_no': 'MR-2026-0002'},
              ],
            });
          }
          return jsonResponse(<String, Object?>{
            'count': 3,
            'next': null,
            'previous': 'http://localhost:8000/api/v1/requests/?status=submitted&ordering=-created_at',
            'results': <Map<String, Object>>[
              <String, Object>{'id': 3, 'reference_no': 'MR-2026-0003'},
            ],
          });
        });

        final storage = SessionStorage.inMemory();
        await storage.write(
          token: 'tok_page',
          expiresAt: '2099-01-01T00:00:00Z',
        );
        final client = ApiClient(
          sessionStore: storage,
          baseUrl: 'http://localhost:8000/api/v1',
          isRelease: false,
          httpClientAdapter: adapter,
        );
        addTearDown(client.close);

        final page1 = await client.getPage<String>(
          'requests/',
          page: 1,
          queryParameters: const <String, Object>{
            'status': 'submitted',
            'ordering': '-created_at',
          },
          itemFromJson: (item) => item['reference_no'] as String,
        );

        expect(page1.count, 3);
        expect(page1.hasNext, isTrue);
        expect(page1.hasPrevious, isFalse);
        expect(page1.results, <String>['MR-2026-0001', 'MR-2026-0002']);

        final page2 = await client.getPageFromUrl<String>(
          page1.next!,
          itemFromJson: (item) => item['reference_no'] as String,
        );

        expect(page2.count, 3);
        expect(page2.hasNext, isFalse);
        expect(page2.hasPrevious, isTrue);
        expect(page2.results, <String>['MR-2026-0003']);

        expect(adapter.recordedRequests, hasLength(2));
        final secondUri = adapter.recordedRequests[1].uri;
        expect(secondUri.queryParameters['page'], '2');
        expect(secondUri.queryParameters['status'], 'submitted');
        expect(secondUri.queryParameters['ordering'], '-created_at');
        expect(
          adapter.recordedRequests[1].headers['Authorization'],
          'Token tok_page',
        );
      },
    );

    test('rejects external, mismatched-origin, traversal, and non-API pagination URLs', () async {
      final storage = SessionStorage.inMemory();
      await storage.write(
        token: 'tok_secret',
        expiresAt: '2099-01-01T00:00:00Z',
      );
      final adapter = FakeHttpClientAdapter(
        (options) async => jsonResponse(<String, Object?>{
          'count': 0,
          'next': null,
          'previous': null,
          'results': const <Object>[],
        }),
      );
      final client = ApiClient(
        sessionStore: storage,
        baseUrl: 'http://localhost:8000/api/v1',
        isRelease: false,
        httpClientAdapter: adapter,
      );
      addTearDown(client.close);

      const rejectedUrls = <String>[
        'https://evil.example.com/api/v1/requests/?page=2',
        'http://127.0.0.1:8000/api/v1/requests/?page=2', // Different host
        'http://localhost:9000/api/v1/requests/?page=2', // Different port
        'https://localhost:8000/api/v1/requests/?page=2', // Different scheme
        '//evil.example.com/api/v1/requests/?page=2', // Protocol-relative
        'http://user@localhost:8000/api/v1/requests/?page=2', // Userinfo
        'http://localhost:8000/admin/?page=2', // Outside /api/v1/
        'http://localhost:8000/api/v1/../../admin/?page=2', // Traversal
        'javascript:alert(1)',
        '',
      ];

      for (final unsafeUrl in rejectedUrls) {
        await expectLater(
          () => client.getPageFromUrl<Map<String, dynamic>>(
            unsafeUrl,
            itemFromJson: (item) => item,
          ),
          throwsA(
            isA<ApiException>().having(
              (e) => e.code,
              'code',
              ApiException.invalidPaginationUrlCode,
            ),
          ),
          reason: 'Expected "$unsafeUrl" to be rejected before sending',
        );
      }

      // None of the rejected URLs may ever reach the HTTP transport!
      expect(adapter.recordedRequests, isEmpty);
    });

    test(
      'throws unknown_error ApiException when PagedResponse JSON is malformed',
      () {
        expect(
          () => PagedResponse<int>.fromJson(<String, Object>{
            'results': 'not-a-list',
          }, (item) => item['id'] as int),
          throwsA(
            isA<ApiException>().having(
              (e) => e.code,
              'code',
              ApiException.unknownErrorCode,
            ),
          ),
        );
      },
    );
  });

  group('Debug server address override at request time', () {
    test('uses saved server address at request time, restores default on reset, and ignores stored override in release mode', () async {
      final sessionStore = SessionStorage.inMemory();
      await sessionStore.write(
        token: 'hotspot_token_99',
        expiresAt: '2099-01-01T00:00:00Z',
      );
      final serverStore = ServerAddressStorage.inMemory();
      final adapter = FakeHttpClientAdapter(
        (options) async => jsonResponse(<String, Object>{'ok': true}),
      );

      final debugClient = ApiClient(
        sessionStore: sessionStore,
        serverAddressStore: serverStore,
        baseUrl: 'http://localhost:8000/api/v1',
        isRelease: false,
        httpClientAdapter: adapter,
      );
      addTearDown(debugClient.close);

      // 1. Default compile-time URL before any override is saved.
      await debugClient.get<Object?>('requests/');
      expect(
        adapter.recordedRequests.last.uri.toString(),
        'http://localhost:8000/api/v1/requests/',
      );
      expect(
        adapter.recordedRequests.last.headers['Authorization'],
        'Token hotspot_token_99',
      );

      // 2. Save hotspot server address -> same ApiClient uses it immediately!
      await serverStore.writeOverride('http://192.168.43.131:8000/api/v1');
      await debugClient.get<Object?>('requests/');
      expect(
        adapter.recordedRequests.last.uri.toString(),
        'http://192.168.43.131:8000/api/v1/requests/',
      );
      expect(
        adapter.recordedRequests.last.headers['Authorization'],
        'Token hotspot_token_99',
      );

      // Exact login endpoint on the overridden origin must still omit stale Authorization header.
      await debugClient.post<Object?>(
        'auth/login/',
        data: const <String, String>{'email': 'a@b.c', 'password': 'pw'},
      );
      expect(
        adapter.recordedRequests.last.uri.toString(),
        'http://192.168.43.131:8000/api/v1/auth/login/',
      );
      expect(
        adapter.recordedRequests.last.headers.containsKey('Authorization'),
        isFalse,
      );

      // 3. Release client MUST ignore the stored override completely.
      final releaseClient = ApiClient(
        sessionStore: sessionStore,
        serverAddressStore: serverStore,
        baseUrl: 'https://prod.campusfix.edu/api/v1',
        isRelease: true,
        httpClientAdapter: adapter,
      );
      addTearDown(releaseClient.close);

      await releaseClient.get<Object?>('requests/');
      expect(
        adapter.recordedRequests.last.uri.toString(),
        'https://prod.campusfix.edu/api/v1/requests/',
      );

      // 4. Resetting clears storage and restores compile-time default on debugClient.
      await serverStore.clearOverride();
      await debugClient.get<Object?>('requests/');
      expect(
        adapter.recordedRequests.last.uri.toString(),
        'http://localhost:8000/api/v1/requests/',
      );
    });

    test(
      'ApiClient.delete handles 204 No Content with empty/json headers and 200 JSON responses cleanly',
      () async {
        final sessionStore = SessionStorage.inMemory();
        await sessionStore.write(
          token: 'tok_del_204',
          expiresAt: '2099-01-01T00:00:00Z',
        );
        final adapter = FakeHttpClientAdapter((options) async {
          if (options.uri.path.endsWith('/attachments/10/')) {
            return ResponseBody.fromString('', 204);
          }
          if (options.uri.path.endsWith('/worklogs/20/')) {
            return ResponseBody.fromString(
              '',
              204,
              headers: <String, List<String>>{
                Headers.contentTypeHeader: <String>[Headers.jsonContentType],
              },
            );
          }
          if (options.uri.path.endsWith('/clear-read/')) {
            return jsonResponse(const <String, Object>{'deleted': 3});
          }
          throw StateError('Unexpected request ${options.uri}');
        });

        final client = ApiClient(
          sessionStore: sessionStore,
          baseUrl: 'http://localhost:8000/api/v1',
          isRelease: false,
          httpClientAdapter: adapter,
        );
        addTearDown(client.close);

        final resPlain204 = await client.delete<Object?>(
          'requests/5/attachments/10/',
        );
        expect(resPlain204.statusCode, 204);

        final resJson204 = await client.delete<Object?>(
          'requests/5/worklogs/20/',
        );
        expect(resJson204.statusCode, 204);

        final resClearRead = await client.delete<Object?>(
          'notifications/clear-read/',
        );
        expect(resClearRead.statusCode, 200);
        expect(resClearRead.data, <String, Object>{'deleted': 3});
      },
    );
  });
}

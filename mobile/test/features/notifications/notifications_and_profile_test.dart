import 'dart:convert';
import 'dart:typed_data';

import 'package:campusfix/app.dart';
import 'package:campusfix/core/network/api_client.dart';
import 'package:campusfix/core/network/api_exception.dart';
import 'package:campusfix/core/network/paged_response.dart';
import 'package:campusfix/core/theme/app_theme.dart';
import 'package:campusfix/core/widgets/offline_banner.dart';
import 'package:campusfix/features/auth/data/auth_repository.dart';
import 'package:campusfix/features/auth/data/session_storage.dart';
import 'package:campusfix/features/auth/domain/auth_user.dart';
import 'package:campusfix/features/notifications/data/notifications_repository.dart';
import 'package:campusfix/features/notifications/domain/notification_models.dart';
import 'package:campusfix/features/notifications/presentation/notifications_screen.dart';
import 'package:campusfix/features/profile/presentation/change_password_screen.dart';
import 'package:campusfix/features/profile/presentation/edit_profile_screen.dart';
import 'package:campusfix/features/profile/presentation/profile_screen.dart';
import 'package:campusfix/features/requests/data/requests_repository.dart';
import 'package:campusfix/features/requests/domain/request_models.dart';
import 'package:campusfix/features/requests/presentation/request_detail_screen.dart';
import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../helpers/pump_app.dart';
import '../auth/auth_fakes.dart';
import '../requests/requests_list_and_home_screen_test.dart'
    show FakeRequestsRepository;

class _OnlineConnectivity implements ConnectivitySource {
  const _OnlineConnectivity();

  @override
  Future<List<ConnectivityResult>> checkConnectivity() async =>
      const <ConnectivityResult>[ConnectivityResult.wifi];

  @override
  Stream<List<ConnectivityResult>> get onConnectivityChanged =>
      const Stream<List<ConnectivityResult>>.empty();
}

class _FakeNotificationsRepository implements NotificationsRepository {
  _FakeNotificationsRepository({
    List<NotificationItem>? initialItems,
    int? initialUnreadCount,
  }) : items = List<NotificationItem>.of(
         initialItems ?? const <NotificationItem>[],
       ),
       unreadCount =
           initialUnreadCount ??
           (initialItems?.where((n) => !n.isRead).length ?? 0);

  List<NotificationItem> items;
  int unreadCount;
  bool shouldFailList = false;
  bool shouldFailUnreadCount = false;
  int listCalls = 0;
  int unreadCountCalls = 0;
  final List<int> markReadCalls = <int>[];
  final List<int> deleteCalls = <int>[];
  int markAllReadCalls = 0;
  int clearReadCalls = 0;

  @override
  Future<PagedResponse<NotificationItem>> list({int? page}) async {
    listCalls += 1;
    if (shouldFailList) {
      throw ApiException(
        statusCode: 503,
        code: 'unavailable',
        message: 'Notifications temporarily unavailable.',
      );
    }
    return PagedResponse<NotificationItem>(
      count: items.length,
      next: null,
      previous: null,
      results: List<NotificationItem>.unmodifiable(items),
    );
  }

  @override
  Future<PagedResponse<NotificationItem>> listFromUrl(String nextUrl) async {
    return PagedResponse<NotificationItem>(
      count: items.length,
      next: null,
      previous: null,
      results: const <NotificationItem>[],
    );
  }

  @override
  Future<NotificationItem> markRead(int id) async {
    markReadCalls.add(id);
    late NotificationItem updated;
    items = <NotificationItem>[
      for (final item in items)
        if (item.id == id) (updated = item.copyWith(isRead: true)) else item,
    ];
    if (unreadCount > 0) unreadCount -= 1;
    return updated;
  }

  @override
  Future<int> markAllRead() async {
    markAllReadCalls += 1;
    items = <NotificationItem>[
      for (final item in items) item.copyWith(isRead: true),
    ];
    unreadCount = 0;
    return 0;
  }

  @override
  Future<int> getUnreadCount() async {
    unreadCountCalls += 1;
    if (shouldFailUnreadCount) {
      throw ApiException(
        statusCode: null,
        code: ApiException.networkErrorCode,
        message: ApiException.networkErrorMessage,
      );
    }
    return unreadCount;
  }

  @override
  Future<void> deleteNotification(int id) async {
    deleteCalls.add(id);
    final existing = items.where((item) => item.id == id).firstOrNull;
    items = <NotificationItem>[
      for (final item in items)
        if (item.id != id) item,
    ];
    if (existing != null && !existing.isRead && unreadCount > 0) {
      unreadCount -= 1;
    }
  }

  @override
  Future<int> clearReadNotifications() async {
    clearReadCalls += 1;
    final readCount = items.where((item) => item.isRead).length;
    items = <NotificationItem>[
      for (final item in items)
        if (!item.isRead) item,
    ];
    return readCount;
  }
}

class _RecordingAdapter implements HttpClientAdapter {
  _RecordingAdapter(this._onFetch);

  final Future<ResponseBody> Function(RequestOptions options) _onFetch;
  final List<RequestOptions> requests = <RequestOptions>[];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requests.add(options);
    return _onFetch(options);
  }

  @override
  void close({bool force = false}) {}
}

NotificationItem _sampleNotification({
  required int id,
  int? requestId = 42,
  String referenceNo = 'MR-2026-0042',
  String title = 'Request assigned',
  String message = 'Marco Santos has been assigned to your request.',
  bool isRead = false,
}) {
  return NotificationItem(
    id: id,
    requestId: requestId,
    referenceNo: referenceNo,
    title: title,
    message: message,
    isRead: isRead,
    createdAt: DateTime.utc(2026, 11, 29, 9, 0),
  );
}

void main() {
  setUpAll(configureOfflineTestEnvironment);

  group('NotificationItem and UnreadCount OpenAPI JSON parsing', () {
    test('parses Notification with and without nullable request id', () {
      final raw = jsonDecode('''
      {
        "id": 15,
        "request": 42,
        "reference_no": "MR-2026-0042",
        "title": "Job completed",
        "message": "Please acknowledge completion of MR-2026-0042.",
        "is_read": false,
        "created_at": "2026-11-29T16:00:00+08:00"
      }
      ''');
      final parsed = NotificationItem.fromJson(raw);
      expect(parsed.id, 15);
      expect(parsed.requestId, 42);
      expect(parsed.referenceNo, 'MR-2026-0042');
      expect(parsed.isRead, isFalse);

      final systemRaw = jsonDecode('''
      {
        "id": 16,
        "request": null,
        "reference_no": "",
        "title": "Account updated",
        "message": "Your department was updated.",
        "is_read": true,
        "created_at": "2026-11-29T16:05:00+08:00"
      }
      ''');
      final parsedSystem = NotificationItem.fromJson(systemRaw);
      expect(parsedSystem.requestId, isNull);
      expect(parsedSystem.isRead, isTrue);

      expect(parseUnreadCount(<String, Object>{'unread_count': 4}), 4);
    });

    test('ApiAuthRepository sends ONLY first_name, last_name, phone, department on PATCH auth/me/ and rotates token on POST auth/change-password/', () async {
      final adapter = _RecordingAdapter((options) async {
        if (options.method == 'PATCH' &&
            options.uri.path == '/api/v1/auth/me/') {
          return ResponseBody.fromString(
            jsonEncode(<String, Object?>{
              'id': 4,
              'email': 'requester1@campusfix.test',
              'first_name': 'Andrea',
              'last_name': 'Cruz',
              'role': 'requester',
              'phone': '09189998888',
              'department': 'Department of Biology',
            }),
            200,
            headers: <String, List<String>>{
              Headers.contentTypeHeader: <String>[Headers.jsonContentType],
            },
          );
        }
        if (options.method == 'POST' &&
            options.uri.path == '/api/v1/auth/change-password/') {
          return ResponseBody.fromString(
            jsonEncode(<String, Object?>{
              'token': 'tok_wire_rotated',
              'expires_at': '2099-12-31T12:00:00+08:00',
            }),
            200,
            headers: <String, List<String>>{
              Headers.contentTypeHeader: <String>[Headers.jsonContentType],
            },
          );
        }
        throw StateError(
          'Unexpected request: ${options.method} ${options.uri}',
        );
      });

      final storage = SessionStorage.inMemory(
        initialValues: const <String, String>{
          SessionStorage.tokenKey: 'tok_wire_initial',
          SessionStorage.expiresAtKey: kValidFutureExpiry,
        },
      );
      final client = ApiClient(
        sessionStore: storage,
        baseUrl: 'http://localhost:8000/api/v1',
        isRelease: false,
        httpClientAdapter: adapter,
      );
      addTearDown(client.close);

      final repo = ApiAuthRepository(apiClient: client);
      final updated = await repo.updateCurrentUser(
        firstName: ' Andrea ',
        lastName: ' Cruz ',
        phone: ' 09189998888 ',
        department: ' Department of Biology ',
      );
      expect(updated.department, 'Department of Biology');

      final patchPayload = adapter.requests[0].data as Map<String, dynamic>;
      expect(
        patchPayload.keys.toSet(),
        equals(<String>{'first_name', 'last_name', 'phone', 'department'}),
      );
      expect(patchPayload.containsKey('email'), isFalse);
      expect(patchPayload.containsKey('role'), isFalse);

      final rotated = await repo.changePassword(
        oldPassword: 'OldPassword123!',
        newPassword: 'NewPassword456!',
        confirmPassword: 'NewPassword456!',
      );
      expect(rotated.token, 'tok_wire_rotated');
      final pwPayload = adapter.requests[1].data as Map<String, dynamic>;
      expect(
        pwPayload,
        equals(<String, String>{
          'old_password': 'OldPassword123!',
          'new_password': 'NewPassword456!',
          'confirm_password': 'NewPassword456!',
        }),
      );
    });

    test(
      'ApiNotificationsRepository sends DELETE notifications/{id}/ (204) and DELETE notifications/clear-read/ (200)',
      () async {
        final adapter = _RecordingAdapter((options) async {
          if (options.method == 'DELETE' &&
              options.uri.path == '/api/v1/notifications/15/') {
            return ResponseBody.fromString('', 204);
          }
          if (options.method == 'DELETE' &&
              options.uri.path == '/api/v1/notifications/clear-read/') {
            return ResponseBody.fromString(
              jsonEncode(const <String, Object>{'deleted': 4}),
              200,
              headers: <String, List<String>>{
                Headers.contentTypeHeader: <String>[Headers.jsonContentType],
              },
            );
          }
          throw StateError(
            'Unexpected request: ${options.method} ${options.uri}',
          );
        });

        final storage = SessionStorage.inMemory(
          initialValues: const <String, String>{
            SessionStorage.tokenKey: 'tok_notif_del',
            SessionStorage.expiresAtKey: kValidFutureExpiry,
          },
        );
        final client = ApiClient(
          sessionStore: storage,
          baseUrl: 'http://localhost:8000/api/v1',
          isRelease: false,
          httpClientAdapter: adapter,
        );
        addTearDown(client.close);

        final repo = ApiNotificationsRepository(apiClient: client);
        await repo.deleteNotification(15);
        final deleted = await repo.clearReadNotifications();
        expect(deleted, 4);
        expect(adapter.requests, hasLength(2));
      },
    );
  });

  group(
    'Notifications silent badge failure and single-call ErrorState retry',
    () {
      testWidgets(
        'failed unread-count never surfaces an error, and failed list calls repository once before Retry',
        (tester) async {
          configureOfflineTestEnvironment();
          final storage = SessionStorage.inMemory(
            initialValues: const <String, String>{
              SessionStorage.tokenKey: 'tok_notif_err',
              SessionStorage.expiresAtKey: kValidFutureExpiry,
            },
          );
          final authRepo = FakeAuthRepository(
            onFetchCurrentUser: () async => buildTestUser(role: 'requester'),
          );
          final notifRepo =
              _FakeNotificationsRepository(
                  initialItems: <NotificationItem>[
                    _sampleNotification(id: 7, title: 'Recovered alert'),
                  ],
                )
                ..shouldFailUnreadCount = true
                ..shouldFailList = true;

          await tester.pumpWidget(
            ProviderScope(
              overrides: [
                sessionStorageProvider.overrideWithValue(storage),
                authRepositoryProvider.overrideWithValue(authRepo),
                notificationsRepositoryProvider.overrideWithValue(notifRepo),
                requestsRepositoryProvider.overrideWithValue(
                  FakeRequestsRepository(),
                ),
                connectivitySourceProvider.overrideWithValue(
                  const _OnlineConnectivity(),
                ),
              ],
              child: const CampusFixApp(),
            ),
          );
          await tester.pumpAndSettle();

          // Failed unread-count request hides badge silently and shows no error UI.
          expect(notifRepo.unreadCountCalls, 1);
          expect(find.text(ApiException.networkErrorMessage), findsNothing);
          final badges = tester.widgetList<Badge>(find.byType(Badge));
          expect(badges.every((b) => !b.isLabelVisible), isTrue);

          // Open Alerts tab -> failed first load calls list() once (no auto-retry).
          await tester.tap(find.text('Alerts'));
          await tester.pumpAndSettle();
          expect(notifRepo.listCalls, 1);
          expect(
            find.text('Notifications temporarily unavailable.'),
            findsOneWidget,
          );

          // Retry recovers cleanly.
          notifRepo.shouldFailList = false;
          notifRepo.shouldFailUnreadCount = false;
          await tester.tap(find.text('Retry'));
          await tester.pumpAndSettle();
          expect(notifRepo.listCalls, 2);
          expect(find.text('Recovered alert'), findsOneWidget);
        },
      );
    },
  );

  group('Notifications unread badge, app resume refresh, mark read & mark all read', () {
    testWidgets(
      'displays unread badge on bottom bar, refreshes on AppLifecycleState.resumed, marks individual and all read, and opens referenced request',
      (tester) async {
        configureOfflineTestEnvironment();
        final storage = SessionStorage.inMemory(
          initialValues: const <String, String>{
            SessionStorage.tokenKey: 'tok_notif',
            SessionStorage.expiresAtKey: kValidFutureExpiry,
          },
        );
        final authRepo = FakeAuthRepository(
          onFetchCurrentUser: () async => buildTestUser(role: 'requester'),
        );
        final notifRepo = _FakeNotificationsRepository(
          initialItems: <NotificationItem>[
            _sampleNotification(
              id: 1,
              requestId: 42,
              title: 'Work completed',
              message: 'Tap to inspect and acknowledge MR-2026-0042.',
              isRead: false,
            ),
            _sampleNotification(
              id: 2,
              requestId: null,
              referenceNo: '',
              title: 'Schedule update',
              message: 'Maintenance window scheduled for Saturday.',
              isRead: false,
            ),
          ],
          initialUnreadCount: 2,
        );
        final requestsRepo = FakeRequestsRepository(
          onGet: (id) async => RequestDetail(
            id: id,
            referenceNo: 'MR-2026-0042',
            title: 'Repaired corridor light',
            description: 'Replaced starter and tube.',
            status: 'completed',
            priority: 'medium',
            category: const Category(id: 1, name: 'Electrical'),
            building: const Building(id: 2, name: 'Science', code: 'SCI'),
            room: null,
            requester: const RequestUserBrief(
              id: 4,
              email: 'requester1@campusfix.test',
              firstName: 'Andrea',
              lastName: 'Cruz',
              fullName: 'Andrea Cruz',
              role: UserRole.requester,
              rawRole: 'requester',
            ),
            technician: null,
            assignedBy: null,
            reviewNote: '',
            completionNotes: 'Working normally.',
            assignedAt: null,
            startedAt: null,
            completedAt: null,
            closedAt: null,
            acknowledgedAt: null,
            createdAt: DateTime.utc(2026, 11, 29, 8, 0),
            updatedAt: DateTime.utc(2026, 11, 29, 9, 0),
            availableActions: const <String>['acknowledge'],
          ),
        );

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              sessionStorageProvider.overrideWithValue(storage),
              authRepositoryProvider.overrideWithValue(authRepo),
              notificationsRepositoryProvider.overrideWithValue(notifRepo),
              requestsRepositoryProvider.overrideWithValue(requestsRepo),
              connectivitySourceProvider.overrideWithValue(
                const _OnlineConnectivity(),
              ),
            ],
            child: const CampusFixApp(),
          ),
        );
        await tester.pumpAndSettle();

        // Unread badge shows "2" on bottom bar Alerts icon.
        expect(find.text('2'), findsWidgets);

        // Simulate app lifecycle resume -> refreshes unread count from server!
        notifRepo.unreadCount = 3;
        tester.binding.handleAppLifecycleStateChanged(
          AppLifecycleState.resumed,
        );
        await tester.pumpAndSettle();
        expect(find.text('3'), findsWidgets);

        // Reset to 2 matching the two unread items and open Alerts tab.
        notifRepo.unreadCount = 2;
        await tester.tap(find.text('Alerts'));
        await tester.pumpAndSettle();

        expect(find.byType(NotificationsScreen), findsOneWidget);
        expect(find.text('Work completed'), findsOneWidget);
        expect(find.text('Schedule update'), findsOneWidget);

        // Tap notification #1 -> marks read and navigates to RequestDetailScreen(42).
        await tester.tap(find.byKey(const Key('notification_card_1')));
        await tester.pumpAndSettle();

        expect(notifRepo.markReadCalls, <int>[1]);
        expect(find.byType(RequestDetailScreen), findsOneWidget);

        // Navigate back to NotificationsScreen and tap "Mark all read".
        await tester.pageBack();
        await tester.pumpAndSettle();

        await tester.tap(
          find.byKey(const Key('notifications_mark_all_read_button')),
        );
        await tester.pumpAndSettle();

        expect(notifRepo.markAllReadCalls, 1);
        final badges = tester.widgetList<Badge>(find.byType(Badge));
        expect(badges.every((b) => !b.isLabelVisible), isTrue);
      },
    );
  });

  group(
    'Profile edit (PATCH auth/me/) and Change password (token rotation)',
    () {
      testWidgets(
        'edits profile fields and rotates stored session token on password change without signing out',
        (tester) async {
          configureOfflineTestEnvironment();
          final storage = SessionStorage.inMemory(
            initialValues: const <String, String>{
              SessionStorage.tokenKey: 'tok_initial_1',
              SessionStorage.expiresAtKey: kValidFutureExpiry,
            },
          );
          var currentUser = buildTestUser(
            id: 4,
            email: 'requester1@campusfix.test',
            firstName: 'Andrea',
            lastName: 'Cruz',
            phone: '09171000004',
            department: 'College of Science',
          );
          const newExpiry = '2099-12-31T12:00:00+08:00';

          final authRepo = FakeAuthRepository(
            onFetchCurrentUser: () async => currentUser,
            onUpdateCurrentUser:
                ({
                  required firstName,
                  required lastName,
                  required phone,
                  required department,
                }) async {
                  currentUser = AuthUser(
                    id: currentUser.id,
                    email: currentUser.email,
                    firstName: firstName,
                    lastName: lastName,
                    role: currentUser.role,
                    rawRole: currentUser.rawRole,
                    phone: phone,
                    department: department,
                  );
                  return currentUser;
                },
            onChangePassword:
                ({
                  required oldPassword,
                  required newPassword,
                  required confirmPassword,
                }) async {
                  if (oldPassword != 'OldPass123!') {
                    throw ApiException(
                      statusCode: 400,
                      code: 'validation_error',
                      message: 'Validation error.',
                      details: const <String, Object>{
                        'old_password': <String>[
                          'Current password is incorrect.',
                        ],
                      },
                    );
                  }
                  return const PasswordChangeResult(
                    token: 'tok_rotated_2',
                    expiresAt: newExpiry,
                  );
                },
          );

          await tester.pumpWidget(
            ProviderScope(
              overrides: [
                sessionStorageProvider.overrideWithValue(storage),
                authRepositoryProvider.overrideWithValue(authRepo),
                notificationsRepositoryProvider.overrideWithValue(
                  _FakeNotificationsRepository(),
                ),
                requestsRepositoryProvider.overrideWithValue(
                  FakeRequestsRepository(),
                ),
                connectivitySourceProvider.overrideWithValue(
                  const _OnlineConnectivity(),
                ),
              ],
              child: const CampusFixApp(),
            ),
          );
          await tester.pumpAndSettle();

          await tester.tap(find.text('Profile'));
          await tester.pumpAndSettle();

          expect(find.byType(ProfileScreen), findsOneWidget);
          expect(find.text('Andrea Cruz'), findsOneWidget);

          // 1. Edit profile -> updates name, department, phone in SessionController & UI.
          await tester.ensureVisible(
            find.byKey(const Key('profile_edit_button')),
          );
          await tester.tap(find.byKey(const Key('profile_edit_button')));
          await tester.pumpAndSettle();

          expect(find.byType(EditProfileScreen), findsOneWidget);
          await tester.enterText(
            find.byKey(const Key('edit_profile_department_field')),
            'Department of Biology',
          );
          await tester.enterText(
            find.byKey(const Key('edit_profile_phone_field')),
            '09189998888',
          );
          await tester.ensureVisible(
            find.byKey(const Key('edit_profile_save_button')),
          );
          await tester.tap(find.byKey(const Key('edit_profile_save_button')));
          await tester.pumpAndSettle();

          expect(authRepo.updateProfileCalls, hasLength(1));
          expect(find.text('Department of Biology'), findsOneWidget);
          expect(find.text('09189998888'), findsOneWidget);

          // 2. Change password -> validates mismatch, maps server old_password error, then rotates token!
          await tester.ensureVisible(
            find.byKey(const Key('profile_change_password_button')),
          );
          await tester.tap(
            find.byKey(const Key('profile_change_password_button')),
          );
          await tester.pumpAndSettle();

          expect(find.byType(ChangePasswordScreen), findsOneWidget);

          // Client mismatch check
          await tester.enterText(
            find.byKey(const Key('change_password_old_field')),
            'wrongpass',
          );
          await tester.enterText(
            find.byKey(const Key('change_password_new_field')),
            'NewSecurePass123!',
          );
          await tester.enterText(
            find.byKey(const Key('change_password_confirm_field')),
            'Mismatch123!',
          );
          await tester.ensureVisible(
            find.byKey(const Key('change_password_submit_button')),
          );
          await tester.tap(
            find.byKey(const Key('change_password_submit_button')),
          );
          await tester.pumpAndSettle();
          expect(find.text('New passwords do not match.'), findsOneWidget);

          // Server old_password error
          await tester.enterText(
            find.byKey(const Key('change_password_confirm_field')),
            'NewSecurePass123!',
          );
          await tester.tap(
            find.byKey(const Key('change_password_submit_button')),
          );
          await tester.pumpAndSettle();
          expect(find.text('Current password is incorrect.'), findsOneWidget);

          // Valid current + new password -> rotates token in SessionStorage and stays signed in!
          await tester.enterText(
            find.byKey(const Key('change_password_old_field')),
            'OldPass123!',
          );
          await tester.tap(
            find.byKey(const Key('change_password_submit_button')),
          );
          await tester.pumpAndSettle();

          expect(await storage.readToken(), 'tok_rotated_2');
          expect(await storage.readExpiresAt(), newExpiry);
          expect(
            authRepo.changePasswordCalls.last.confirmPassword,
            'NewSecurePass123!',
          );
          expect(find.byType(ProfileScreen), findsOneWidget);
        },
      );
    },
  );

  group('Notifications single delete (Dismissible + button) and Clear Read', () {
    testWidgets(
      'deletes unread notification via swipe and icon button while keeping unread badge in sync, and clears read notifications via confirmation dialog',
      (tester) async {
        configureOfflineTestEnvironment();
        final storage = SessionStorage.inMemory(
          initialValues: const <String, String>{
            SessionStorage.tokenKey: 'tok_notif_crud',
            SessionStorage.expiresAtKey: kValidFutureExpiry,
          },
        );
        final authRepo = FakeAuthRepository(
          onFetchCurrentUser: () async => buildTestUser(role: 'requester'),
        );
        final notifRepo = _FakeNotificationsRepository(
          initialItems: <NotificationItem>[
            _sampleNotification(
              id: 101,
              title: 'Unread alert one',
              isRead: false,
            ),
            _sampleNotification(
              id: 102,
              title: 'Unread alert two',
              isRead: false,
            ),
            _sampleNotification(
              id: 103,
              title: 'Read alert three',
              isRead: true,
            ),
            _sampleNotification(
              id: 104,
              title: 'Read alert four',
              isRead: true,
            ),
          ],
          initialUnreadCount: 2,
        );

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              sessionStorageProvider.overrideWithValue(storage),
              authRepositoryProvider.overrideWithValue(authRepo),
              notificationsRepositoryProvider.overrideWithValue(notifRepo),
              requestsRepositoryProvider.overrideWithValue(
                FakeRequestsRepository(),
              ),
              connectivitySourceProvider.overrideWithValue(
                const _OnlineConnectivity(),
              ),
            ],
            child: const CampusFixApp(),
          ),
        );
        await tester.pumpAndSettle();

        // Bottom-nav badge starts at 2.
        expect(find.text('2'), findsWidgets);

        await tester.tap(find.text('Alerts'));
        await tester.pumpAndSettle();
        expect(find.byType(NotificationsScreen), findsOneWidget);

        // 1. Swipe-to-delete unread notification #101 -> decrements badge to 1!
        await tester.drag(
          find.byKey(const Key('notification_dismissible_101')),
          const Offset(-500, 0),
        );
        await tester.pumpAndSettle();

        expect(notifRepo.deleteCalls, <int>[101]);
        expect(find.text('Unread alert one'), findsNothing);
        expect(find.text('Notification deleted.'), findsOneWidget);
        expect(find.text('1'), findsWidgets);

        // 2. Delete read notification #103 via accessible delete IconButton -> badge stays 1!
        await tester.tap(find.byKey(const Key('notification_delete_103')));
        await tester.pumpAndSettle();

        expect(notifRepo.deleteCalls, <int>[101, 103]);
        expect(find.text('Read alert three'), findsNothing);
        expect(find.text('1'), findsWidgets);

        // 3. Clear read action in AppBar -> confirmation dialog -> clears #104 while keeping unread #102 & badge 1!
        await tester.tap(
          find.byKey(const Key('notifications_clear_read_button')),
        );
        await tester.pumpAndSettle();

        expect(
          find.byKey(const Key('clear_read_notifications_dialog')),
          findsOneWidget,
        );
        await tester.tap(find.byKey(const Key('clear_read_confirm_button')));
        await tester.pumpAndSettle();

        expect(notifRepo.clearReadCalls, 1);
        expect(find.text('Read alert four'), findsNothing);
        expect(find.text('Unread alert two'), findsOneWidget);
        expect(find.text('Cleared 1 read notification.'), findsOneWidget);
        expect(find.text('1'), findsWidgets);
      },
    );
  });

  group(
    'M11 screens at required mobile viewports (360x640 & 390x844 @ 1.3x)',
    () {
      testScreenAtRequiredViewports(
        'NotificationsScreen populated list renders without overflow',
        buildApp: () {
          final notifRepo = _FakeNotificationsRepository(
            initialItems: <NotificationItem>[
              _sampleNotification(
                id: 10,
                title: 'Emergency plumbing repair assigned to Marco Santos',
                message: 'Science Complex • Chem Lab 204 has been prioritized as Urgent.',
                isRead: false,
              ),
              _sampleNotification(
                id: 11,
                title: 'Request completed',
                message: 'Please review the after photos and acknowledge.',
                isRead: true,
              ),
            ],
            initialUnreadCount: 1,
          );
          return ProviderScope(
            overrides: [
              notificationsRepositoryProvider.overrideWithValue(notifRepo),
              connectivitySourceProvider.overrideWithValue(
                const _OnlineConnectivity(),
              ),
            ],
            child: MaterialApp(
              theme: AppTheme.light,
              home: const NotificationsScreen(),
            ),
          );
        },
        verify: (tester, _) async {
          await tester.tap(
            find.byKey(const Key('notifications_clear_read_button')),
          );
          await tester.pumpAndSettle();
          expect(
            find.byKey(const Key('clear_read_notifications_dialog')),
            findsOneWidget,
          );
        },
      );

      testScreenAtRequiredViewports(
        'EditProfileScreen renders without overflow',
        buildApp: () {
          return ProviderScope(
            overrides: [
              authRepositoryProvider.overrideWithValue(FakeAuthRepository()),
              connectivitySourceProvider.overrideWithValue(
                const _OnlineConnectivity(),
              ),
            ],
            child: MaterialApp(
              theme: AppTheme.light,
              home: EditProfileScreen(initialUser: buildTestUser()),
            ),
          );
        },
      );

      testScreenAtRequiredViewports(
        'ChangePasswordScreen renders without overflow',
        buildApp: () {
          return ProviderScope(
            overrides: [
              authRepositoryProvider.overrideWithValue(FakeAuthRepository()),
              connectivitySourceProvider.overrideWithValue(
                const _OnlineConnectivity(),
              ),
            ],
            child: MaterialApp(
              theme: AppTheme.light,
              home: const ChangePasswordScreen(),
            ),
          );
        },
      );
    },
  );
}

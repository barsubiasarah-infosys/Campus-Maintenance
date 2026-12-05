import 'dart:async';
import 'dart:convert';

import 'package:campusfix/app.dart';
import 'package:campusfix/core/network/api_exception.dart';
import 'package:campusfix/core/network/paged_response.dart';
import 'package:campusfix/core/widgets/offline_banner.dart';
import 'package:campusfix/core/widgets/photo_picker.dart';
import 'package:campusfix/features/auth/data/auth_repository.dart';
import 'package:campusfix/features/auth/data/session_storage.dart';
import 'package:campusfix/features/requests/application/requests_list_controller.dart';
import 'package:campusfix/features/requests/data/lookups_repository.dart';
import 'package:campusfix/features/requests/data/requests_repository.dart';
import 'package:campusfix/features/requests/domain/request_models.dart';
import 'package:campusfix/features/requests/presentation/new_request_screen.dart';
import 'package:campusfix/features/requests/presentation/request_detail_screen.dart';
import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../helpers/pump_app.dart';
import '../auth/auth_fakes.dart';

class FakeRequestsRepository implements RequestsRepository {
  FakeRequestsRepository({this.onList, this.onListFromUrl, this.onGet});

  final Future<PagedResponse<RequestSummary>> Function({
    String? status,
    int? page,
  })?
  onList;
  final Future<PagedResponse<RequestSummary>> Function(String nextUrl)?
  onListFromUrl;
  final Future<RequestDetail> Function(int id)? onGet;

  final List<({String? status, int? page})> listCalls =
      <({String? status, int? page})>[];
  final List<String> urlCalls = <String>[];
  final List<int> getCalls = <int>[];

  @override
  Future<PagedResponse<RequestSummary>> list({
    String? status,
    List<RequestStatus>? statuses,
    String? search,
    String? priority,
    int? categoryId,
    int? buildingId,
    bool overdueOnly = false,
    String? ordering,
    int? page,
  }) async {
    final effectiveStatus = resolveRequestStatusQuery(
      status: status,
      statuses: statuses,
    );
    listCalls.add((status: effectiveStatus, page: page));
    if (onList != null) {
      return onList!(status: effectiveStatus, page: page);
    }
    return PagedResponse<RequestSummary>(
      count: 0,
      next: null,
      previous: null,
      results: const <RequestSummary>[],
    );
  }

  @override
  Future<PagedResponse<RequestSummary>> listFromUrl(String nextUrl) async {
    urlCalls.add(nextUrl);
    if (onListFromUrl != null) {
      return onListFromUrl!(nextUrl);
    }
    return PagedResponse<RequestSummary>(
      count: 0,
      next: null,
      previous: null,
      results: const <RequestSummary>[],
    );
  }

  @override
  Future<RequestDetail> get(int id) async {
    getCalls.add(id);
    if (onGet != null) {
      return onGet!(id);
    }
    throw ApiException(
      statusCode: 404,
      code: 'not_found',
      message: 'Request not found.',
    );
  }

  @override
  Future<RequestDetail> create(CreateRequestInput input) {
    throw UnimplementedError();
  }

  @override
  Future<RequestDetail> update({
    required int id,
    required Map<String, Object?> fields,
  }) {
    throw UnimplementedError();
  }

  @override
  Future<RequestDetail> acknowledge({
    required int id,
    String? note,
    int? rating,
    String? ratingFeedback,
  }) {
    throw UnimplementedError();
  }

  @override
  Future<RequestDetail> cancelRequest(int id, {required String reason}) {
    throw UnimplementedError();
  }

  @override
  Future<RequestDetail> reopenRequest(int id, {required String reason}) {
    throw UnimplementedError();
  }

  @override
  Future<RequestDetail> startWork({required int id, String? note}) {
    throw UnimplementedError();
  }

  @override
  Future<WorkLogItem> addWorkLog({required int id, required String notes}) {
    throw UnimplementedError();
  }

  @override
  Future<WorkLogItem> updateWorkLog({
    required int requestId,
    required int logId,
    required String notes,
  }) {
    throw UnimplementedError();
  }

  @override
  Future<void> deleteWorkLog({required int requestId, required int logId}) {
    throw UnimplementedError();
  }

  @override
  Future<RequestDetail> completeWork({
    required int id,
    required String completionNotes,
  }) {
    throw UnimplementedError();
  }

  @override
  Future<RequestAttachment> uploadAttachment({
    required int requestId,
    required PickedPhoto photo,
    required String kind,
  }) {
    throw UnimplementedError();
  }

  @override
  Future<void> deleteAttachment({
    required int requestId,
    required int attachmentId,
  }) {
    throw UnimplementedError();
  }

  @override
  Future<RequestComment> createComment({
    required int requestId,
    required String body,
  }) {
    throw UnimplementedError();
  }

  @override
  Future<RequestComment> updateComment({
    required int requestId,
    required int commentId,
    required String body,
  }) {
    throw UnimplementedError();
  }

  @override
  Future<void> deleteComment({
    required int requestId,
    required int commentId,
  }) {
    throw UnimplementedError();
  }
}

class _StubLookupsRepository implements LookupsRepository {
  const _StubLookupsRepository();

  @override
  Future<List<Category>> listCategories() async => const <Category>[
    Category(id: 1, name: 'Electrical'),
  ];

  @override
  Future<List<Building>> listBuildings() async => const <Building>[
    Building(id: 2, name: 'Science', code: 'SCI'),
  ];

  @override
  Future<List<Room>> listRooms({required int buildingId}) async =>
      const <Room>[];
}

class _AlwaysOnlineConnectivitySource implements ConnectivitySource {
  const _AlwaysOnlineConnectivitySource();

  @override
  Future<List<ConnectivityResult>> checkConnectivity() async =>
      const <ConnectivityResult>[ConnectivityResult.wifi];

  @override
  Stream<List<ConnectivityResult>> get onConnectivityChanged =>
      const Stream<List<ConnectivityResult>>.empty();
}

RequestSummary buildSampleRequestSummary({
  int id = 10,
  String referenceNo = 'MR-2026-0010',
  String title = 'Flickering fluorescent light over Row B',
  String status = 'submitted',
  String priority = 'medium',
  bool includeRoom = true,
  bool includeTechnician = false,
  String createdAt = '2026-11-14T16:30:00Z',
}) {
  return RequestSummary(
    id: id,
    referenceNo: referenceNo,
    title: title,
    status: status,
    priority: priority,
    category: const Category(id: 1, name: 'Electrical'),
    building: const Building(id: 2, name: 'Science', code: 'SCI'),
    room: includeRoom
        ? const Room(
            id: 5,
            building: 2,
            buildingName: 'Science',
            buildingCode: 'SCI',
            name: 'Room 102 - Chemistry Lab',
            floor: '1F',
          )
        : null,
    requester: RequestUserBrief.fromJson(const <String, Object>{
      'id': 4,
      'email': 'requester1@campusfix.test',
      'first_name': 'Andrea',
      'last_name': 'Cruz',
      'full_name': 'Andrea Cruz',
      'role': 'requester',
    }),
    technician: includeTechnician
        ? RequestUserBrief.fromJson(const <String, Object>{
            'id': 2,
            'email': 'tech1@campusfix.test',
            'first_name': 'Marco',
            'last_name': 'Santos',
            'full_name': 'Marco Santos',
            'role': 'technician',
          })
        : null,
    createdAt: DateTime.parse(createdAt),
    updatedAt: DateTime.parse(createdAt),
  );
}

Widget _buildRequesterApp({required RequestsRepository requestsRepository}) {
  return ProviderScope(
    overrides: [
      sessionStorageProvider.overrideWithValue(
        SessionStorage.inMemory(
          initialValues: const <String, String>{
            SessionStorage.tokenKey: 'tok_requester_m5',
            SessionStorage.expiresAtKey: kValidFutureExpiry,
          },
        ),
      ),
      authRepositoryProvider.overrideWithValue(
        FakeAuthRepository(
          onFetchCurrentUser: () async => buildTestUser(role: 'requester'),
        ),
      ),
      connectivitySourceProvider.overrideWithValue(
        const _AlwaysOnlineConnectivitySource(),
      ),
      lookupsRepositoryProvider.overrideWithValue(
        const _StubLookupsRepository(),
      ),
      requestsRepositoryProvider.overrideWithValue(requestsRepository),
    ],
    child: const CampusFixApp(),
  );
}

void main() {
  setUpAll(configureOfflineTestEnvironment);

  group('OpenAPI ServiceRequestList JSON contract parsing', () {
    test('parses PaginatedServiceRequestListList with assigned room/tech and nullable room/tech', () {
      const sampleOpenApiPayload = '''
{
  "count": 2,
  "next": "http://localhost:8000/api/v1/requests/?page=2",
  "previous": null,
  "results": [
    {
      "id": 14,
      "reference_no": "MR-2026-0014",
      "title": "Flickering fluorescent light over Row B",
      "status": "in_progress",
      "priority": "high",
      "category": {
        "id": 1,
        "name": "Electrical"
      },
      "building": {
        "id": 2,
        "name": "Science",
        "code": "SCI"
      },
      "room": {
        "id": 5,
        "building": 2,
        "building_name": "Science",
        "building_code": "SCI",
        "name": "Room 102 - Chemistry Lab",
        "floor": "1F"
      },
      "requester": {
        "id": 4,
        "email": "requester1@campusfix.test",
        "first_name": "Andrea",
        "last_name": "Cruz",
        "full_name": "Andrea Cruz",
        "role": "requester"
      },
      "technician": {
        "id": 2,
        "email": "tech1@campusfix.test",
        "first_name": "Marco",
        "last_name": "Santos",
        "full_name": "Marco Santos",
        "role": "technician"
      },
      "created_at": "2026-11-14T16:30:00Z",
      "updated_at": "2026-11-15T01:15:00+08:00"
    },
    {
      "id": 15,
      "reference_no": "MR-2026-0015",
      "title": "Cracked exterior stair handrail",
      "status": "submitted",
      "priority": "urgent",
      "category": {
        "id": 5,
        "name": "Building/Structure"
      },
      "building": {
        "id": 1,
        "name": "Administration",
        "code": "ADM"
      },
      "room": null,
      "requester": {
        "id": 4,
        "email": "requester1@campusfix.test",
        "first_name": "Andrea",
        "last_name": "Cruz",
        "full_name": "Andrea Cruz",
        "role": "requester"
      },
      "technician": null,
      "created_at": "2026-11-15T02:00:00Z",
      "updated_at": "2026-11-15T02:00:00Z"
    }
  ]
}
''';

      final decoded = jsonDecode(sampleOpenApiPayload);
      final page = PagedResponse<RequestSummary>.fromJson(
        decoded,
        RequestSummary.fromJson,
      );

      expect(page.count, 2);
      expect(page.next, 'http://localhost:8000/api/v1/requests/?page=2');
      expect(page.results, hasLength(2));

      final first = page.results[0];
      expect(first.id, 14);
      expect(first.referenceNo, 'MR-2026-0014');
      expect(first.status, 'in_progress');
      expect(first.priority, 'high');
      expect(first.category, const Category(id: 1, name: 'Electrical'));
      expect(
        first.building,
        const Building(id: 2, name: 'Science', code: 'SCI'),
      );
      expect(first.room?.name, 'Room 102 - Chemistry Lab');
      expect(first.technician?.fullName, 'Marco Santos');
      expect(first.locationText, 'Science • Room 102 - Chemistry Lab (1F)');

      final second = page.results[1];
      expect(second.room, isNull);
      expect(second.technician, isNull);
      expect(second.locationText, 'Administration (ADM)');
    });
  });

  group(
    'RequestsListController pagination, deduplication, filter, and errors',
    () {
      test('appends pages without duplicates, ignores concurrent loadMore, stops when next is null, resets on refresh & filter change, and preserves items on loadMore failure', () async {
        final loadMoreGate = Completer<PagedResponse<RequestSummary>>();
        var failNextLoadMore = false;

        final repo = FakeRequestsRepository(
          onList: ({status, page}) async {
            if (status == 'under_review') {
              return PagedResponse<RequestSummary>(
                count: 1,
                next: null,
                previous: null,
                results: <RequestSummary>[
                  buildSampleRequestSummary(
                    id: 99,
                    referenceNo: 'MR-2026-0099',
                    status: 'under_review',
                  ),
                ],
              );
            }
            return PagedResponse<RequestSummary>(
              count: 3,
              next: 'http://localhost:8000/api/v1/requests/?page=2',
              previous: null,
              results: <RequestSummary>[
                buildSampleRequestSummary(id: 1, referenceNo: 'MR-2026-0001'),
                buildSampleRequestSummary(id: 2, referenceNo: 'MR-2026-0002'),
              ],
            );
          },
          onListFromUrl: (nextUrl) {
            if (failNextLoadMore) {
              return Future<PagedResponse<RequestSummary>>.error(
                ApiException(
                  statusCode: null,
                  code: ApiException.networkErrorCode,
                  message: ApiException.networkErrorMessage,
                ),
              );
            }
            return loadMoreGate.future;
          },
        );

        final container = ProviderContainer(
          overrides: [requestsRepositoryProvider.overrideWithValue(repo)],
        );
        addTearDown(container.dispose);

        final initial = await container.read(
          requestsListControllerProvider.future,
        );
        expect(initial.items.map((e) => e.id), <int>[1, 2]);
        expect(repo.listCalls.single, (status: null, page: 1));

        final notifier = container.read(
          requestsListControllerProvider.notifier,
        );

        // 1. Failing loadMore keeps already-loaded items visible!
        failNextLoadMore = true;
        await notifier.loadMore();
        final afterFailedLoadMore = container
            .read(requestsListControllerProvider)
            .requireValue;
        expect(afterFailedLoadMore.items.map((e) => e.id), <int>[1, 2]);
        expect(
          afterFailedLoadMore.loadMoreErrorMessage,
          ApiException.networkErrorMessage,
        );
        failNextLoadMore = false;

        // 2. Concurrent duplicate loadMore calls only dispatch once & deduplicate id=2!
        final firstLoadMore = notifier.loadMore();
        final duplicateLoadMore = notifier.loadMore();
        expect(repo.urlCalls, hasLength(2)); // 1 failed + 1 active

        loadMoreGate.complete(
          PagedResponse<RequestSummary>(
            count: 3,
            next: null,
            previous: 'http://localhost:8000/api/v1/requests/?page=1',
            results: <RequestSummary>[
              buildSampleRequestSummary(id: 2, referenceNo: 'MR-2026-0002'),
              buildSampleRequestSummary(id: 3, referenceNo: 'MR-2026-0003'),
            ],
          ),
        );
        await Future.wait(<Future<void>>[firstLoadMore, duplicateLoadMore]);

        final afterSecondPage = container
            .read(requestsListControllerProvider)
            .requireValue;
        expect(afterSecondPage.items.map((e) => e.id), <int>[1, 2, 3]);
        expect(afterSecondPage.hasMore, isFalse);

        // 3. Stops when next is null.
        await notifier.loadMore();
        expect(repo.urlCalls, hasLength(2));

        // 4. Refresh resets back to page 1.
        await notifier.refresh();
        final afterRefresh = container
            .read(requestsListControllerProvider)
            .requireValue;
        expect(afterRefresh.items.map((e) => e.id), <int>[1, 2]);
        expect(afterRefresh.hasMore, isTrue);

        // 5. Filter change reloads from page 1 with exact schema status value.
        container
            .read(selectedRequestStatusFilterProvider.notifier)
            .select(RequestStatusFilter.underReview);
        final afterFilter = await container.read(
          requestsListControllerProvider.future,
        );
        expect(afterFilter.items.single.id, 99);
        expect(repo.listCalls.last, (status: 'under_review', page: 1));
      });
    },
  );

  group('RequesterHomeScreen UI states, routes, and 1.3x viewports', () {
    testWidgets(
      'renders empty states ("No requests yet" vs "No requests with this status"), FAB route, and /requests/:id route',
      (tester) async {
        configureOfflineTestEnvironment();

        var returnItemsForAll = false;
        final repo = FakeRequestsRepository(
          onList: ({status, page}) async {
            if (returnItemsForAll && status == null) {
              return PagedResponse<RequestSummary>(
                count: 1,
                next: null,
                previous: null,
                results: <RequestSummary>[
                  buildSampleRequestSummary(
                    id: 42,
                    referenceNo: 'MR-2026-0042',
                    title: 'Broken classroom ceiling fan',
                  ),
                ],
              );
            }
            return PagedResponse<RequestSummary>(
              count: 0,
              next: null,
              previous: null,
              results: const <RequestSummary>[],
            );
          },
          onGet: (id) async {
            final summary = buildSampleRequestSummary(
              id: id,
              referenceNo: 'MR-2026-0042',
              title: 'Broken classroom ceiling fan',
            );
            return RequestDetail(
              id: summary.id,
              referenceNo: summary.referenceNo,
              title: summary.title,
              description: 'Fan blades wobble loudly when switched on.',
              status: summary.status,
              priority: summary.priority,
              category: summary.category,
              building: summary.building,
              room: summary.room,
              requester: summary.requester,
              technician: summary.technician,
              assignedBy: null,
              reviewNote: '',
              completionNotes: '',
              assignedAt: null,
              startedAt: null,
              completedAt: null,
              closedAt: null,
              acknowledgedAt: null,
              createdAt: summary.createdAt,
              updatedAt: summary.updatedAt,
            );
          },
        );

        await tester.pumpWidget(_buildRequesterApp(requestsRepository: repo));
        await tester.pumpAndSettle();

        // Unfiltered empty state -> "No requests yet" + "New request" action
        expect(find.text('No requests yet'), findsOneWidget);

        // Filtered empty state -> "No requests with this status"
        await tester.tap(
          find.byKey(const Key('request_filter_chip_under_review')),
        );
        await tester.pumpAndSettle();
        expect(find.text('No requests with this status'), findsOneWidget);

        // FAB routes to NewRequestScreen (/requests/new)
        await tester.tap(find.byKey(const Key('new_request_fab')));
        await tester.pumpAndSettle();
        expect(find.byType(NewRequestScreen), findsOneWidget);
        expect(
          find.byKey(const Key('new_request_submit_button')),
          findsOneWidget,
        );
        await tester.pageBack();
        await tester.pumpAndSettle();

        // Switch back to All with 1 item and tap card -> opens /requests/42 detail screen
        returnItemsForAll = true;
        await tester.tap(find.byKey(const Key('request_filter_chip_all')));
        await tester.pumpAndSettle();
        expect(find.text('MR-2026-0042'), findsOneWidget);

        await tester.tap(find.byKey(const Key('request_card_42')));
        await tester.pumpAndSettle();
        expect(find.byType(RequestDetailScreen), findsOneWidget);
        expect(repo.getCalls, <int>[42]);
        expect(
          find.text('Fan blades wobble loudly when switched on.'),
          findsOneWidget,
        );
      },
    );

    testScreenAtRequiredViewports(
      'RequesterHomeScreen populated list renders without overflow',
      buildApp: () => _buildRequesterApp(
        requestsRepository: FakeRequestsRepository(
          onList: ({status, page}) async => PagedResponse<RequestSummary>(
            count: 2,
            next: null,
            previous: null,
            results: <RequestSummary>[
              buildSampleRequestSummary(
                id: 1,
                referenceNo: 'MR-2026-0001',
                title: 'Flickering fluorescent light fixture over laboratory bench row B',
                status: 'under_review',
                priority: 'high',
              ),
              buildSampleRequestSummary(
                id: 2,
                referenceNo: 'MR-2026-0002',
                title: 'Loose stairwell handrail on ground floor landing',
                status: 'completed',
                priority: 'urgent',
                includeRoom: false,
              ),
            ],
          ),
        ),
      ),
      verify: (tester, viewport) async {
        expect(find.text('MR-2026-0001'), findsOneWidget);
        expect(find.text('15 Nov 2026'), findsNWidgets(2));
        expect(find.byKey(const Key('new_request_fab')), findsOneWidget);
      },
    );

    testScreenAtRequiredViewports(
      'RequesterHomeScreen initial ErrorState renders without overflow',
      buildApp: () {
        final failingRepo = FakeRequestsRepository(
          onList: ({status, page}) async => throw ApiException(
            statusCode: null,
            code: ApiException.networkErrorCode,
            message: ApiException.networkErrorMessage,
          ),
        );
        return Builder(
          builder: (context) =>
              _buildRequesterApp(requestsRepository: failingRepo),
        );
      },
      verify: (tester, viewport) async {
        expect(find.text(ApiException.networkErrorMessage), findsOneWidget);
        expect(find.text('Retry'), findsOneWidget);
      },
    );

    test('RequestsListController calls repository once on failed first load (no automatic retry)', () async {
      final failingRepo = FakeRequestsRepository(
        onList: ({status, page}) async => throw ApiException(
          statusCode: 503,
          code: 'unavailable',
          message: 'Service unavailable.',
        ),
      );
      final container = ProviderContainer(
        overrides: [requestsRepositoryProvider.overrideWithValue(failingRepo)],
      );
      addTearDown(container.dispose);

      await expectLater(
        container.read(requestsListControllerProvider.future),
        throwsA(isA<ApiException>()),
      );
      expect(failingRepo.listCalls, hasLength(1));
    });
  });
}

import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:campusfix/app.dart';
import 'package:campusfix/core/network/api_exception.dart';
import 'package:campusfix/core/network/paged_response.dart';
import 'package:campusfix/core/router/app_router.dart';
import 'package:campusfix/core/theme/app_theme.dart';
import 'package:campusfix/core/widgets/offline_banner.dart';
import 'package:campusfix/core/widgets/photo_picker.dart';
import 'package:campusfix/core/widgets/primary_button.dart';
import 'package:campusfix/core/widgets/request_card.dart';
import 'package:campusfix/core/widgets/request_photo_gallery.dart';
import 'package:campusfix/core/widgets/skeleton_list.dart';
import 'package:campusfix/features/auth/application/session_controller.dart';
import 'package:campusfix/features/auth/application/session_state.dart';
import 'package:campusfix/features/auth/data/auth_repository.dart';
import 'package:campusfix/features/auth/data/session_storage.dart';
import 'package:campusfix/features/auth/domain/auth_user.dart';
import 'package:campusfix/features/auth/presentation/admin_notice_screen.dart';
import 'package:campusfix/features/auth/presentation/role_shells.dart';
import 'package:campusfix/features/requests/data/requests_repository.dart';
import 'package:campusfix/features/requests/domain/request_models.dart';
import 'package:campusfix/features/requests/presentation/request_detail_screen.dart';
import 'package:campusfix/features/technician/application/technician_jobs_controller.dart';
import 'package:campusfix/features/technician/presentation/technician_jobs_screen.dart';
import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../helpers/pump_app.dart';
import '../auth/auth_fakes.dart';

final Uint8List _kTransparentPng = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z/C/HgAGgwJ/lK3Q6wAAAABJRU5ErkJggg==',
);

final DateTime _kFixedNow = DateTime.utc(2026, 11, 29, 10, 0, 0);

class _FakeGalleryImageRenderer implements GalleryImageRenderer {
  const _FakeGalleryImageRenderer();

  @override
  Widget buildImage({
    required BuildContext context,
    required String imageUrl,
    required BoxFit fit,
    required WidgetBuilder onError,
  }) {
    if (imageUrl.trim().isEmpty) {
      return onError(context);
    }
    return Image.memory(_kTransparentPng, fit: fit);
  }
}

class _FixedConnectivitySource implements ConnectivitySource {
  const _FixedConnectivitySource(this.results);

  final List<ConnectivityResult> results;

  @override
  Future<List<ConnectivityResult>> checkConnectivity() async => results;

  @override
  Stream<List<ConnectivityResult>> get onConnectivityChanged =>
      const Stream<List<ConnectivityResult>>.empty();
}

class _FixedSessionController extends SessionController {
  _FixedSessionController(this._fixedState);

  final SessionState _fixedState;

  @override
  SessionState build() => _fixedState;
}

class _FakeTechnicianRequestsRepository implements RequestsRepository {
  _FakeTechnicianRequestsRepository({
    this.onList,
    this.onListFromUrl,
    this.onGet,
  });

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
  final List<String> listFromUrlCalls = <String>[];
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
    final handler = onList;
    if (handler != null) {
      return handler(status: effectiveStatus, page: page);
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
    listFromUrlCalls.add(nextUrl);
    final handler = onListFromUrl;
    if (handler != null) {
      return handler(nextUrl);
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
    final handler = onGet;
    if (handler != null) {
      return handler(id);
    }
    throw ApiException(
      statusCode: 404,
      code: 'not_found',
      message: 'Not found.',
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

AuthUser _technicianAuthUser({int id = 2}) {
  return buildTestUser(
    id: id,
    email: 'tech1@campusfix.test',
    firstName: 'Marco',
    lastName: 'Santos',
    role: 'technician',
  );
}

RequestUserBrief _requesterBrief({
  int id = 11,
  String fullName = 'Andrea Cruz',
  String email = 'requester1@campusfix.test',
}) {
  return RequestUserBrief(
    id: id,
    email: email,
    firstName: fullName.split(' ').first,
    lastName: fullName.split(' ').last,
    fullName: fullName,
    role: UserRole.requester,
    rawRole: 'requester',
  );
}

RequestUserBrief _technicianBrief({int id = 2}) {
  return const RequestUserBrief(
    id: 2,
    email: 'tech1@campusfix.test',
    firstName: 'Marco',
    lastName: 'Santos',
    fullName: 'Marco Santos',
    role: UserRole.technician,
    rawRole: 'technician',
  );
}

RequestSummary _buildJobSummary({
  required int id,
  required String status,
  required DateTime createdAt,
  String priority = 'high',
  String? title,
  String requesterName = 'Andrea Cruz',
  String buildingName = 'Science Complex',
  String buildingCode = 'SCI',
  String? roomName = 'Lab 204',
  String floor = '2F',
}) {
  return RequestSummary(
    id: id,
    referenceNo: 'MR-2026-${id.toString().padLeft(4, '0')}',
    title: title ?? 'Repair AC unit #$id',
    status: status,
    priority: priority,
    category: const Category(id: 1, name: 'Electrical'),
    building: Building(id: 2, name: buildingName, code: buildingCode),
    room: roomName == null
        ? null
        : Room(
            id: 5,
            building: 2,
            buildingName: buildingName,
            buildingCode: buildingCode,
            name: roomName,
            floor: floor,
          ),
    requester: _requesterBrief(fullName: requesterName),
    technician: _technicianBrief(id: 2),
    createdAt: createdAt,
    updatedAt: createdAt,
  );
}

RequestDetail _buildJobDetail({
  int id = 42,
  String status = 'in_progress',
  String priority = 'urgent',
  List<String> availableActions = const <String>[
    'complete',
    'add_note',
    'add_photo',
  ],
}) {
  final created = _kFixedNow.subtract(const Duration(hours: 5));
  return RequestDetail(
    id: id,
    referenceNo: 'MR-2026-${id.toString().padLeft(4, '0')}',
    title: 'Main circuit breaker tripping repeatedly in Chemistry Lab',
    description: 'Breaker panel B3 trips whenever fume hoods and bench outlets run simultaneously.',
    status: status,
    priority: priority,
    category: const Category(id: 1, name: 'Electrical'),
    building: const Building(id: 2, name: 'Science Complex', code: 'SCI'),
    room: const Room(
      id: 5,
      building: 2,
      buildingName: 'Science Complex',
      buildingCode: 'SCI',
      name: 'Chem Lab 204',
      floor: '2F',
    ),
    requester: _requesterBrief(
      fullName: 'Andrea Cruz',
      email: 'requester1@campusfix.test',
    ),
    technician: _technicianBrief(),
    assignedBy: const RequestUserBrief(
      id: 1,
      email: 'admin@campusfix.test',
      firstName: 'Elena',
      lastName: 'Soriano',
      fullName: 'Elena Soriano',
      role: UserRole.admin,
      rawRole: 'admin',
    ),
    reviewNote: 'Inspect breaker load before afternoon laboratory class.',
    completionNotes: '',
    assignedAt: created.add(const Duration(hours: 1)),
    startedAt: created.add(const Duration(hours: 2)),
    completedAt: null,
    closedAt: null,
    acknowledgedAt: null,
    createdAt: created,
    updatedAt: created.add(const Duration(hours: 2)),
    attachments: <RequestAttachment>[
      RequestAttachment(
        id: 201,
        request: id,
        kind: AttachmentKind.evidence,
        fileUrl: 'http://localhost:8000/media/evidence_201.jpg',
        uploadedBy: _requesterBrief(),
        createdAt: created,
      ),
      RequestAttachment(
        id: 202,
        request: id,
        kind: AttachmentKind.before,
        fileUrl: 'http://localhost:8000/media/before_202.jpg',
        uploadedBy: _technicianBrief(),
        createdAt: created.add(const Duration(hours: 2)),
      ),
    ],
    workLogs: <WorkLogItem>[
      WorkLogItem(
        id: 301,
        request: id,
        technician: _technicianBrief(),
        notes: 'Isolated sub-panel B3 and measured 28A peak draw on circuit 4.',
        createdAt: created.add(const Duration(hours: 3)),
      ),
    ],
    statusHistory: <StatusHistoryEntry>[
      StatusHistoryEntry(
        id: 401,
        request: id,
        fromStatus: '',
        toStatus: 'submitted',
        changedBy: _requesterBrief(),
        note: 'Initial submission.',
        createdAt: created,
      ),
      StatusHistoryEntry(
        id: 402,
        request: id,
        fromStatus: 'assigned',
        toStatus: 'in_progress',
        changedBy: _technicianBrief(),
        note: 'Started on-site inspection.',
        createdAt: created.add(const Duration(hours: 2)),
      ),
    ],
    availableActions: availableActions,
  );
}

Widget _wrapWithProviders({
  required Widget child,
  required RequestsRepository repository,
  SessionState? sessionState,
  List<ConnectivityResult> connectivity = const <ConnectivityResult>[
    ConnectivityResult.wifi,
  ],
}) {
  final effectiveSession =
      sessionState ?? SessionAuthenticated(user: _technicianAuthUser());
  return ProviderScope(
    overrides: [
      requestsRepositoryProvider.overrideWithValue(repository),
      sessionControllerProvider.overrideWith(
        () => _FixedSessionController(effectiveSession),
      ),
      technicianNowProvider.overrideWithValue(() => _kFixedNow),
      connectivitySourceProvider.overrideWithValue(
        _FixedConnectivitySource(connectivity),
      ),
      galleryImageRendererProvider.overrideWithValue(
        const _FakeGalleryImageRenderer(),
      ),
    ],
    child: MaterialApp(theme: AppTheme.light, home: child),
  );
}

void main() {
  setUpAll(configureOfflineTestEnvironment);

  group('TechnicianJobsController tab filtering and Done server-side pagination', () {
    test('queries single status for Assigned and In progress, and status=completed,closed with single-stream server pagination for Done', () async {
      final repo = _FakeTechnicianRequestsRepository(
        onList: ({status, page}) async {
          switch (status) {
            case 'assigned':
              return PagedResponse<RequestSummary>(
                count: 1,
                next: null,
                previous: null,
                results: <RequestSummary>[
                  _buildJobSummary(
                    id: 10,
                    status: 'assigned',
                    createdAt: DateTime.utc(2026, 11, 29, 9, 0),
                  ),
                ],
              );
            case 'in_progress':
              return PagedResponse<RequestSummary>(
                count: 1,
                next: null,
                previous: null,
                results: <RequestSummary>[
                  _buildJobSummary(
                    id: 20,
                    status: 'in_progress',
                    createdAt: DateTime.utc(2026, 11, 29, 8, 0),
                  ),
                ],
              );
            case 'completed,closed':
              return PagedResponse<RequestSummary>(
                count: 5,
                next:
                    'http://localhost:8000/api/v1/requests/?page=2&status=completed%2Cclosed',
                previous: null,
                results: <RequestSummary>[
                  _buildJobSummary(
                    id: 101,
                    status: 'completed',
                    createdAt: DateTime.utc(2026, 11, 29, 9, 30),
                  ),
                  _buildJobSummary(
                    id: 201,
                    status: 'closed',
                    createdAt: DateTime.utc(2026, 11, 28, 15, 0),
                  ),
                  _buildJobSummary(
                    id: 102,
                    status: 'completed',
                    createdAt: DateTime.utc(2026, 11, 27, 12, 0),
                  ),
                ],
              );
            default:
              fail('Unexpected status filter: $status');
          }
        },
        onListFromUrl: (nextUrl) async {
          if (nextUrl.contains('page=2')) {
            return PagedResponse<RequestSummary>(
              count: 5,
              next:
                  'http://localhost:8000/api/v1/requests/?page=3&status=completed%2Cclosed',
              previous: null,
              results: <RequestSummary>[
                _buildJobSummary(
                  id: 202,
                  status: 'closed',
                  createdAt: DateTime.utc(2026, 11, 26, 10, 0),
                ),
              ],
            );
          }
          if (nextUrl.contains('page=3')) {
            return PagedResponse<RequestSummary>(
              count: 5,
              next: null,
              previous: null,
              results: <RequestSummary>[
                _buildJobSummary(
                  id: 103,
                  status: 'completed',
                  createdAt: DateTime.utc(2026, 11, 25, 18, 0),
                ),
              ],
            );
          }
          fail('Unexpected pagination URL: $nextUrl');
        },
      );

      final container = ProviderContainer(
        overrides: [
          requestsRepositoryProvider.overrideWithValue(repo),
          sessionControllerProvider.overrideWith(
            () => _FixedSessionController(
              SessionAuthenticated(user: _technicianAuthUser()),
            ),
          ),
        ],
      );
      addTearDown(container.dispose);

      // 1. Default tab is Assigned -> requests/?status=assigned&page=1
      final assignedState = await container.read(
        technicianJobsControllerProvider.future,
      );
      expect(assignedState.selectedTab, TechnicianJobTab.assigned);
      expect(assignedState.items.map((e) => e.id), <int>[10]);
      expect(repo.listCalls.last, (status: 'assigned', page: 1));

      // 2. Switch to In progress -> requests/?status=in_progress&page=1
      container
          .read(selectedTechnicianJobTabProvider.notifier)
          .select(TechnicianJobTab.inProgress);
      final inProgressState = await container.read(
        technicianJobsControllerProvider.future,
      );
      expect(inProgressState.selectedTab, TechnicianJobTab.inProgress);
      expect(inProgressState.items.map((e) => e.id), <int>[20]);
      expect(repo.listCalls.last, (status: 'in_progress', page: 1));

      // 3. Switch to Done -> single server-paginated query requests/?status=completed,closed&page=1
      container
          .read(selectedTechnicianJobTabProvider.notifier)
          .select(TechnicianJobTab.done);
      final donePage1 = await container.read(
        technicianJobsControllerProvider.future,
      );
      expect(repo.listCalls.last, (status: 'completed,closed', page: 1));
      expect(donePage1.totalCount, 5);
      expect(donePage1.hasMore, isTrue);
      expect(donePage1.items.map((e) => e.id), <int>[101, 201, 102]);

      // 4. First loadMore on Done -> follows nextUrl for page 2
      await container
          .read(technicianJobsControllerProvider.notifier)
          .loadMore();
      final donePage2 = container
          .read(technicianJobsControllerProvider)
          .requireValue;
      expect(donePage2.hasMore, isTrue);
      expect(donePage2.nextUrl, contains('page=3'));
      expect(donePage2.items.map((e) => e.id), <int>[101, 201, 102, 202]);

      // 5. Second loadMore on Done -> follows nextUrl for page 3 and exhausts stream
      final callsBeforePage3 = repo.listFromUrlCalls.length;
      await container
          .read(technicianJobsControllerProvider.notifier)
          .loadMore();
      expect(repo.listFromUrlCalls.length, callsBeforePage3 + 1);
      expect(repo.listFromUrlCalls.last, contains('page=3'));

      final doneAll = container
          .read(technicianJobsControllerProvider)
          .requireValue;
      expect(doneAll.hasMore, isFalse);
      expect(doneAll.items.map((e) => e.id), <int>[101, 201, 102, 202, 103]);

      // 6. Calling loadMore again when stream is exhausted makes 0 extra calls.
      await container
          .read(technicianJobsControllerProvider.notifier)
          .loadMore();
      expect(repo.listFromUrlCalls.length, callsBeforePage3 + 1);
    });
  });

  group('TechnicianJobsScreen UI states, cards, and empty states per tab', () {
    testWidgets(
      'displays RequestCard with requester name and relative age, skeleton, offline banner, and distinct empty state per tab',
      (tester) async {
        configureOfflineTestEnvironment();
        final assignedCompleter = Completer<PagedResponse<RequestSummary>>();

        var assignedResults = <RequestSummary>[
          _buildJobSummary(
            id: 51,
            status: 'assigned',
            requesterName: 'Patricia Lim',
            createdAt: _kFixedNow.subtract(const Duration(hours: 3)),
          ),
        ];

        var firstAssignedLoad = true;
        final repo = _FakeTechnicianRequestsRepository(
          onList: ({status, page}) {
            if (status == 'assigned' && firstAssignedLoad) {
              firstAssignedLoad = false;
              return assignedCompleter.future;
            }
            if (status == 'assigned') {
              return Future<PagedResponse<RequestSummary>>.value(
                PagedResponse<RequestSummary>(
                  count: assignedResults.length,
                  next: null,
                  previous: null,
                  results: assignedResults,
                ),
              );
            }
            // Empty for in_progress, completed, and closed.
            return Future<PagedResponse<RequestSummary>>.value(
              PagedResponse<RequestSummary>(
                count: 0,
                next: null,
                previous: null,
                results: const <RequestSummary>[],
              ),
            );
          },
        );

        await tester.pumpWidget(
          _wrapWithProviders(
            repository: repo,
            connectivity: const <ConnectivityResult>[ConnectivityResult.none],
            child: const TechnicianJobsScreen(),
          ),
        );
        await tester.pump();

        // Loading skeleton + OfflineBanner visible while page 1 is in flight.
        expect(find.byType(SkeletonList), findsOneWidget);
        expect(find.text('No internet connection'), findsOneWidget);

        assignedCompleter.complete(
          PagedResponse<RequestSummary>(
            count: assignedResults.length,
            next: null,
            previous: null,
            results: assignedResults,
          ),
        );
        await tester.pumpAndSettle();

        // Populated Assigned tab shows RequestCard with requester name and relative age.
        expect(find.byType(RequestCard), findsOneWidget);
        expect(find.text('MR-2026-0051'), findsOneWidget);
        expect(find.text('Patricia Lim'), findsOneWidget);
        expect(find.text('3h ago'), findsOneWidget);

        // Switch to In progress -> shows In progress empty state.
        await tester.tap(find.byKey(const Key('technician_tab_in_progress')));
        await tester.pumpAndSettle();
        expect(find.text('No jobs in progress'), findsOneWidget);

        // Switch to Done -> shows Done empty state.
        await tester.tap(find.byKey(const Key('technician_tab_done')));
        await tester.pumpAndSettle();
        expect(find.text('No completed jobs yet'), findsOneWidget);

        // Switch back to Assigned after jobs cleared -> shows Assigned empty state.
        assignedResults = const <RequestSummary>[];
        await tester.tap(find.byKey(const Key('technician_tab_assigned')));
        await tester.pumpAndSettle();
        expect(find.text('No assigned jobs right now'), findsOneWidget);
      },
    );

    testWidgets(
      'renders ErrorState with server message and recovers on Retry',
      (tester) async {
        configureOfflineTestEnvironment();
        var shouldFail = true;
        final repo = _FakeTechnicianRequestsRepository(
          onList: ({status, page}) async {
            if (shouldFail) {
              throw ApiException(
                statusCode: 503,
                code: 'server_unavailable',
                message: 'Maintenance service temporarily unavailable.',
              );
            }
            return PagedResponse<RequestSummary>(
              count: 1,
              next: null,
              previous: null,
              results: <RequestSummary>[
                _buildJobSummary(
                  id: 77,
                  status: 'assigned',
                  requesterName: 'Miguel Garcia',
                  createdAt: _kFixedNow.subtract(const Duration(minutes: 25)),
                ),
              ],
            );
          },
        );

        await tester.pumpWidget(
          _wrapWithProviders(
            repository: repo,
            child: const TechnicianJobsScreen(),
          ),
        );
        await tester.pumpAndSettle();

        expect(
          find.text('Maintenance service temporarily unavailable.'),
          findsOneWidget,
        );
        expect(repo.listCalls, hasLength(1));

        shouldFail = false;
        await tester.tap(find.text('Retry'));
        await tester.pumpAndSettle();

        expect(repo.listCalls, hasLength(2));

        expect(find.text('MR-2026-0077'), findsOneWidget);
        expect(find.text('Miguel Garcia'), findsOneWidget);
        expect(find.text('25m ago'), findsOneWidget);
      },
    );
  });

  group('Technician RequestDetailScreen (available_actions & 404)', () {
    testWidgets(
      'tapping a job opens RequestDetailScreen showing requester, location, photos, timeline, work logs, and buttons strictly from available_actions',
      (tester) async {
        configureOfflineTestEnvironment();
        final detail = _buildJobDetail(
          id: 42,
          status: 'in_progress',
          availableActions: const <String>[
            'complete',
            'add_note',
            'add_photo',
            // Even if an unexpected requester token appeared, technicians must never see it.
            'edit',
          ],
        );
        final repo = _FakeTechnicianRequestsRepository(
          onList: ({status, page}) async => PagedResponse<RequestSummary>(
            count: 1,
            next: null,
            previous: null,
            results: <RequestSummary>[
              _buildJobSummary(
                id: 42,
                status: 'assigned',
                requesterName: 'Andrea Cruz',
                createdAt: _kFixedNow.subtract(const Duration(days: 2)),
              ),
            ],
          ),
          onGet: (id) async => detail,
        );

        await tester.pumpWidget(
          _wrapWithProviders(
            repository: repo,
            child: const TechnicianJobsScreen(),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('2d ago'), findsOneWidget);
        await tester.tap(find.byKey(const Key('technician_job_card_42')));
        await tester.pumpAndSettle();

        expect(find.byType(RequestDetailScreen), findsOneWidget);
        expect(find.text('MR-2026-0042'), findsNWidgets(2));

        // Technician buttons come strictly from available_actions (live in M10).
        final completeBtn = tester.widget<PrimaryButton>(
          find.byKey(const Key('request_action_complete')),
        );
        expect(completeBtn.onPressed, isNotNull);

        final addNoteBtn = tester.widget<ButtonStyleButton>(
          find.byKey(const Key('request_action_add_note')),
        );
        expect(addNoteBtn.onPressed, isNotNull);

        final addPhotoBtn = tester.widget<ButtonStyleButton>(
          find.byKey(const Key('request_action_add_photo')),
        );
        expect(addPhotoBtn.onPressed, isNotNull);

        expect(find.byKey(const Key('request_action_start')), findsNothing);
        expect(find.byKey(const Key('request_action_edit')), findsNothing);
        expect(find.text('Available in the next update'), findsNothing);

        // Scroll through location/requester, description, photos (Evidence/Before/After), timeline, and work logs.
        await tester.scrollUntilVisible(
          find.byKey(const Key('photo_gallery_section_evidence')),
          200,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.pumpAndSettle();
        expect(
          find.byKey(const Key('photo_gallery_section_evidence')),
          findsOneWidget,
        );
        expect(
          find.byKey(const Key('photo_gallery_section_before')),
          findsOneWidget,
        );
        expect(
          find.byKey(const Key('photo_gallery_section_after')),
          findsOneWidget,
        );

        await tester.scrollUntilVisible(
          find.text('Work logs'),
          240,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.pumpAndSettle();

        expect(
          find.text(
            'Isolated sub-panel B3 and measured 28A peak draw on circuit 4.',
          ),
          findsOneWidget,
        );
      },
    );

    testWidgets(
      'renders Start work on assigned job and hides actions when available_actions is empty',
      (tester) async {
        configureOfflineTestEnvironment();
        var actions = <String>['start'];
        final repo = _FakeTechnicianRequestsRepository(
          onGet: (id) async => _buildJobDetail(
            id: id,
            status: 'assigned',
            availableActions: actions,
          ),
        );

        await tester.pumpWidget(
          _wrapWithProviders(
            repository: repo,
            child: const RequestDetailScreen(requestId: 88),
          ),
        );
        await tester.pumpAndSettle();

        final startBtn = tester.widget<PrimaryButton>(
          find.byKey(const Key('request_action_start')),
        );
        expect(startBtn.onPressed, isNotNull);

        // When server returns empty available_actions, client never computes buttons from status.
        actions = const <String>[];
        await tester.drag(find.byType(ListView), const Offset(0, 320));
        await tester.pumpAndSettle();

        expect(find.byKey(const Key('request_action_start')), findsNothing);
      },
    );

    testWidgets(
      '404 shows friendly Request not found screen with Back to jobs for technicians',
      (tester) async {
        configureOfflineTestEnvironment();
        final repo = _FakeTechnicianRequestsRepository(
          onGet: (_) async => throw ApiException(
            statusCode: 404,
            code: 'not_found',
            message: 'Not found.',
          ),
        );

        await tester.pumpWidget(
          _wrapWithProviders(
            repository: repo,
            child: const RequestDetailScreen(requestId: 999),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('Request not found'), findsOneWidget);
        expect(find.text('Back to jobs'), findsOneWidget);
      },
    );
  });

  group('Technician role routing and route isolation', () {
    testWidgets(
      'technician lands on TechnicianJobsScreen, can open /requests/:id, and is blocked from /requests/new and /requester/*',
      (tester) async {
        configureOfflineTestEnvironment();
        final storage = SessionStorage.inMemory(
          initialValues: const <String, String>{
            SessionStorage.tokenKey: 'tok_tech_m9',
            SessionStorage.expiresAtKey: kValidFutureExpiry,
          },
        );
        final authRepo = FakeAuthRepository(
          onFetchCurrentUser: () async => _technicianAuthUser(),
        );
        final requestsRepo = _FakeTechnicianRequestsRepository(
          onList: ({status, page}) async => PagedResponse<RequestSummary>(
            count: 1,
            next: null,
            previous: null,
            results: <RequestSummary>[
              _buildJobSummary(
                id: 42,
                status: 'assigned',
                createdAt: _kFixedNow.subtract(const Duration(hours: 1)),
              ),
            ],
          ),
          onGet: (id) async => _buildJobDetail(
            id: id,
            status: 'assigned',
            availableActions: const <String>['start'],
          ),
        );

        late ProviderContainer container;
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              sessionStorageProvider.overrideWithValue(storage),
              authRepositoryProvider.overrideWithValue(authRepo),
              requestsRepositoryProvider.overrideWithValue(requestsRepo),
              technicianNowProvider.overrideWithValue(() => _kFixedNow),
              connectivitySourceProvider.overrideWithValue(
                const _FixedConnectivitySource(<ConnectivityResult>[
                  ConnectivityResult.wifi,
                ]),
              ),
              galleryImageRendererProvider.overrideWithValue(
                const _FakeGalleryImageRenderer(),
              ),
            ],
            child: Builder(
              builder: (context) {
                container = ProviderScope.containerOf(context, listen: false);
                return const CampusFixApp();
              },
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.byType(TechnicianShell), findsOneWidget);
        expect(find.byType(TechnicianJobsScreen), findsOneWidget);
        expect(find.text('My Jobs'), findsOneWidget);

        final router = container.read(appRouterProvider);

        // Technician CAN access /requests/42.
        router.go('/requests/42');
        await tester.pumpAndSettle();
        expect(find.byType(RequestDetailScreen), findsOneWidget);
        expect(requestsRepo.getCalls, contains(42));

        // Technician CANNOT access /requests/new (must redirect to /technician/jobs, never parse "new" as an ID!).
        requestsRepo.getCalls.clear();
        router.go(AppRoutes.newRequest);
        await tester.pumpAndSettle();
        expect(find.byType(TechnicianJobsScreen), findsOneWidget);
        expect(requestsRepo.getCalls, isEmpty);

        // Technician CANNOT access /requester/requests or /admin-notice.
        router.go(AppRoutes.requesterRequests);
        await tester.pumpAndSettle();
        expect(find.byType(TechnicianJobsScreen), findsOneWidget);
        expect(find.byType(RequesterShell), findsNothing);

        router.go(AppRoutes.adminNotice);
        await tester.pumpAndSettle();
        expect(find.byType(TechnicianJobsScreen), findsOneWidget);
        expect(find.byType(AdminNoticeScreen), findsNothing);
      },
    );
  });

  group(
    'M9 screens at required mobile viewports (360x640 & 390x844 @ 1.3x)',
    () {
      testScreenAtRequiredViewports(
        'TechnicianJobsScreen populated list renders without overflow',
        buildApp: () {
          final repo = _FakeTechnicianRequestsRepository(
            onList: ({status, page}) async => PagedResponse<RequestSummary>(
              count: 2,
              next: null,
              previous: null,
              results: <RequestSummary>[
                _buildJobSummary(
                  id: 301,
                  status: 'assigned',
                  priority: 'urgent',
                  title: 'Emergency water pipe leak flooding 3rd floor corridor near Engineering Wing',
                  requesterName:
                      'Professor Maria Cristina Dela Cruz-Villanueva',
                  buildingName: 'College of Engineering Main Building',
                  buildingCode: 'ENG',
                  roomName: 'Hydraulics Laboratory 302',
                  floor: '3F',
                  createdAt: _kFixedNow.subtract(const Duration(minutes: 45)),
                ),
                _buildJobSummary(
                  id: 302,
                  status: 'assigned',
                  priority: 'medium',
                  title: 'Replace flickering LED panel in Reading Room',
                  requesterName: 'Andrea Cruz',
                  buildingName: 'University Library',
                  buildingCode: 'LIB',
                  roomName: null,
                  createdAt: _kFixedNow.subtract(const Duration(days: 5)),
                ),
              ],
            ),
          );
          return _wrapWithProviders(
            repository: repo,
            connectivity: const <ConnectivityResult>[ConnectivityResult.none],
            child: const TechnicianJobsScreen(),
          );
        },
      );

      testScreenAtRequiredViewports(
        'TechnicianJobsScreen empty state renders without overflow',
        buildApp: () {
          final repo = _FakeTechnicianRequestsRepository();
          return _wrapWithProviders(
            repository: repo,
            child: const TechnicianJobsScreen(),
          );
        },
      );

      testScreenAtRequiredViewports(
        'Technician RequestDetailScreen with disabled available_actions renders and scrolls without overflow',
        buildApp: () {
          final repo = _FakeTechnicianRequestsRepository(
            onGet: (id) async => _buildJobDetail(
              id: id,
              status: 'in_progress',
              availableActions: const <String>[
                'complete',
                'add_note',
                'add_photo',
              ],
            ),
          );
          return _wrapWithProviders(
            repository: repo,
            child: const RequestDetailScreen(requestId: 42),
          );
        },
        verify: (tester, _) async {
          await tester.scrollUntilVisible(
            find.text('Work logs'),
            240,
            scrollable: find.byType(Scrollable).first,
          );
          await tester.pumpAndSettle();
        },
      );
    },
  );
}

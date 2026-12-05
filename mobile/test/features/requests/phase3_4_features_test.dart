import 'package:campusfix/core/network/paged_response.dart';
import 'package:campusfix/core/theme/app_theme.dart';
import 'package:campusfix/core/widgets/photo_picker.dart';
import 'package:campusfix/core/widgets/request_card.dart';
import 'package:campusfix/core/widgets/sla_pill.dart';
import 'package:campusfix/features/auth/application/session_controller.dart';
import 'package:campusfix/features/auth/application/session_state.dart';
import 'package:campusfix/features/auth/domain/auth_user.dart';
import 'package:campusfix/features/requests/data/lookups_repository.dart';
import 'package:campusfix/features/requests/data/requests_repository.dart';
import 'package:campusfix/features/requests/domain/request_models.dart';
import 'package:campusfix/features/requests/presentation/home_screen.dart';
import 'package:campusfix/features/requests/presentation/request_detail_screen.dart';
import 'package:campusfix/features/technician/presentation/technician_jobs_screen.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

class _StubSessionController extends SessionController {
  _StubSessionController(this._user);

  final AuthUser _user;

  @override
  SessionState build() => SessionAuthenticated(user: _user);
}

class _Phase34LookupsRepo implements LookupsRepository {
  @override
  Future<List<Category>> listCategories() async => const <Category>[
    Category(id: 1, name: 'Electrical'),
    Category(id: 2, name: 'Plumbing'),
  ];

  @override
  Future<List<Building>> listBuildings() async => const <Building>[
    Building(id: 10, name: 'Science Hall', code: 'SCI'),
    Building(id: 11, name: 'Main Library', code: 'LIB'),
  ];

  @override
  Future<List<Room>> listRooms({required int buildingId}) async =>
      const <Room>[];
}

class _RecordedListCall {
  const _RecordedListCall({
    this.status,
    this.search,
    this.priority,
    this.categoryId,
    this.buildingId,
    required this.overdueOnly,
    this.ordering,
    this.page,
  });

  final String? status;
  final String? search;
  final String? priority;
  final int? categoryId;
  final int? buildingId;
  final bool overdueOnly;
  final String? ordering;
  final int? page;
}

class _Phase34RequestsRepo implements RequestsRepository {
  _Phase34RequestsRepo({required this.detail, this.summaryItems = const []});

  RequestDetail detail;
  final List<RequestSummary> summaryItems;

  final List<_RecordedListCall> listCalls = <_RecordedListCall>[];
  final List<({int id, String? note, int? rating, String? ratingFeedback})>
  ackCalls =
      <({int id, String? note, int? rating, String? ratingFeedback})>[];
  final List<String> createdComments = <String>[];
  final List<({int commentId, String body})> updatedComments =
      <({int commentId, String body})>[];
  final List<int> deletedComments = <int>[];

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
    listCalls.add(
      _RecordedListCall(
        status: resolveRequestStatusQuery(status: status, statuses: statuses),
        search: search,
        priority: priority,
        categoryId: categoryId,
        buildingId: buildingId,
        overdueOnly: overdueOnly,
        ordering: ordering,
        page: page,
      ),
    );
    return PagedResponse<RequestSummary>(
      count: summaryItems.length,
      next: null,
      previous: null,
      results: summaryItems,
    );
  }

  @override
  Future<PagedResponse<RequestSummary>> listFromUrl(String nextUrl) => list();

  @override
  Future<RequestDetail> get(int id) async => detail;

  @override
  Future<RequestDetail> acknowledge({
    required int id,
    String? note,
    int? rating,
    String? ratingFeedback,
  }) async {
    ackCalls.add((
      id: id,
      note: note,
      rating: rating,
      ratingFeedback: ratingFeedback,
    ));
    detail = _cloneDetail(
      detail,
      status: 'closed',
      rating: rating,
      ratingFeedback: ratingFeedback ?? '',
      ratedAt: rating != null ? DateTime.utc(2026, 12, 5, 10, 0) : null,
      availableActions: const <String>[],
    );
    return detail;
  }

  @override
  Future<RequestComment> createComment({
    required int requestId,
    required String body,
  }) async {
    createdComments.add(body);
    final created = RequestComment(
      id: 900 + createdComments.length,
      authorId: 1,
      authorName: 'Ana Cruz',
      authorRole: 'requester',
      body: body,
      createdAt: DateTime.utc(2026, 12, 5, 9, 0),
      updatedAt: DateTime.utc(2026, 12, 5, 9, 0),
      isEdited: false,
      canEdit: true,
      canDelete: true,
    );
    detail = _cloneDetail(
      detail,
      comments: <RequestComment>[...detail.comments, created],
    );
    return created;
  }

  @override
  Future<RequestComment> updateComment({
    required int requestId,
    required int commentId,
    required String body,
  }) async {
    updatedComments.add((commentId: commentId, body: body));
    RequestComment? updated;
    final nextComments = <RequestComment>[
      for (final c in detail.comments)
        if (c.id == commentId)
          updated = RequestComment(
            id: c.id,
            authorId: c.authorId,
            authorName: c.authorName,
            authorRole: c.authorRole,
            body: body,
            createdAt: c.createdAt,
            updatedAt: c.createdAt.add(const Duration(minutes: 5)),
            isEdited: true,
            canEdit: c.canEdit,
            canDelete: c.canDelete,
          )
        else
          c,
    ];
    detail = _cloneDetail(detail, comments: nextComments);
    return updated!;
  }

  @override
  Future<void> deleteComment({
    required int requestId,
    required int commentId,
  }) async {
    deletedComments.add(commentId);
    detail = _cloneDetail(
      detail,
      comments: <RequestComment>[
        for (final c in detail.comments)
          if (c.id != commentId) c,
      ],
    );
  }

  @override
  Future<RequestDetail> create(CreateRequestInput input) =>
      throw UnimplementedError();

  @override
  Future<RequestDetail> update({
    required int id,
    required Map<String, Object?> fields,
  }) => throw UnimplementedError();

  @override
  Future<RequestDetail> cancelRequest(int id, {required String reason}) =>
      throw UnimplementedError();

  @override
  Future<RequestDetail> reopenRequest(int id, {required String reason}) =>
      throw UnimplementedError();

  @override
  Future<RequestDetail> startWork({required int id, String? note}) =>
      throw UnimplementedError();

  @override
  Future<WorkLogItem> addWorkLog({required int id, required String notes}) =>
      throw UnimplementedError();

  @override
  Future<WorkLogItem> updateWorkLog({
    required int requestId,
    required int logId,
    required String notes,
  }) => throw UnimplementedError();

  @override
  Future<void> deleteWorkLog({required int requestId, required int logId}) =>
      throw UnimplementedError();

  @override
  Future<RequestDetail> completeWork({
    required int id,
    required String completionNotes,
  }) => throw UnimplementedError();

  @override
  Future<RequestAttachment> uploadAttachment({
    required int requestId,
    required PickedPhoto photo,
    required String kind,
  }) => throw UnimplementedError();

  @override
  Future<void> deleteAttachment({
    required int requestId,
    required int attachmentId,
  }) => throw UnimplementedError();
}

const AuthUser _requesterUser = AuthUser(
  id: 1,
  email: 'ana@campusfix.test',
  firstName: 'Ana',
  lastName: 'Cruz',
  role: UserRole.requester,
  rawRole: 'requester',
  phone: '',
  department: 'Science',
);

const AuthUser _techUser = AuthUser(
  id: 2,
  email: 'ramon@campusfix.test',
  firstName: 'Ramon',
  lastName: 'Santos',
  role: UserRole.technician,
  rawRole: 'technician',
  phone: '',
  department: 'Facilities',
);

RequestDetail _sampleDetail({
  String status = 'completed',
  String? slaState = 'overdue',
  int? rating,
  String ratingFeedback = '',
  DateTime? ratedAt,
  List<RequestComment> comments = const <RequestComment>[],
  List<String> availableActions = const <String>['acknowledge'],
}) {
  final created = DateTime.utc(2026, 12, 1, 8, 0);
  return RequestDetail(
    id: 42,
    referenceNo: 'MR-2026-0042',
    title: 'Ceiling light flickering in Lab 101',
    description: 'Two fluorescent tubes buzz and flicker.',
    status: status,
    priority: 'urgent',
    category: const Category(id: 1, name: 'Electrical'),
    building: const Building(id: 10, name: 'Science Hall', code: 'SCI'),
    room: const Room(
      id: 5,
      building: 10,
      buildingName: 'Science Hall',
      buildingCode: 'SCI',
      name: 'Lab 101',
      floor: '1F',
    ),
    requester: const RequestUserBrief(
      id: 1,
      email: 'ana@campusfix.test',
      firstName: 'Ana',
      lastName: 'Cruz',
      fullName: 'Ana Cruz',
      role: UserRole.requester,
      rawRole: 'requester',
    ),
    technician: const RequestUserBrief(
      id: 2,
      email: 'ramon@campusfix.test',
      firstName: 'Ramon',
      lastName: 'Santos',
      fullName: 'Ramon Santos',
      role: UserRole.technician,
      rawRole: 'technician',
    ),
    assignedBy: null,
    reviewNote: '',
    completionNotes: 'Replaced ballast.',
    assignedAt: created.add(const Duration(hours: 1)),
    startedAt: created.add(const Duration(hours: 2)),
    completedAt: created.add(const Duration(hours: 3)),
    closedAt: null,
    acknowledgedAt: null,
    slaDueAt: created.add(const Duration(hours: 4)),
    slaState: slaState,
    rating: rating,
    ratingFeedback: ratingFeedback,
    ratedAt: ratedAt,
    createdAt: created,
    updatedAt: created.add(const Duration(hours: 3)),
    comments: comments,
    availableActions: availableActions,
  );
}

RequestDetail _cloneDetail(
  RequestDetail base, {
  String? status,
  int? rating,
  String? ratingFeedback,
  DateTime? ratedAt,
  List<RequestComment>? comments,
  List<String>? availableActions,
}) {
  return RequestDetail(
    id: base.id,
    referenceNo: base.referenceNo,
    title: base.title,
    description: base.description,
    status: status ?? base.status,
    priority: base.priority,
    category: base.category,
    building: base.building,
    room: base.room,
    requester: base.requester,
    technician: base.technician,
    assignedBy: base.assignedBy,
    reviewNote: base.reviewNote,
    completionNotes: base.completionNotes,
    assignedAt: base.assignedAt,
    startedAt: base.startedAt,
    completedAt: base.completedAt,
    closedAt: base.closedAt,
    acknowledgedAt: base.acknowledgedAt,
    slaDueAt: base.slaDueAt,
    slaState: base.slaState,
    rating: rating ?? base.rating,
    ratingFeedback: ratingFeedback ?? base.ratingFeedback,
    ratedAt: ratedAt ?? base.ratedAt,
    createdAt: base.createdAt,
    updatedAt: base.updatedAt,
    comments: comments ?? base.comments,
    availableActions: availableActions ?? base.availableActions,
  );
}

RequestSummary _sampleSummary({String? slaState = 'overdue'}) {
  final created = DateTime.utc(2026, 12, 1, 8, 0);
  return RequestSummary(
    id: 42,
    referenceNo: 'MR-2026-0042',
    title: 'Ceiling light flickering in Lab 101',
    status: 'in_progress',
    priority: 'urgent',
    category: const Category(id: 1, name: 'Electrical'),
    building: const Building(id: 10, name: 'Science Hall', code: 'SCI'),
    room: null,
    requester: const RequestUserBrief(
      id: 1,
      email: 'ana@campusfix.test',
      firstName: 'Ana',
      lastName: 'Cruz',
      fullName: 'Ana Cruz',
      role: UserRole.requester,
      rawRole: 'requester',
    ),
    technician: null,
    slaDueAt: created.add(const Duration(hours: 4)),
    slaState: slaState,
    rating: null,
    createdAt: created,
    updatedAt: created,
  );
}

void main() {
  group('Phase 3-4 Mobile: SLA, Search/Filter/Sort, Comments & Rating', () {
    testWidgets('SlaPill hides for not_applicable and renders for overdue', (
      tester,
    ) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light,
          home: Scaffold(
            body: Column(
              children: <Widget>[
                RequestCard(
                  reference: 'MR-2026-0042',
                  title: 'Overdue lamp',
                  locationText: 'Science Hall',
                  categoryName: 'Electrical',
                  slaState: 'overdue',
                  status: 'in_progress',
                  priority: 'urgent',
                  createdAt: DateTime.utc(2026, 12, 1),
                ),
                RequestCard(
                  reference: 'MR-2026-0043',
                  title: 'Cancelled lamp',
                  locationText: 'Science Hall',
                  categoryName: 'Electrical',
                  slaState: 'not_applicable',
                  status: 'cancelled',
                  priority: 'low',
                  createdAt: DateTime.utc(2026, 12, 1),
                ),
              ],
            ),
          ),
        ),
      );

      expect(find.byKey(const Key('sla_pill_overdue')), findsOneWidget);
      expect(find.byType(SlaPill), findsOneWidget);
      expect(find.text('Overdue'), findsOneWidget);
      expect(find.text('Electrical'), findsNWidgets(2));
    });

    testWidgets(
      'Requester Home forwards debounced ?search= and Filter/Sort sheet params',
      (tester) async {
        final repo = _Phase34RequestsRepo(
          detail: _sampleDetail(),
          summaryItems: <RequestSummary>[_sampleSummary()],
        );

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              sessionControllerProvider.overrideWith(
                () => _StubSessionController(_requesterUser),
              ),
              requestsRepositoryProvider.overrideWithValue(repo),
              lookupsRepositoryProvider.overrideWithValue(
                _Phase34LookupsRepo(),
              ),
            ],
            child: MaterialApp(
              theme: AppTheme.light,
              home: const RequesterHomeScreen(),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Enter search text and wait for 350ms debounce
        await tester.enterText(
          find.byKey(const Key('requester_search_field')),
          'ballast',
        );
        await tester.pump(const Duration(milliseconds: 400));
        await tester.pumpAndSettle();
        expect(repo.listCalls.last.search, 'ballast');

        // Open Filter & Sort bottom sheet, toggle Urgent + Overdue + SLA due soonest
        await tester.tap(find.byKey(const Key('requester_filter_button')));
        await tester.pumpAndSettle();

        await tester.tap(find.byKey(const Key('filter_priority_urgent')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('filter_overdue_switch')));
        await tester.pumpAndSettle();
        await tester.scrollUntilVisible(
          find.byKey(const Key('filter_sheet_apply_button')),
          200,
          scrollable: find.byType(Scrollable).last,
        );
        await tester.tap(find.byKey(const Key('filter_sort_sla_due_at')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('filter_sheet_apply_button')));
        await tester.pumpAndSettle();

        final last = repo.listCalls.last;
        expect(last.search, 'ballast');
        expect(last.priority, 'urgent');
        expect(last.overdueOnly, isTrue);
        expect(last.ordering, 'sla_due_at');
        expect(
          find.byKey(const Key('requester_filter_count_badge')),
          findsOneWidget,
        );
        expect(find.text('3'), findsOneWidget);
      },
    );

    testWidgets(
      'Technician Jobs forwards debounced ?search= and preserves tab statuses',
      (tester) async {
        final repo = _Phase34RequestsRepo(
          detail: _sampleDetail(),
          summaryItems: <RequestSummary>[_sampleSummary()],
        );

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              sessionControllerProvider.overrideWith(
                () => _StubSessionController(_techUser),
              ),
              requestsRepositoryProvider.overrideWithValue(repo),
              lookupsRepositoryProvider.overrideWithValue(
                _Phase34LookupsRepo(),
              ),
            ],
            child: MaterialApp(
              theme: AppTheme.light,
              home: const TechnicianJobsScreen(),
            ),
          ),
        );
        await tester.pumpAndSettle();

        await tester.enterText(
          find.byKey(const Key('technician_search_field')),
          'flicker',
        );
        await tester.pump(const Duration(milliseconds: 400));
        await tester.pumpAndSettle();

        expect(repo.listCalls.last.status, 'assigned');
        expect(repo.listCalls.last.search, 'flicker');
      },
    );

    testWidgets(
      'RequestDetailScreen comment CRUD (create, edit, delete) and hides composer on closed',
      (tester) async {
        final repo = _Phase34RequestsRepo(
          detail: _sampleDetail(status: 'in_progress', availableActions: []),
        );

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              sessionControllerProvider.overrideWith(
                () => _StubSessionController(_requesterUser),
              ),
              requestsRepositoryProvider.overrideWithValue(repo),
            ],
            child: MaterialApp(
              theme: AppTheme.light,
              home: const RequestDetailScreen(requestId: 42),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.byKey(const Key('sla_pill_overdue')), findsOneWidget);
        expect(find.byKey(const Key('detail_sla_due_text')), findsOneWidget);

        // Scroll to Discussion composer & post a comment
        await tester.scrollUntilVisible(
          find.byKey(const Key('comment_send_button')),
          300,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.enterText(
          find.byKey(const Key('comment_composer_field')),
          'Please check before 3 PM.',
        );
        await tester.tap(find.byKey(const Key('comment_send_button')));
        await tester.pumpAndSettle();

        expect(repo.createdComments, <String>['Please check before 3 PM.']);
        expect(find.text('Please check before 3 PM.'), findsOneWidget);

        // Edit comment
        await tester.tap(find.byKey(const Key('comment_edit_901')));
        await tester.pumpAndSettle();
        await tester.enterText(
          find.byKey(const Key('edit_comment_field')),
          'Updated: open until 5 PM.',
        );
        await tester.tap(find.byKey(const Key('edit_comment_save_button')));
        await tester.pumpAndSettle();

        expect(repo.updatedComments.single.body, 'Updated: open until 5 PM.');
        expect(find.text('(edited)'), findsOneWidget);

        // Delete comment
        await tester.tap(find.byKey(const Key('comment_delete_901')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('delete_comment_confirm_button')));
        await tester.pumpAndSettle();

        expect(repo.deletedComments, <int>[901]);
        expect(find.text('No comments yet.'), findsOneWidget);
      },
    );

    testWidgets(
      'Acknowledge dialog submits 1-5 star rating and renders read-only rating card + hides composer',
      (tester) async {
        final repo = _Phase34RequestsRepo(
          detail: _sampleDetail(
            status: 'completed',
            availableActions: const <String>['acknowledge'],
          ),
        );

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              sessionControllerProvider.overrideWith(
                () => _StubSessionController(_requesterUser),
              ),
              requestsRepositoryProvider.overrideWithValue(repo),
            ],
            child: MaterialApp(
              theme: AppTheme.light,
              home: const RequestDetailScreen(requestId: 42),
            ),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.byKey(const Key('request_action_acknowledge')));
        await tester.pumpAndSettle();

        // Tap 5th star and enter feedback
        await tester.tap(find.byKey(const Key('acknowledge_star_5')));
        await tester.pumpAndSettle();
        await tester.enterText(
          find.byKey(const Key('acknowledge_rating_feedback_field')),
          'Fast and neat repair!',
        );
        await tester.tap(find.byKey(const Key('acknowledge_confirm_button')));
        await tester.pumpAndSettle();

        expect(repo.ackCalls.single.rating, 5);
        expect(repo.ackCalls.single.ratingFeedback, 'Fast and neat repair!');

        // Scroll to read-only rating card and verify composer is hidden on closed ticket
        await tester.scrollUntilVisible(
          find.byKey(const Key('detail_rating_card')),
          300,
          scrollable: find.byType(Scrollable).first,
        );
        expect(find.text('5 / 5'), findsOneWidget);
        expect(find.text('Fast and neat repair!'), findsOneWidget);
        expect(find.byKey(const Key('comment_composer_field')), findsNothing);
      },
    );

    for (final viewport in const <Size>[Size(360, 640), Size(390, 844)]) {
      testWidgets(
        'Zero overflow at ${viewport.width.toInt()}x${viewport.height.toInt()} @ 1.3x text scale',
        (tester) async {
          tester.view.physicalSize = viewport;
          tester.view.devicePixelRatio = 1.0;
          addTearDown(tester.view.resetPhysicalSize);
          addTearDown(tester.view.resetDevicePixelRatio);

          final repo = _Phase34RequestsRepo(
            detail: _sampleDetail(
              status: 'in_progress',
              slaState: 'overdue',
              rating: 4,
              ratingFeedback: 'Solid repair work.',
              ratedAt: DateTime.utc(2026, 12, 5, 10, 0),
              comments: <RequestComment>[
                RequestComment(
                  id: 1,
                  authorId: 2,
                  authorName: 'Ramon Santos',
                  authorRole: 'technician',
                  body: 'Inspecting the ballast and starter now.',
                  createdAt: DateTime.utc(2026, 12, 5, 8, 0),
                  updatedAt: DateTime.utc(2026, 12, 5, 8, 5),
                  isEdited: true,
                  canEdit: true,
                  canDelete: true,
                ),
              ],
              availableActions: const <String>[],
            ),
            summaryItems: <RequestSummary>[_sampleSummary()],
          );

          await tester.pumpWidget(
            ProviderScope(
              overrides: [
                sessionControllerProvider.overrideWith(
                  () => _StubSessionController(_requesterUser),
                ),
                requestsRepositoryProvider.overrideWithValue(repo),
                lookupsRepositoryProvider.overrideWithValue(
                  _Phase34LookupsRepo(),
                ),
              ],
              child: MaterialApp(
                theme: AppTheme.light,
                builder: (context, child) => MediaQuery(
                  data: MediaQuery.of(
                    context,
                  ).copyWith(textScaler: const TextScaler.linear(1.3)),
                  child: child!,
                ),
                home: const RequesterHomeScreen(),
              ),
            ),
          );
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);

          // Now verify RequestDetailScreen at same viewport + 1.3x scale
          await tester.pumpWidget(
            ProviderScope(
              key: UniqueKey(),
              overrides: [
                sessionControllerProvider.overrideWith(
                  () => _StubSessionController(_requesterUser),
                ),
                requestsRepositoryProvider.overrideWithValue(repo),
              ],
              child: MaterialApp(
                theme: AppTheme.light,
                builder: (context, child) => MediaQuery(
                  data: MediaQuery.of(
                    context,
                  ).copyWith(textScaler: const TextScaler.linear(1.3)),
                  child: child!,
                ),
                home: const RequestDetailScreen(requestId: 42),
              ),
            ),
          );
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
        },
      );
    }
  });
}

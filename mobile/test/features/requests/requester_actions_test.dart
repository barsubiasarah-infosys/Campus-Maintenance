import 'package:campusfix/app.dart';
import 'package:campusfix/core/network/api_exception.dart';
import 'package:campusfix/core/network/paged_response.dart';
import 'package:campusfix/core/theme/app_theme.dart';
import 'package:campusfix/core/widgets/offline_banner.dart';
import 'package:campusfix/core/widgets/photo_picker.dart';
import 'package:campusfix/features/auth/data/auth_repository.dart';
import 'package:campusfix/features/auth/data/session_storage.dart';
import 'package:campusfix/features/requests/application/edit_request_controller.dart';
import 'package:campusfix/features/requests/application/requester_action_errors.dart';
import 'package:campusfix/features/requests/data/lookups_repository.dart';
import 'package:campusfix/features/requests/data/requests_repository.dart';
import 'package:campusfix/features/requests/domain/request_models.dart';
import 'package:campusfix/features/requests/presentation/add_evidence_photos_screen.dart';
import 'package:campusfix/features/requests/presentation/edit_request_screen.dart';
import 'package:campusfix/features/requests/presentation/request_detail_screen.dart';
import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../helpers/pump_app.dart';
import '../auth/auth_fakes.dart';

class _OnlineConnectivitySource implements ConnectivitySource {
  const _OnlineConnectivitySource();

  @override
  Future<List<ConnectivityResult>> checkConnectivity() async =>
      const <ConnectivityResult>[ConnectivityResult.wifi];

  @override
  Stream<List<ConnectivityResult>> get onConnectivityChanged =>
      const Stream<List<ConnectivityResult>>.empty();
}

class _QueuedPhotoSource implements PhotoSource {
  _QueuedPhotoSource(this._photos);

  final List<PickedPhoto> _photos;
  int _index = 0;

  @override
  Future<PickedPhoto?> pickFromCamera() async => _next();

  @override
  Future<PickedPhoto?> pickFromGallery() async => _next();

  PickedPhoto? _next() {
    if (_index >= _photos.length) return null;
    return _photos[_index++];
  }
}

class _ActionsLookupsRepository implements LookupsRepository {
  const _ActionsLookupsRepository();

  @override
  Future<List<Category>> listCategories() async => const <Category>[
    Category(id: 1, name: 'Electrical'),
    Category(id: 2, name: 'Plumbing'),
  ];

  @override
  Future<List<Building>> listBuildings() async => const <Building>[
    Building(id: 2, name: 'Science', code: 'SCI'),
    Building(id: 3, name: 'Engineering', code: 'ENG'),
  ];

  @override
  Future<List<Room>> listRooms({required int buildingId}) async {
    if (buildingId == 2) {
      return const <Room>[
        Room(
          id: 5,
          building: 2,
          buildingName: 'Science',
          buildingCode: 'SCI',
          name: 'Room 102 - Chemistry Lab',
          floor: '1F',
        ),
      ];
    }
    return const <Room>[
      Room(
        id: 9,
        building: 3,
        buildingName: 'Engineering',
        buildingCode: 'ENG',
        name: 'Drafting Studio 201',
        floor: '2F',
      ),
    ];
  }
}

class _FailingActionsLookupsRepository extends _ActionsLookupsRepository {
  int categoryCalls = 0;

  @override
  Future<List<Category>> listCategories() async {
    categoryCalls += 1;
    throw ApiException(
      statusCode: 503,
      code: 'unavailable',
      message: 'Lookups unavailable.',
    );
  }
}

class _TrackingActionsRequestsRepository implements RequestsRepository {
  _TrackingActionsRequestsRepository({
    required this.currentDetail,
    this.onUpdate,
    this.onAcknowledge,
    this.onUploadAttachment,
  });

  RequestDetail currentDetail;
  final Future<RequestDetail> Function(int id, Map<String, Object?> fields)?
  onUpdate;
  final Future<RequestDetail> Function(int id, String? note)? onAcknowledge;
  final Future<RequestAttachment> Function({
    required int requestId,
    required PickedPhoto photo,
    required String kind,
  })?
  onUploadAttachment;

  int listCalls = 0;
  int getCalls = 0;
  final List<({int id, Map<String, Object?> fields})> updateCalls =
      <({int id, Map<String, Object?> fields})>[];
  final List<({int id, String? note})> acknowledgeCalls =
      <({int id, String? note})>[];
  final List<({int requestId, String photoName, String kind})> uploadCalls =
      <({int requestId, String photoName, String kind})>[];

  @override
  Future<PagedResponse<RequestSummary>> list({
    String? status,
    int? page,
  }) async {
    listCalls++;
    return PagedResponse<RequestSummary>(
      count: 1,
      next: null,
      previous: null,
      results: <RequestSummary>[
        RequestSummary(
          id: currentDetail.id,
          referenceNo: currentDetail.referenceNo,
          title: currentDetail.title,
          status: currentDetail.status,
          priority: currentDetail.priority,
          category: currentDetail.category,
          building: currentDetail.building,
          room: currentDetail.room,
          requester: currentDetail.requester,
          technician: currentDetail.technician,
          createdAt: currentDetail.createdAt,
          updatedAt: currentDetail.updatedAt,
        ),
      ],
    );
  }

  @override
  Future<PagedResponse<RequestSummary>> listFromUrl(String nextUrl) async {
    return list();
  }

  @override
  Future<RequestDetail> get(int id) async {
    getCalls++;
    return currentDetail;
  }

  @override
  Future<RequestDetail> create(CreateRequestInput input) {
    throw UnimplementedError();
  }

  @override
  Future<RequestDetail> update({
    required int id,
    required Map<String, Object?> fields,
  }) async {
    updateCalls.add((id: id, fields: Map<String, Object?>.from(fields)));
    if (onUpdate != null) {
      final next = await onUpdate!(id, fields);
      currentDetail = next;
      return next;
    }
    return currentDetail;
  }

  @override
  Future<RequestDetail> acknowledge({required int id, String? note}) async {
    acknowledgeCalls.add((id: id, note: note));
    if (onAcknowledge != null) {
      final next = await onAcknowledge!(id, note);
      currentDetail = next;
      return next;
    }
    return currentDetail;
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
  Future<RequestDetail> completeWork({
    required int id,
    required String completionNotes,
    String? note,
  }) {
    throw UnimplementedError();
  }

  @override
  Future<RequestAttachment> uploadAttachment({
    required int requestId,
    required PickedPhoto photo,
    required String kind,
  }) async {
    uploadCalls.add((requestId: requestId, photoName: photo.name, kind: kind));
    if (onUploadAttachment != null) {
      return onUploadAttachment!(
        requestId: requestId,
        photo: photo,
        kind: kind,
      );
    }
    final added = RequestAttachment(
      id: 500 + uploadCalls.length,
      request: requestId,
      kind: kind,
      fileUrl: 'http://localhost:8000/media/${photo.name}',
    );
    currentDetail = _copyDetail(
      currentDetail,
      attachments: <RequestAttachment>[...currentDetail.attachments, added],
    );
    return added;
  }
}

RequestDetail _buildSubmittedDetail({
  int id = 42,
  String title = 'Flickering fluorescent light over Row B',
  String description = 'Two tubes buzz loudly whenever switched on.',
  String priority = 'medium',
  String status = 'submitted',
  List<String> availableActions = const <String>['edit', 'add_photo'],
}) {
  return RequestDetail(
    id: id,
    referenceNo: 'MR-2026-0042',
    title: title,
    description: description,
    status: status,
    priority: priority,
    category: const Category(id: 1, name: 'Electrical'),
    building: const Building(id: 2, name: 'Science', code: 'SCI'),
    room: const Room(
      id: 5,
      building: 2,
      buildingName: 'Science',
      buildingCode: 'SCI',
      name: 'Room 102 - Chemistry Lab',
      floor: '1F',
    ),
    requester: RequestUserBrief.fromJson(const <String, Object>{
      'id': 4,
      'email': 'requester1@campusfix.test',
      'first_name': 'Andrea',
      'last_name': 'Cruz',
      'full_name': 'Andrea Cruz',
      'role': 'requester',
    }),
    technician: null,
    assignedBy: null,
    reviewNote: '',
    completionNotes: '',
    assignedAt: null,
    startedAt: null,
    completedAt: null,
    closedAt: null,
    acknowledgedAt: null,
    createdAt: DateTime.utc(2026, 11, 20, 1, 0),
    updatedAt: DateTime.utc(2026, 11, 20, 1, 0),
    availableActions: availableActions,
  );
}

RequestDetail _copyDetail(
  RequestDetail base, {
  String? title,
  String? priority,
  String? status,
  List<RequestAttachment>? attachments,
  List<String>? availableActions,
}) {
  return RequestDetail(
    id: base.id,
    referenceNo: base.referenceNo,
    title: title ?? base.title,
    description: base.description,
    status: status ?? base.status,
    priority: priority ?? base.priority,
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
    createdAt: base.createdAt,
    updatedAt: DateTime.utc(2026, 11, 20, 3, 0),
    attachments: attachments ?? base.attachments,
    workLogs: base.workLogs,
    statusHistory: base.statusHistory,
    availableActions: availableActions ?? base.availableActions,
  );
}

Widget _buildRequesterApp({
  required RequestsRepository requestsRepository,
  PhotoSource? photoSource,
}) {
  return ProviderScope(
    overrides: [
      sessionStorageProvider.overrideWithValue(
        SessionStorage.inMemory(
          initialValues: const <String, String>{
            SessionStorage.tokenKey: 'tok_req_m8',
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
        const _OnlineConnectivitySource(),
      ),
      lookupsRepositoryProvider.overrideWithValue(
        const _ActionsLookupsRepository(),
      ),
      requestsRepositoryProvider.overrideWithValue(requestsRepository),
      if (photoSource != null)
        photoSourceProvider.overrideWithValue(photoSource),
    ],
    child: const CampusFixApp(),
  );
}

void main() {
  setUpAll(configureOfflineTestEnvironment);

  group('Changed-fields PATCH diffing and ApiException code mapping', () {
    test('buildChangedRequestFieldsPatch includes only modified fields and explicit room nulling', () {
      final original = _buildSubmittedDetail();

      // Unchanged -> empty map
      expect(
        buildChangedRequestFieldsPatch(
          original: original,
          categoryId: 1,
          buildingId: 2,
          roomId: 5,
          priority: 'medium',
          title: '  Flickering fluorescent light over Row B  ',
          description: 'Two tubes buzz loudly whenever switched on.',
        ),
        isEmpty,
      );

      // Only title and priority changed -> omits category, building, room, description
      expect(
        buildChangedRequestFieldsPatch(
          original: original,
          categoryId: 1,
          buildingId: 2,
          roomId: 5,
          priority: 'urgent',
          title: 'Updated title only',
          description: 'Two tubes buzz loudly whenever switched on.',
        ),
        <String, Object?>{'priority': 'urgent', 'title': 'Updated title only'},
      );

      // Clearing room -> explicitly sends {'room': null}
      expect(
        buildChangedRequestFieldsPatch(
          original: original,
          categoryId: 1,
          buildingId: 2,
          roomId: null,
          priority: 'medium',
          title: original.title,
          description: original.description,
        ),
        <String, Object?>{'room': null},
      );
    });

    test('maps invalid_transition, permission_denied, not_found, file_invalid, validation_error, and network_error', () {
      for (final code in const <String>[
        'invalid_transition',
        'permission_denied',
        'not_found',
      ]) {
        final err = ApiException(
          statusCode: 400,
          code: code,
          message: ApiException.unknownErrorMessage,
        );
        expect(shouldRefreshAfterActionError(err), isTrue);
        expect(mapRequesterActionError(err), isNotEmpty);
      }

      expect(
        mapRequesterActionError(
          ApiException(
            statusCode: 400,
            code: 'file_invalid',
            message: 'File size must not exceed 5 MB.',
          ),
        ),
        'File size must not exceed 5 MB.',
      );
      expect(
        mapRequesterActionError(
          ApiException(
            statusCode: 400,
            code: 'validation_error',
            message: 'Validation error.',
            details: const <String, Object>{
              'title': <String>['Title cannot be blank.'],
            },
          ),
        ),
        'Title cannot be blank.',
      );
      expect(
        mapRequesterActionError(
          ApiException(
            statusCode: null,
            code: ApiException.networkErrorCode,
            message: ApiException.networkErrorMessage,
          ),
        ),
        ApiException.networkErrorMessage,
      );
    });
  });

  group('Edit, Acknowledge, and Add Photo flows on RequestDetailScreen', () {
    testWidgets(
      'edits submitted request sending ONLY changed fields, displays server field errors, and refreshes detail & list',
      (tester) async {
        var rejectFirstTitle = true;
        final baseDetail = _buildSubmittedDetail();
        final repo = _TrackingActionsRequestsRepository(
          currentDetail: baseDetail,
          onUpdate: (id, fields) async {
            if (rejectFirstTitle) {
              throw ApiException(
                statusCode: 400,
                code: 'validation_error',
                message: 'Validation failed.',
                details: const <String, Object>{
                  'title': <String>['Title is not descriptive enough.'],
                },
              );
            }
            return _copyDetail(
              baseDetail,
              title: fields['title'] as String? ?? baseDetail.title,
              priority: fields['priority'] as String? ?? baseDetail.priority,
            );
          },
        );

        await tester.pumpWidget(_buildRequesterApp(requestsRepository: repo));
        await tester.pumpAndSettle();

        // Open request detail from list
        await tester.tap(find.byKey(const Key('request_card_42')));
        await tester.pumpAndSettle();
        expect(find.byType(RequestDetailScreen), findsOneWidget);

        // Tap Edit request -> opens prefilled EditRequestScreen
        await tester.tap(find.byKey(const Key('request_action_edit')));
        await tester.pumpAndSettle();
        expect(find.byType(EditRequestScreen), findsOneWidget);

        final titleField = find.byKey(const Key('edit_request_title_field'));
        expect(
          tester.widget<TextField>(titleField).controller!.text,
          'Flickering fluorescent light over Row B',
        );

        // Modify ONLY title and priority
        await tester.tap(
          find.byKey(const Key('edit_request_priority_dropdown')),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.text('Urgent').last);
        await tester.pumpAndSettle();

        await tester.enterText(titleField, 'Broken ballast over Row B');
        await tester.pumpAndSettle();

        final saveFinder = find.byKey(const Key('edit_request_save_button'));
        await tester.scrollUntilVisible(
          saveFinder,
          180,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.pumpAndSettle();

        // First save -> server field error under Title
        await tester.tap(saveFinder);
        await tester.pumpAndSettle();
        expect(find.text('Title is not descriptive enough.'), findsOneWidget);
        expect(repo.updateCalls.single.fields, <String, Object?>{
          'priority': 'urgent',
          'title': 'Broken ballast over Row B',
        });

        // Second save -> succeeds, returns to detail, refreshes detail & list
        rejectFirstTitle = false;
        final listCallsBeforeSave = repo.listCalls;
        final getCallsBeforeSave = repo.getCalls;

        await tester.scrollUntilVisible(
          saveFinder,
          180,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.pumpAndSettle();
        await tester.tap(saveFinder);
        await tester.pumpAndSettle();

        expect(find.byType(RequestDetailScreen), findsOneWidget);
        expect(find.text('Broken ballast over Row B'), findsOneWidget);
        expect(repo.getCalls, greaterThan(getCallsBeforeSave));

        // Navigate back to list -> refreshed list shows updated title!
        await tester.pageBack();
        await tester.pumpAndSettle();
        expect(repo.listCalls, greaterThan(listCallsBeforeSave));
        expect(find.text('Broken ballast over Row B'), findsOneWidget);
      },
    );

    testWidgets(
      'acknowledges completed request via confirm dialog with optional note, and refreshes on invalid_transition',
      (tester) async {
        // 1. invalid_transition refreshes detail to remove stale acknowledge button
        final completedDetail = _buildSubmittedDetail(
          status: 'completed',
          availableActions: const <String>['acknowledge'],
        );
        var returnInvalidTransition = true;

        final repo = _TrackingActionsRequestsRepository(
          currentDetail: completedDetail,
          onAcknowledge: (id, note) async {
            if (returnInvalidTransition) {
              // Simulate admin having already closed the request on the server
              throw ApiException(
                statusCode: 400,
                code: 'invalid_transition',
                message: "Cannot transition request from 'closed' to 'closed'.",
              );
            }
            return _copyDetail(
              completedDetail,
              status: 'closed',
              availableActions: const <String>[],
            );
          },
        );

        await tester.pumpWidget(_buildRequesterApp(requestsRepository: repo));
        await tester.pumpAndSettle();

        await tester.tap(find.byKey(const Key('request_card_42')));
        await tester.pumpAndSettle();

        // First attempt: server returns invalid_transition, detail refreshes to new server state
        repo.currentDetail = _copyDetail(
          completedDetail,
          status: 'closed',
          availableActions: const <String>[],
        );
        await tester.tap(find.byKey(const Key('request_action_acknowledge')));
        await tester.pumpAndSettle();

        expect(
          find.byKey(const Key('acknowledge_confirm_dialog')),
          findsOneWidget,
        );
        await tester.enterText(
          find.byKey(const Key('acknowledge_note_field')),
          'Verified fixed, thank you!',
        );
        await tester.tap(find.byKey(const Key('acknowledge_confirm_button')));
        await tester.pumpAndSettle();

        expect(
          find.text("Cannot transition request from 'closed' to 'closed'."),
          findsOneWidget,
        );
        expect(
          find.byKey(const Key('request_action_acknowledge')),
          findsNothing,
        );
        expect(repo.acknowledgeCalls.single.note, 'Verified fixed, thank you!');

        // 2. Clean acknowledge success flow
        returnInvalidTransition = false;
        final successRepo = _TrackingActionsRequestsRepository(
          currentDetail: completedDetail,
          onAcknowledge: (id, note) async => _copyDetail(
            completedDetail,
            status: 'closed',
            availableActions: const <String>[],
          ),
        );

        await tester.pumpWidget(
          ProviderScope(
            key: const ValueKey<String>('ack_success_scope'),
            overrides: [
              sessionStorageProvider.overrideWithValue(
                SessionStorage.inMemory(
                  initialValues: const <String, String>{
                    SessionStorage.tokenKey: 'tok_req_ack2',
                    SessionStorage.expiresAtKey: kValidFutureExpiry,
                  },
                ),
              ),
              authRepositoryProvider.overrideWithValue(
                FakeAuthRepository(
                  onFetchCurrentUser: () async =>
                      buildTestUser(role: 'requester'),
                ),
              ),
              connectivitySourceProvider.overrideWithValue(
                const _OnlineConnectivitySource(),
              ),
              lookupsRepositoryProvider.overrideWithValue(
                const _ActionsLookupsRepository(),
              ),
              requestsRepositoryProvider.overrideWithValue(successRepo),
            ],
            child: const CampusFixApp(),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.byKey(const Key('request_card_42')));
        await tester.pumpAndSettle();

        await tester.tap(find.byKey(const Key('request_action_acknowledge')));
        await tester.pumpAndSettle();
        await tester.enterText(
          find.byKey(const Key('acknowledge_note_field')),
          'Sink works great now.',
        );
        await tester.tap(find.byKey(const Key('acknowledge_confirm_button')));
        await tester.pumpAndSettle();

        expect(find.text('Closed'), findsOneWidget);
        expect(
          find.byKey(const Key('request_action_acknowledge')),
          findsNothing,
        );
        expect(
          successRepo.acknowledgeCalls.single.note,
          'Sink works great now.',
        );
      },
    );

    testWidgets(
      'add_photo handles partial upload failure and retries only failed photo',
      (tester) async {
        var failSecondPhoto = true;
        final repo = _TrackingActionsRequestsRepository(
          currentDetail: _buildSubmittedDetail(),
          onUploadAttachment:
              ({required requestId, required photo, required kind}) async {
                if (photo.name == 'ev_2.jpg' && failSecondPhoto) {
                  throw ApiException(
                    statusCode: 400,
                    code: 'file_invalid',
                    message: 'Corrupted image file.',
                  );
                }
                return RequestAttachment(
                  id: 801,
                  request: requestId,
                  kind: kind,
                  fileUrl: 'http://localhost:8000/media/${photo.name}',
                );
              },
        );
        final photoSource = _QueuedPhotoSource(const <PickedPhoto>[
          PickedPhoto(path: '/tmp/ev_1.jpg', name: 'ev_1.jpg'),
          PickedPhoto(path: '/tmp/ev_2.jpg', name: 'ev_2.jpg'),
        ]);

        await tester.pumpWidget(
          _buildRequesterApp(
            requestsRepository: repo,
            photoSource: photoSource,
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.byKey(const Key('request_card_42')));
        await tester.pumpAndSettle();

        await tester.tap(find.byKey(const Key('request_action_add_photo')));
        await tester.pumpAndSettle();
        expect(find.byType(AddEvidencePhotosScreen), findsOneWidget);

        // Pick 2 photos
        await tester.tap(find.text('Add photo'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Choose from gallery'));
        await tester.pumpAndSettle();

        await tester.tap(find.text('Add photo'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Choose from gallery'));
        await tester.pumpAndSettle();

        await tester.tap(find.byKey(const Key('add_evidence_upload_button')));
        await tester.pumpAndSettle();

        // Stays on AddEvidencePhotosScreen showing Uploaded + Corrupted image file.
        expect(find.byType(AddEvidencePhotosScreen), findsOneWidget);
        expect(find.text('Uploaded'), findsOneWidget);
        expect(find.text('Corrupted image file.'), findsOneWidget);
        expect(repo.uploadCalls, hasLength(2));

        // Retry uploads ONLY ev_2.jpg and returns to RequestDetailScreen!
        failSecondPhoto = false;
        await tester.tap(
          find.byKey(const Key('add_photo_retry_failed_button')),
        );
        await tester.pumpAndSettle();

        expect(find.byType(RequestDetailScreen), findsOneWidget);
        expect(repo.uploadCalls.map((e) => e.photoName).toList(), <String>[
          'ev_1.jpg',
          'ev_2.jpg',
          'ev_2.jpg',
        ]);
      },
    );
  });

  group('M8 screens at required mobile viewports @ 1.3x text scale', () {
    testScreenAtRequiredViewports(
      'EditRequestScreen prefilled form renders without overflow',
      buildApp: () {
        final detail = _buildSubmittedDetail();
        return ProviderScope(
          overrides: [
            connectivitySourceProvider.overrideWithValue(
              const _OnlineConnectivitySource(),
            ),
            lookupsRepositoryProvider.overrideWithValue(
              const _ActionsLookupsRepository(),
            ),
            requestsRepositoryProvider.overrideWithValue(
              _TrackingActionsRequestsRepository(currentDetail: detail),
            ),
          ],
          child: MaterialApp(
            debugShowCheckedModeBanner: false,
            theme: AppTheme.light,
            home: EditRequestScreen(initialDetail: detail),
          ),
        );
      },
      verify: (tester, viewport) async {
        expect(find.text('Edit MR-2026-0042'), findsOneWidget);
        await tester.scrollUntilVisible(
          find.byKey(const Key('edit_request_save_button')),
          200,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.pumpAndSettle();
        expect(
          find.byKey(const Key('edit_request_save_button')),
          findsOneWidget,
        );
      },
    );

    testScreenAtRequiredViewports(
      'AddEvidencePhotosScreen renders without overflow',
      buildApp: () {
        final detail = _buildSubmittedDetail();
        return ProviderScope(
          overrides: [
            connectivitySourceProvider.overrideWithValue(
              const _OnlineConnectivitySource(),
            ),
            requestsRepositoryProvider.overrideWithValue(
              _TrackingActionsRequestsRepository(currentDetail: detail),
            ),
          ],
          child: MaterialApp(
            debugShowCheckedModeBanner: false,
            theme: AppTheme.light,
            home: const AddEvidencePhotosScreen(
              requestId: 42,
              referenceNo: 'MR-2026-0042',
              existingEvidenceCount: 2,
            ),
          ),
        );
      },
      verify: (tester, viewport) async {
        expect(find.text('Add photos • MR-2026-0042'), findsOneWidget);
        expect(
          find.byKey(const Key('add_evidence_upload_button')),
          findsOneWidget,
        );
      },
    );

    test('EditRequestController calls lookups repository once on failed first load (no automatic retry)', () async {
      final detail = _buildSubmittedDetail();
      final failingLookups = _FailingActionsLookupsRepository();
      final container = ProviderContainer(
        overrides: [
          lookupsRepositoryProvider.overrideWithValue(failingLookups),
          requestsRepositoryProvider.overrideWithValue(
            _TrackingActionsRequestsRepository(currentDetail: detail),
          ),
        ],
      );
      addTearDown(container.dispose);

      await expectLater(
        container.read(editRequestControllerProvider(detail).future),
        throwsA(isA<ApiException>()),
      );
      expect(failingLookups.categoryCalls, 1);
    });
  });
}

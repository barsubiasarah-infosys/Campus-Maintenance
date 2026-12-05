import 'dart:convert';

import 'package:campusfix/app.dart';
import 'package:campusfix/core/network/api_exception.dart';
import 'package:campusfix/core/network/paged_response.dart';
import 'package:campusfix/core/theme/app_theme.dart';
import 'package:campusfix/core/widgets/offline_banner.dart';
import 'package:campusfix/core/widgets/photo_picker.dart';
import 'package:campusfix/features/auth/data/auth_repository.dart';
import 'package:campusfix/features/auth/data/session_storage.dart';
import 'package:campusfix/features/requests/application/new_request_controller.dart';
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

class _OnlineConnectivitySource implements ConnectivitySource {
  const _OnlineConnectivitySource();

  @override
  Future<List<ConnectivityResult>> checkConnectivity() async =>
      const <ConnectivityResult>[ConnectivityResult.wifi];

  @override
  Stream<List<ConnectivityResult>> get onConnectivityChanged =>
      const Stream<List<ConnectivityResult>>.empty();
}

class _FakePhotoSource implements PhotoSource {
  _FakePhotoSource(this._queue);

  final List<PickedPhoto> _queue;
  int _index = 0;

  @override
  Future<PickedPhoto?> pickFromCamera() async => _next();

  @override
  Future<PickedPhoto?> pickFromGallery() async => _next();

  PickedPhoto? _next() {
    if (_index >= _queue.length) return null;
    return _queue[_index++];
  }
}

class _FakeLookupsRepository implements LookupsRepository {
  _FakeLookupsRepository({this.onCategories, this.onRooms});

  final Future<List<Category>> Function()? onCategories;
  final Future<List<Room>> Function(int buildingId)? onRooms;

  final List<int> roomBuildingCalls = <int>[];
  int categoryCalls = 0;

  @override
  Future<List<Category>> listCategories() async {
    categoryCalls += 1;
    if (onCategories != null) {
      return onCategories!();
    }
    return const <Category>[
      Category(id: 1, name: 'Electrical'),
      Category(id: 2, name: 'Plumbing'),
    ];
  }

  @override
  Future<List<Building>> listBuildings() async {
    return const <Building>[
      Building(id: 2, name: 'Science', code: 'SCI'),
      Building(id: 3, name: 'Engineering', code: 'ENG'),
    ];
  }

  @override
  Future<List<Room>> listRooms({required int buildingId}) async {
    roomBuildingCalls.add(buildingId);
    if (onRooms != null) {
      return onRooms!(buildingId);
    }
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

class _FakeCreateRequestsRepository implements RequestsRepository {
  _FakeCreateRequestsRepository({this.onCreate, this.onUploadAttachment});

  final Future<RequestDetail> Function(CreateRequestInput input)? onCreate;
  final Future<RequestAttachment> Function({
    required int requestId,
    required PickedPhoto photo,
    required String kind,
  })?
  onUploadAttachment;

  final List<CreateRequestInput> createCalls = <CreateRequestInput>[];
  final List<({int requestId, String photoName, String kind})> uploadCalls =
      <({int requestId, String photoName, String kind})>[];

  @override
  Future<RequestDetail> create(CreateRequestInput input) async {
    createCalls.add(input);
    if (onCreate != null) {
      return onCreate!(input);
    }
    return _buildCreatedDetail(
      id: 55,
      referenceNo: 'MR-2026-0055',
      input: input,
    );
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
  }) async {
    uploadCalls.add((requestId: requestId, photoName: photo.name, kind: kind));
    if (onUploadAttachment != null) {
      return onUploadAttachment!(
        requestId: requestId,
        photo: photo,
        kind: kind,
      );
    }
    return RequestAttachment(
      id: uploadCalls.length + 200,
      request: requestId,
      kind: kind,
      fileUrl: 'http://localhost:8000/media/requests/${photo.name}',
    );
  }

  @override
  Future<void> deleteAttachment({
    required int requestId,
    required int attachmentId,
  }) {
    throw UnimplementedError();
  }

  @override
  Future<RequestDetail> get(int id) async {
    return _buildCreatedDetail(
      id: id,
      referenceNo: 'MR-2026-0055',
      input: const CreateRequestInput(
        categoryId: 1,
        buildingId: 2,
        roomId: 5,
        title: 'Flickering fluorescent light over Row B',
        description: 'Two tubes buzz loudly whenever switched on.',
        priority: 'high',
      ),
    );
  }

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
    return PagedResponse<RequestSummary>(
      count: 0,
      next: null,
      previous: null,
      results: const <RequestSummary>[],
    );
  }

  @override
  Future<PagedResponse<RequestSummary>> listFromUrl(String nextUrl) async {
    return PagedResponse<RequestSummary>(
      count: 0,
      next: null,
      previous: null,
      results: const <RequestSummary>[],
    );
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

RequestDetail _buildCreatedDetail({
  required int id,
  required String referenceNo,
  required CreateRequestInput input,
}) {
  return RequestDetail(
    id: id,
    referenceNo: referenceNo,
    title: input.title,
    description: input.description,
    status: 'submitted',
    priority: input.priority,
    category: Category(id: input.categoryId, name: 'Electrical'),
    building: Building(id: input.buildingId, name: 'Science', code: 'SCI'),
    room: input.roomId == null
        ? null
        : Room(
            id: input.roomId!,
            building: input.buildingId,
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
    createdAt: DateTime.utc(2026, 11, 20, 2, 0),
    updatedAt: DateTime.utc(2026, 11, 20, 2, 0),
    availableActions: const <String>['edit', 'add_photo'],
  );
}

Widget _buildIsolatedNewRequestApp({
  required LookupsRepository lookupsRepository,
  required RequestsRepository requestsRepository,
  PhotoSource? photoSource,
}) {
  return ProviderScope(
    overrides: [
      connectivitySourceProvider.overrideWithValue(
        const _OnlineConnectivitySource(),
      ),
      lookupsRepositoryProvider.overrideWithValue(lookupsRepository),
      requestsRepositoryProvider.overrideWithValue(requestsRepository),
      if (photoSource != null)
        photoSourceProvider.overrideWithValue(photoSource),
    ],
    child: MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: AppTheme.light,
      home: const NewRequestScreen(),
    ),
  );
}

void main() {
  setUpAll(configureOfflineTestEnvironment);

  group('Lookups JSON parsing and dependent room state', () {
    test('parses unpaginated Category, Building, and Room lookup arrays', () {
      final categories = ApiLookupsRepository.parseLookupList(
        jsonDecode('[{"id": 1, "name": "Electrical"}]'),
        Category.fromJson,
      );
      final buildings = ApiLookupsRepository.parseLookupList(
        jsonDecode('[{"id": 2, "name": "Science", "code": "SCI"}]'),
        Building.fromJson,
      );
      final rooms = ApiLookupsRepository.parseLookupList(
        jsonDecode(
          '[{"id": 5, "building": 2, "building_name": "Science", "building_code": "SCI", "name": "Room 102", "floor": "1F"}]',
        ),
        Room.fromJson,
      );

      expect(categories.single.name, 'Electrical');
      expect(buildings.single.code, 'SCI');
      expect(rooms.single.name, 'Room 102');
    });

    test('changing building resets selected room and loads rooms for the new building', () async {
      final lookups = _FakeLookupsRepository();
      final requestsRepo = _FakeCreateRequestsRepository();
      final container = ProviderContainer(
        overrides: [
          lookupsRepositoryProvider.overrideWithValue(lookups),
          requestsRepositoryProvider.overrideWithValue(requestsRepo),
        ],
      );
      addTearDown(container.dispose);

      await container.read(newRequestControllerProvider.future);
      final notifier = container.read(newRequestControllerProvider.notifier);

      await notifier.selectBuilding(2);
      notifier.selectRoom(5);
      expect(
        container
            .read(newRequestControllerProvider)
            .requireValue
            .selectedRoomId,
        5,
      );

      await notifier.selectBuilding(3);
      final afterSwitch = container
          .read(newRequestControllerProvider)
          .requireValue;
      expect(afterSwitch.selectedBuildingId, 3);
      expect(afterSwitch.selectedRoomId, isNull);
      expect(afterSwitch.rooms.single.id, 9);
      expect(lookups.roomBuildingCalls, <int>[2, 3]);
    });
  });

  group('NewRequestController partial photo upload failure and retry', () {
    test('creates request once, preserves it when a photo upload fails, and retries only failed photos', () async {
      var failSecondPhoto = true;
      final lookups = _FakeLookupsRepository();
      final requestsRepo = _FakeCreateRequestsRepository(
        onUploadAttachment:
            ({required requestId, required photo, required kind}) async {
              if (photo.name == 'leak_2.jpg' && failSecondPhoto) {
                throw ApiException(
                  statusCode: 400,
                  code: 'file_invalid',
                  message: 'Image exceeds maximum size of 5 MB.',
                );
              }
              return RequestAttachment(
                id: 901,
                request: requestId,
                kind: kind,
                fileUrl: 'http://localhost:8000/media/${photo.name}',
              );
            },
      );

      final container = ProviderContainer(
        overrides: [
          lookupsRepositoryProvider.overrideWithValue(lookups),
          requestsRepositoryProvider.overrideWithValue(requestsRepo),
        ],
      );
      addTearDown(container.dispose);

      await container.read(newRequestControllerProvider.future);
      final notifier = container.read(newRequestControllerProvider.notifier);

      notifier.selectCategory(2);
      await notifier.selectBuilding(2);
      notifier.selectRoom(5);
      notifier.selectPriority(RequestPriorityOption.high);
      notifier.setPhotos(const <PickedPhoto>[
        PickedPhoto(path: '/tmp/leak_1.jpg', name: 'leak_1.jpg'),
        PickedPhoto(path: '/tmp/leak_2.jpg', name: 'leak_2.jpg'),
      ]);

      final firstOutcome = await notifier.submit(
        title: 'Leaking chemistry prep faucet',
        description: 'Steady drip beneath prep sink #2.',
      );

      expect(firstOutcome.createdRequestId, 55);
      expect(firstOutcome.hasFailedPhotos, isTrue);
      expect(requestsRepo.createCalls, hasLength(1));
      expect(requestsRepo.uploadCalls, hasLength(2));

      final failedState = container
          .read(newRequestControllerProvider)
          .requireValue;
      expect(failedState.createdRequest?.referenceNo, 'MR-2026-0055');
      expect(failedState.photoUploads[0].stage, PhotoUploadStage.uploaded);
      expect(failedState.photoUploads[1].stage, PhotoUploadStage.failed);
      expect(
        failedState.photoUploads[1].errorMessage,
        'Image exceeds maximum size of 5 MB.',
      );

      // Retry must NOT call create() again and must ONLY upload leak_2.jpg!
      failSecondPhoto = false;
      final retryOutcome = await notifier.retryFailedPhotos();
      expect(retryOutcome.isCompleteSuccess, isTrue);
      expect(requestsRepo.createCalls, hasLength(1));
      expect(
        requestsRepo.uploadCalls.map((e) => e.photoName).toList(),
        <String>['leak_1.jpg', 'leak_2.jpg', 'leak_2.jpg'],
      );
    });
  });

  group('NewRequestScreen validation, recovery UI, routing, and viewports', () {
    testWidgets(
      'recovers from initial lookup failure and dependent room fetch failure via Retry',
      (tester) async {
        var failCategories = true;
        var failRooms = true;
        final lookups = _FakeLookupsRepository(
          onCategories: () async {
            if (failCategories) {
              throw ApiException(
                statusCode: null,
                code: ApiException.networkErrorCode,
                message: ApiException.networkErrorMessage,
              );
            }
            return const <Category>[Category(id: 1, name: 'Electrical')];
          },
          onRooms: (buildingId) async {
            if (failRooms) {
              throw ApiException(
                statusCode: null,
                code: ApiException.networkErrorCode,
                message: ApiException.networkErrorMessage,
              );
            }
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
          },
        );

        await tester.pumpWidget(
          _buildIsolatedNewRequestApp(
            lookupsRepository: lookups,
            requestsRepository: _FakeCreateRequestsRepository(),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text(ApiException.networkErrorMessage), findsOneWidget);
        expect(lookups.categoryCalls, 1);
        failCategories = false;
        await tester.tap(find.text('Retry'));
        await tester.pumpAndSettle();
        expect(lookups.categoryCalls, 2);

        expect(find.text('Category & location'), findsOneWidget);

        await tester.tap(
          find.byKey(const Key('new_request_building_dropdown')),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.text('Science (SCI)').last);
        await tester.pumpAndSettle();

        expect(
          find.byKey(const Key('new_request_retry_rooms_button')),
          findsOneWidget,
        );
        failRooms = false;
        await tester.tap(
          find.byKey(const Key('new_request_retry_rooms_button')),
        );
        await tester.pumpAndSettle();

        expect(
          find.byKey(const Key('new_request_room_dropdown')),
          findsOneWidget,
        );
      },
    );

    testWidgets(
      'validates required fields locally and maps server 400 validation_error details',
      (tester) async {
        final lookups = _FakeLookupsRepository();
        final requestsRepo = _FakeCreateRequestsRepository(
          onCreate: (_) async => throw ApiException(
            statusCode: 400,
            code: 'validation_error',
            message: 'Validation failed.',
            details: const <String, Object>{
              'title': <String>['Title contains unsupported characters.'],
            },
          ),
        );

        await tester.pumpWidget(
          _buildIsolatedNewRequestApp(
            lookupsRepository: lookups,
            requestsRepository: requestsRepo,
          ),
        );
        await tester.pumpAndSettle();

        // 1. Submit empty form -> local validation messages
        final submitFinder = find.byKey(const Key('new_request_submit_button'));
        await tester.ensureVisible(submitFinder);
        await tester.pumpAndSettle();
        await tester.tap(submitFinder);
        await tester.pumpAndSettle();

        expect(find.text('Please select a category.'), findsOneWidget);
        expect(find.text('Please select a building.'), findsOneWidget);
        expect(find.text('Title is required.'), findsOneWidget);
        expect(find.text('Description is required.'), findsOneWidget);
        expect(requestsRepo.createCalls, isEmpty);

        // 2. Select category & building, fill title & description -> server field error shown
        await tester.ensureVisible(
          find.byKey(const Key('new_request_category_dropdown')),
        );
        await tester.pumpAndSettle();
        await tester.tap(
          find.byKey(const Key('new_request_category_dropdown')),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.text('Electrical').last);
        await tester.pumpAndSettle();

        await tester.tap(
          find.byKey(const Key('new_request_building_dropdown')),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.text('Science (SCI)').last);
        await tester.pumpAndSettle();

        await tester.enterText(
          find.byKey(const Key('new_request_title_field')),
          'Bad title',
        );
        await tester.enterText(
          find.byKey(const Key('new_request_description_field')),
          'Detailed description of the issue.',
        );
        await tester.pumpAndSettle();

        await tester.scrollUntilVisible(
          submitFinder,
          180,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.pumpAndSettle();
        await tester.tap(submitFinder);
        await tester.pumpAndSettle();

        expect(
          find.text('Title contains unsupported characters.'),
          findsOneWidget,
        );
      },
    );

    testWidgets(
      'submits request with photos, shows partial-failure retry UI, and navigates to RequestDetailScreen',
      (tester) async {
        var failPhoto = true;
        final lookups = _FakeLookupsRepository();
        final requestsRepo = _FakeCreateRequestsRepository(
          onUploadAttachment:
              ({required requestId, required photo, required kind}) async {
                if (failPhoto) {
                  throw ApiException(
                    statusCode: null,
                    code: ApiException.networkErrorCode,
                    message: ApiException.networkErrorMessage,
                  );
                }
                return RequestAttachment(
                  id: 777,
                  request: requestId,
                  kind: kind,
                  fileUrl: 'http://localhost:8000/media/${photo.name}',
                );
              },
        );
        final photoSource = _FakePhotoSource(const <PickedPhoto>[
          PickedPhoto(path: '/tmp/evidence_1.jpg', name: 'evidence_1.jpg'),
        ]);

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              sessionStorageProvider.overrideWithValue(
                SessionStorage.inMemory(
                  initialValues: const <String, String>{
                    SessionStorage.tokenKey: 'tok_req_m7',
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
              lookupsRepositoryProvider.overrideWithValue(lookups),
              requestsRepositoryProvider.overrideWithValue(requestsRepo),
              photoSourceProvider.overrideWithValue(photoSource),
            ],
            child: const CampusFixApp(),
          ),
        );
        await tester.pumpAndSettle();

        // Open NewRequestScreen from RequesterHomeScreen FAB
        await tester.tap(find.byKey(const Key('new_request_fab')));
        await tester.pumpAndSettle();
        expect(find.byType(NewRequestScreen), findsOneWidget);

        await tester.tap(
          find.byKey(const Key('new_request_category_dropdown')),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.text('Electrical').last);
        await tester.pumpAndSettle();

        await tester.tap(
          find.byKey(const Key('new_request_building_dropdown')),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.text('Science (SCI)').last);
        await tester.pumpAndSettle();

        await tester.enterText(
          find.byKey(const Key('new_request_title_field')),
          'Flickering fluorescent light over Row B',
        );
        await tester.enterText(
          find.byKey(const Key('new_request_description_field')),
          'Two tubes buzz loudly whenever switched on.',
        );

        // Pick 1 photo
        final addPhotoFinder = find.text('Add photo');
        await tester.ensureVisible(addPhotoFinder);
        await tester.pumpAndSettle();
        await tester.tap(addPhotoFinder);
        await tester.pumpAndSettle();
        await tester.tap(find.text('Choose from gallery'));
        await tester.pumpAndSettle();

        // Submit -> create succeeds, photo upload fails -> shows recovery screen
        final submitFinder = find.byKey(const Key('new_request_submit_button'));
        await tester.ensureVisible(submitFinder);
        await tester.pumpAndSettle();
        await tester.tap(submitFinder);
        await tester.pumpAndSettle();

        expect(
          find.text(
            'Request MR-2026-0055 was created. Your request is saved on the server.',
          ),
          findsOneWidget,
        );
        expect(find.text('evidence_1.jpg'), findsOneWidget);
        expect(find.text(ApiException.networkErrorMessage), findsOneWidget);

        // Tap Retry failed photos -> succeeds and navigates to RequestDetailScreen!
        failPhoto = false;
        await tester.tap(find.byKey(const Key('retry_failed_photos_button')));
        await tester.pumpAndSettle();

        expect(find.byType(RequestDetailScreen), findsOneWidget);
        expect(requestsRepo.createCalls, hasLength(1));
        expect(requestsRepo.uploadCalls, hasLength(2));
      },
    );

    testWidgets(
      'dropdown labels always float above hints without overlapping and truncate long values cleanly',
      (tester) async {
        final longLookups = _FakeLookupsRepository(
          onCategories: () async => const <Category>[
            Category(
              id: 1,
              name: 'Very Long Electrical and Auxiliary Power Distribution Maintenance',
            ),
          ],
          onRooms: (buildingId) async => const <Room>[
            Room(
              id: 5,
              building: 2,
              buildingName: 'Science',
              buildingCode: 'SCI',
              name: 'Room 102 - Analytical Instrumentation and Chemical Prep Laboratory',
              floor: '1F',
            ),
          ],
        );

        await tester.pumpWidget(
          _buildIsolatedNewRequestApp(
            lookupsRepository: longLookups,
            requestsRepository: _FakeCreateRequestsRepository(),
          ),
        );
        await tester.pumpAndSettle();

        final dropdownDecorators = tester.widgetList<InputDecorator>(
          find.ancestor(
            of: find.byWidgetPredicate((widget) => widget is DropdownButton),
            matching: find.byType(InputDecorator),
          ),
        );
        expect(dropdownDecorators.length, 4);
        for (final decorator in dropdownDecorators) {
          expect(
            decorator.decoration.floatingLabelBehavior,
            FloatingLabelBehavior.always,
          );
        }

        final dropdowns = tester
            .widgetList<DropdownButton<dynamic>>(
              find.byWidgetPredicate((widget) => widget is DropdownButton),
            )
            .toList();
        expect(dropdowns.length, 4);
        for (final dropdown in dropdowns) {
          expect(dropdown.isExpanded, isTrue);
        }

        // Verify label and hint rects do not overlap when value is null or disabled.
        for (final (String label, String hint) in const <(String, String)>[
          ('Category', 'Select a category'),
          ('Building', 'Select a building'),
          ('Room (optional)', 'Select a building first'),
        ]) {
          final labelRect = tester.getRect(find.text(label));
          final hintRect = tester.getRect(find.text(hint));
          expect(
            labelRect.overlaps(hintRect),
            isFalse,
            reason: '$label overlapped $hint ($labelRect vs $hintRect)',
          );
          expect(labelRect.top, lessThan(hintRect.top));
        }

        // Select long category -> truncates cleanly without overflow.
        await tester.tap(
          find.byKey(const Key('new_request_category_dropdown')),
        );
        await tester.pumpAndSettle();
        await tester.tap(
          find
              .text(
                'Very Long Electrical and Auxiliary Power Distribution Maintenance',
              )
              .last,
        );
        await tester.pumpAndSettle();

        // Select a building -> Room dropdown enables smoothly with default null option.
        await tester.tap(
          find.byKey(const Key('new_request_building_dropdown')),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.text('Science (SCI)').last);
        await tester.pumpAndSettle();

        expect(find.text('Select a building first'), findsNothing);
        expect(
          find.text('General building area (no specific room)'),
          findsOneWidget,
        );

        // Select long room -> renders cleanly without overflow.
        await tester.tap(find.byKey(const Key('new_request_room_dropdown')));
        await tester.pumpAndSettle();
        await tester.tap(
          find
              .text(
                'Room 102 - Analytical Instrumentation and Chemical Prep Laboratory (1F)',
              )
              .last,
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      },
    );

    testScreenAtRequiredViewports(
      'NewRequestScreen form renders without overflow',
      buildApp: () => _buildIsolatedNewRequestApp(
        lookupsRepository: _FakeLookupsRepository(),
        requestsRepository: _FakeCreateRequestsRepository(),
      ),
      verify: (tester, viewport) async {
        expect(find.text('New request'), findsOneWidget);
        expect(find.text('Category & location'), findsOneWidget);
        await tester.scrollUntilVisible(
          find.byKey(const Key('new_request_submit_button')),
          220,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.pumpAndSettle();
        expect(
          find.byKey(const Key('new_request_submit_button')),
          findsOneWidget,
        );
      },
    );
  });
}

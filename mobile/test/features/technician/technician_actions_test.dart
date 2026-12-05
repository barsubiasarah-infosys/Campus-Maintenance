import 'dart:convert';
import 'dart:typed_data';

import 'package:campusfix/core/network/api_exception.dart';
import 'package:campusfix/core/network/paged_response.dart';
import 'package:campusfix/core/theme/app_theme.dart';
import 'package:campusfix/core/widgets/offline_banner.dart';
import 'package:campusfix/core/widgets/photo_picker.dart';
import 'package:campusfix/core/widgets/request_photo_gallery.dart';
import 'package:campusfix/features/auth/application/session_controller.dart';
import 'package:campusfix/features/auth/application/session_state.dart';
import 'package:campusfix/features/auth/domain/auth_user.dart';
import 'package:campusfix/features/requests/data/requests_repository.dart';
import 'package:campusfix/features/requests/domain/request_models.dart';
import 'package:campusfix/features/requests/presentation/request_detail_screen.dart';
import 'package:campusfix/features/technician/presentation/add_technician_photos_screen.dart';
import 'package:campusfix/features/technician/presentation/complete_job_screen.dart';
import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../helpers/pump_app.dart';
import '../auth/auth_fakes.dart';

final Uint8List _kSamplePng = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z/C/HgAGgwJ/lK3Q6wAAAABJRU5ErkJggg==',
);

class _FakeGalleryImageRenderer implements GalleryImageRenderer {
  const _FakeGalleryImageRenderer();

  @override
  Widget buildImage({
    required BuildContext context,
    required String imageUrl,
    required BoxFit fit,
    required WidgetBuilder onError,
  }) {
    if (imageUrl.trim().isEmpty) return onError(context);
    return Image.memory(_kSamplePng, fit: fit);
  }
}

class _AlwaysOnlineConnectivity implements ConnectivitySource {
  const _AlwaysOnlineConnectivity();

  @override
  Future<List<ConnectivityResult>> checkConnectivity() async =>
      const <ConnectivityResult>[ConnectivityResult.wifi];

  @override
  Stream<List<ConnectivityResult>> get onConnectivityChanged =>
      const Stream<List<ConnectivityResult>>.empty();
}

class _FixedSessionController extends SessionController {
  _FixedSessionController(this._state);
  final SessionState _state;

  @override
  SessionState build() => _state;
}

class _QueuedPhotoSource implements PhotoSource {
  _QueuedPhotoSource(this._photos);

  final List<PickedPhoto> _photos;
  int _nextIndex = 0;

  @override
  Future<PickedPhoto?> pickFromCamera() async => _next();

  @override
  Future<PickedPhoto?> pickFromGallery() async => _next();

  PickedPhoto? _next() {
    if (_nextIndex >= _photos.length) return null;
    return _photos[_nextIndex++];
  }
}

class _TrackingTechnicianRepository implements RequestsRepository {
  _TrackingTechnicianRepository({
    required this.currentDetail,
    this.onStartWork,
    this.onCompleteWork,
    this.onUploadAttachment,
  });

  RequestDetail currentDetail;
  final Future<RequestDetail> Function(int id, String? note)? onStartWork;
  final Future<RequestDetail> Function(int id, String completionNotes)?
  onCompleteWork;
  final Future<RequestAttachment> Function({
    required int requestId,
    required PickedPhoto photo,
    required String kind,
  })?
  onUploadAttachment;

  int getCalls = 0;
  final List<({int id, String? note})> startCalls =
      <({int id, String? note})>[];
  final List<({int id, String notes})> workLogCalls =
      <({int id, String notes})>[];
  final List<({int requestId, int logId, String notes})> updateWorkLogCalls =
      <({int requestId, int logId, String notes})>[];
  final List<({int requestId, int logId})> deleteWorkLogCalls =
      <({int requestId, int logId})>[];
  final List<({int id, String completionNotes})> completeCalls =
      <({int id, String completionNotes})>[];
  final List<({int requestId, String photoName, String kind})> uploadCalls =
      <({int requestId, String photoName, String kind})>[];
  final List<({int requestId, int attachmentId})> deleteAttachmentCalls =
      <({int requestId, int attachmentId})>[];

  @override
  Future<RequestDetail> get(int id) async {
    getCalls += 1;
    return currentDetail;
  }

  @override
  Future<RequestDetail> startWork({required int id, String? note}) async {
    startCalls.add((id: id, note: note));
    if (onStartWork != null) {
      final updated = await onStartWork!(id, note);
      currentDetail = updated;
      return updated;
    }
    return currentDetail;
  }

  @override
  Future<WorkLogItem> addWorkLog({
    required int id,
    required String notes,
  }) async {
    workLogCalls.add((id: id, notes: notes));
    final entry = WorkLogItem(
      id: 900 + workLogCalls.length,
      request: id,
      technician: currentDetail.technician,
      notes: notes,
      createdAt: DateTime.utc(2026, 11, 29, 11, 0),
    );
    currentDetail = _copyDetail(
      currentDetail,
      workLogs: <WorkLogItem>[...currentDetail.workLogs, entry],
    );
    return entry;
  }

  @override
  Future<WorkLogItem> updateWorkLog({
    required int requestId,
    required int logId,
    required String notes,
  }) async {
    updateWorkLogCalls.add((
      requestId: requestId,
      logId: logId,
      notes: notes,
    ));
    late WorkLogItem updatedLog;
    final nextLogs = <WorkLogItem>[
      for (final log in currentDetail.workLogs)
        if (log.id == logId)
          (updatedLog = WorkLogItem(
            id: log.id,
            request: log.request,
            technician: log.technician,
            notes: notes,
            createdAt: log.createdAt,
          ))
        else
          log,
    ];
    currentDetail = _copyDetail(currentDetail, workLogs: nextLogs);
    return updatedLog;
  }

  @override
  Future<void> deleteWorkLog({
    required int requestId,
    required int logId,
  }) async {
    deleteWorkLogCalls.add((requestId: requestId, logId: logId));
    currentDetail = _copyDetail(
      currentDetail,
      workLogs: <WorkLogItem>[
        for (final log in currentDetail.workLogs)
          if (log.id != logId) log,
      ],
    );
  }

  @override
  Future<RequestDetail> completeWork({
    required int id,
    required String completionNotes,
  }) async {
    completeCalls.add((id: id, completionNotes: completionNotes));
    if (onCompleteWork != null) {
      final updated = await onCompleteWork!(id, completionNotes);
      currentDetail = updated;
      return updated;
    }
    final completed = _copyDetail(
      currentDetail,
      status: 'completed',
      completionNotes: completionNotes,
      availableActions: const <String>[],
    );
    currentDetail = completed;
    return completed;
  }

  @override
  Future<RequestAttachment> uploadAttachment({
    required int requestId,
    required PickedPhoto photo,
    required String kind,
  }) async {
    uploadCalls.add((requestId: requestId, photoName: photo.name, kind: kind));
    if (onUploadAttachment != null) {
      final attachment = await onUploadAttachment!(
        requestId: requestId,
        photo: photo,
        kind: kind,
      );
      currentDetail = _copyDetail(
        currentDetail,
        attachments: <RequestAttachment>[
          ...currentDetail.attachments,
          attachment,
        ],
      );
      return attachment;
    }
    final created = RequestAttachment(
      id: 700 + uploadCalls.length,
      request: requestId,
      kind: kind,
      fileUrl: 'http://localhost:8000/media/${photo.name}',
    );
    currentDetail = _copyDetail(
      currentDetail,
      attachments: <RequestAttachment>[...currentDetail.attachments, created],
    );
    return created;
  }

  @override
  Future<void> deleteAttachment({
    required int requestId,
    required int attachmentId,
  }) async {
    deleteAttachmentCalls.add((
      requestId: requestId,
      attachmentId: attachmentId,
    ));
    currentDetail = _copyDetail(
      currentDetail,
      attachments: <RequestAttachment>[
        for (final item in currentDetail.attachments)
          if (item.id != attachmentId) item,
      ],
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
  Future<RequestDetail> create(CreateRequestInput input) =>
      throw UnimplementedError();

  @override
  Future<RequestDetail> update({
    required int id,
    required Map<String, Object?> fields,
  }) => throw UnimplementedError();

  @override
  Future<RequestDetail> acknowledge({
    required int id,
    String? note,
    int? rating,
    String? ratingFeedback,
  }) => throw UnimplementedError();

  @override
  Future<RequestDetail> cancelRequest(int id, {required String reason}) =>
      throw UnimplementedError();

  @override
  Future<RequestDetail> reopenRequest(int id, {required String reason}) =>
      throw UnimplementedError();

  @override
  Future<RequestComment> createComment({
    required int requestId,
    required String body,
  }) => throw UnimplementedError();

  @override
  Future<RequestComment> updateComment({
    required int requestId,
    required int commentId,
    required String body,
  }) => throw UnimplementedError();

  @override
  Future<void> deleteComment({
    required int requestId,
    required int commentId,
  }) => throw UnimplementedError();
}

RequestDetail _baseTechnicianDetail({
  int id = 64,
  String status = 'assigned',
  List<String> availableActions = const <String>['start'],
  List<RequestAttachment> attachments = const <RequestAttachment>[],
  List<WorkLogItem> workLogs = const <WorkLogItem>[],
}) {
  final created = DateTime.utc(2026, 11, 29, 7, 0);
  return RequestDetail(
    id: id,
    referenceNo: 'MR-2026-0064',
    title: 'Replace burnt fluorescent ballast in Room 105',
    description: 'Fixture above whiteboard buzzes and stays dark.',
    status: status,
    priority: 'high',
    category: const Category(id: 1, name: 'Electrical'),
    building: const Building(id: 2, name: 'Science Complex', code: 'SCI'),
    room: const Room(
      id: 5,
      building: 2,
      buildingName: 'Science Complex',
      buildingCode: 'SCI',
      name: 'Room 105',
      floor: '1F',
    ),
    requester: const RequestUserBrief(
      id: 4,
      email: 'requester1@campusfix.test',
      firstName: 'Andrea',
      lastName: 'Cruz',
      fullName: 'Andrea Cruz',
      role: UserRole.requester,
      rawRole: 'requester',
    ),
    technician: const RequestUserBrief(
      id: 2,
      email: 'tech1@campusfix.test',
      firstName: 'Marco',
      lastName: 'Santos',
      fullName: 'Marco Santos',
      role: UserRole.technician,
      rawRole: 'technician',
    ),
    assignedBy: null,
    reviewNote: '',
    completionNotes: '',
    assignedAt: created,
    startedAt: null,
    completedAt: null,
    closedAt: null,
    acknowledgedAt: null,
    createdAt: created,
    updatedAt: created,
    attachments: attachments,
    workLogs: workLogs,
    statusHistory: const <StatusHistoryEntry>[],
    availableActions: availableActions,
  );
}

RequestDetail _copyDetail(
  RequestDetail source, {
  String? status,
  String? completionNotes,
  List<RequestAttachment>? attachments,
  List<WorkLogItem>? workLogs,
  List<String>? availableActions,
}) {
  return RequestDetail(
    id: source.id,
    referenceNo: source.referenceNo,
    title: source.title,
    description: source.description,
    status: status ?? source.status,
    priority: source.priority,
    category: source.category,
    building: source.building,
    room: source.room,
    requester: source.requester,
    technician: source.technician,
    assignedBy: source.assignedBy,
    reviewNote: source.reviewNote,
    completionNotes: completionNotes ?? source.completionNotes,
    assignedAt: source.assignedAt,
    startedAt: source.startedAt,
    completedAt: source.completedAt,
    closedAt: source.closedAt,
    acknowledgedAt: source.acknowledgedAt,
    createdAt: source.createdAt,
    updatedAt: source.updatedAt,
    attachments: attachments ?? source.attachments,
    workLogs: workLogs ?? source.workLogs,
    statusHistory: source.statusHistory,
    availableActions: availableActions ?? source.availableActions,
  );
}

Widget _wrapTechnicianApp({
  required Widget child,
  required RequestsRepository repository,
  PhotoSource? photoSource,
}) {
  final techUser = buildTestUser(
    id: 2,
    email: 'tech1@campusfix.test',
    firstName: 'Marco',
    lastName: 'Santos',
    role: 'technician',
  );
  return ProviderScope(
    overrides: [
      requestsRepositoryProvider.overrideWithValue(repository),
      sessionControllerProvider.overrideWith(
        () => _FixedSessionController(SessionAuthenticated(user: techUser)),
      ),
      connectivitySourceProvider.overrideWithValue(
        const _AlwaysOnlineConnectivity(),
      ),
      galleryImageRendererProvider.overrideWithValue(
        const _FakeGalleryImageRenderer(),
      ),
      if (photoSource != null)
        photoSourceProvider.overrideWithValue(photoSource),
    ],
    child: MaterialApp(theme: AppTheme.light, home: child),
  );
}

Future<void> _pickOneFromGallery(WidgetTester tester) async {
  await tester.ensureVisible(find.text('Add photo').last);
  await tester.tap(find.text('Add photo').last);
  await tester.pumpAndSettle();
  await tester.tap(find.text('Choose from gallery'));
  await tester.pumpAndSettle();
}

void main() {
  setUpAll(configureOfflineTestEnvironment);

  group('M10 Technician actions on RequestDetailScreen', () {
    testWidgets(
      'start action transitions assigned -> in_progress with optional note',
      (tester) async {
        configureOfflineTestEnvironment();
        late _TrackingTechnicianRepository repo;
        repo = _TrackingTechnicianRepository(
          currentDetail: _baseTechnicianDetail(
            status: 'assigned',
            availableActions: const <String>['start'],
          ),
          onStartWork: (id, note) async {
            return _copyDetail(
              repo.currentDetail,
              status: 'in_progress',
              availableActions: const <String>[
                'complete',
                'add_note',
                'add_photo',
              ],
            );
          },
        );

        await tester.pumpWidget(
          _wrapTechnicianApp(
            repository: repo,
            child: const RequestDetailScreen(requestId: 64),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.byKey(const Key('request_action_start')));
        await tester.pumpAndSettle();

        expect(find.byKey(const Key('start_work_dialog')), findsOneWidget);
        await tester.enterText(
          find.byKey(const Key('start_work_note_field')),
          'Arrived on site with replacement ballast.',
        );
        await tester.tap(find.byKey(const Key('start_work_confirm_button')));
        await tester.pumpAndSettle();

        expect(repo.startCalls, hasLength(1));
        expect(
          repo.startCalls.single.note,
          'Arrived on site with replacement ballast.',
        );
        expect(find.byKey(const Key('request_action_start')), findsNothing);
        expect(
          find.byKey(const Key('request_action_complete')),
          findsOneWidget,
        );
        expect(
          find.byKey(const Key('request_action_add_note')),
          findsOneWidget,
        );
        expect(
          find.byKey(const Key('request_action_add_photo')),
          findsOneWidget,
        );
      },
    );

    testWidgets(
      'add_note validates non-empty notes, posts to worklogs/, and displays the new work log on RequestDetailScreen',
      (tester) async {
        configureOfflineTestEnvironment();
        final repo = _TrackingTechnicianRepository(
          currentDetail: _baseTechnicianDetail(
            status: 'in_progress',
            availableActions: const <String>[
              'complete',
              'add_note',
              'add_photo',
            ],
          ),
        );

        await tester.pumpWidget(
          _wrapTechnicianApp(
            repository: repo,
            child: const RequestDetailScreen(requestId: 64),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.byKey(const Key('request_action_add_note')));
        await tester.pumpAndSettle();

        // Empty submission shows validation error without calling API.
        await tester.tap(find.byKey(const Key('add_work_note_save_button')));
        await tester.pumpAndSettle();
        expect(
          find.text('Enter your work notes before saving.'),
          findsOneWidget,
        );
        expect(repo.workLogCalls, isEmpty);

        await tester.enterText(
          find.byKey(const Key('add_work_note_field')),
          'Disconnected power and removed burnt electronic ballast.',
        );
        await tester.tap(find.byKey(const Key('add_work_note_save_button')));
        await tester.pumpAndSettle();

        expect(repo.workLogCalls, hasLength(1));
        await tester.scrollUntilVisible(
          find.text('Disconnected power and removed burnt electronic ballast.'),
          240,
          scrollable: find.byType(Scrollable).first,
        );
        expect(
          find.text('Disconnected power and removed burnt electronic ballast.'),
          findsOneWidget,
        );
      },
    );

    testWidgets(
      'add_photo uploads before/after photos with partial-failure recovery and retries only failed photo',
      (tester) async {
        configureOfflineTestEnvironment();
        var failSecondUpload = true;
        final repo = _TrackingTechnicianRepository(
          currentDetail: _baseTechnicianDetail(
            status: 'in_progress',
            availableActions: const <String>[
              'complete',
              'add_note',
              'add_photo',
            ],
          ),
          onUploadAttachment:
              ({required requestId, required photo, required kind}) async {
                if (photo.name == 'after_2.png' && failSecondUpload) {
                  throw ApiException(
                    statusCode: 400,
                    code: 'file_invalid',
                    message: 'Image upload interrupted.',
                  );
                }
                return RequestAttachment(
                  id: photo.name == 'after_1.png' ? 801 : 802,
                  request: requestId,
                  kind: kind,
                  fileUrl: 'http://localhost:8000/media/${photo.name}',
                );
              },
        );

        final photoSource = _QueuedPhotoSource(const <PickedPhoto>[
          PickedPhoto(name: 'after_1.png', path: '/tmp/after_1.png'),
          PickedPhoto(name: 'after_2.png', path: '/tmp/after_2.png'),
        ]);

        await tester.pumpWidget(
          _wrapTechnicianApp(
            repository: repo,
            photoSource: photoSource,
            child: const RequestDetailScreen(requestId: 64),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.byKey(const Key('request_action_add_photo')));
        await tester.pumpAndSettle();

        // Switch kind to After and pick two photos from gallery.
        await tester.tap(find.byKey(const Key('technician_photo_kind_after')));
        await tester.pumpAndSettle();

        await _pickOneFromGallery(tester);
        await _pickOneFromGallery(tester);

        await tester.ensureVisible(
          find.byKey(const Key('technician_upload_photos_button')),
        );
        await tester.tap(
          find.byKey(const Key('technician_upload_photos_button')),
        );
        await tester.pumpAndSettle();

        // First succeeded, second failed -> stays on recovery screen with Retry.
        expect(repo.uploadCalls, hasLength(2));
        expect(
          repo.uploadCalls.every((c) => c.kind == AttachmentKind.after),
          isTrue,
        );
        expect(
          find.byKey(const Key('technician_photo_retry_failed_button')),
          findsOneWidget,
        );

        // Retry uploads ONLY after_2.png and returns to detail screen.
        failSecondUpload = false;
        await tester.tap(
          find.byKey(const Key('technician_photo_retry_failed_button')),
        );
        await tester.pumpAndSettle();

        expect(repo.uploadCalls, hasLength(3));
        expect(repo.uploadCalls.last.photoName, 'after_2.png');
        expect(find.byType(RequestDetailScreen), findsOneWidget);
      },
    );

    testWidgets(
      'complete requires completion_notes and >= 1 after photo, uploads after photo, and transitions to completed',
      (tester) async {
        configureOfflineTestEnvironment();
        final repo = _TrackingTechnicianRepository(
          currentDetail: _baseTechnicianDetail(
            status: 'in_progress',
            availableActions: const <String>[
              'complete',
              'add_note',
              'add_photo',
            ],
          ),
        );
        final photoSource = _QueuedPhotoSource(const <PickedPhoto>[
          PickedPhoto(
            name: 'repaired_after.png',
            path: '/tmp/repaired_after.png',
          ),
        ]);

        await tester.pumpWidget(
          _wrapTechnicianApp(
            repository: repo,
            photoSource: photoSource,
            child: const RequestDetailScreen(requestId: 64),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.byKey(const Key('request_action_complete')));
        await tester.pumpAndSettle();

        expect(find.byType(CompleteJobScreen), findsOneWidget);

        // Submitting empty form validates both completion_notes and missing after photo.
        final submitFinder = find.byKey(
          const Key('complete_job_submit_button'),
        );
        await tester.ensureVisible(submitFinder);
        await tester.pumpAndSettle();
        await tester.tap(submitFinder);
        await tester.pumpAndSettle();

        expect(
          find.text('Enter completion notes describing the repair performed.'),
          findsOneWidget,
        );
        expect(
          find.text(
            'Add at least one after photo before marking this job completed.',
          ),
          findsOneWidget,
        );
        expect(repo.completeCalls, isEmpty);

        // Enter completion notes + pick 1 after photo -> uploads photo and marks job completed!
        await tester.enterText(
          find.byKey(const Key('complete_job_notes_field')),
          'Installed new T8 electronic ballast and tested fixture.',
        );
        await tester.pumpAndSettle();

        await _pickOneFromGallery(tester);

        await tester.ensureVisible(submitFinder);
        await tester.pumpAndSettle();
        await tester.tap(submitFinder);
        await tester.pumpAndSettle();

        expect(repo.uploadCalls, hasLength(1));
        expect(repo.uploadCalls.single.kind, AttachmentKind.after);
        expect(repo.completeCalls, hasLength(1));
        expect(
          repo.completeCalls.single.completionNotes,
          'Installed new T8 electronic ballast and tested fixture.',
        );

        // Back on RequestDetailScreen with Completed status and no remaining action buttons.
        expect(find.byType(RequestDetailScreen), findsOneWidget);
        expect(find.text('Completed'), findsOneWidget);
        expect(find.byKey(const Key('request_action_complete')), findsNothing);
      },
    );

    testWidgets(
      'complete displays server validation_error and invalid_transition next to form while preserving typed input and refreshing upstream',
      (tester) async {
        configureOfflineTestEnvironment();
        var callIndex = 0;
        late _TrackingTechnicianRepository repo;
        repo = _TrackingTechnicianRepository(
          currentDetail: _baseTechnicianDetail(
            status: 'in_progress',
            availableActions: const <String>['complete'],
            attachments: const <RequestAttachment>[
              RequestAttachment(
                id: 710,
                request: 64,
                kind: AttachmentKind.after,
                fileUrl: 'http://localhost:8000/media/after_existing.png',
              ),
            ],
          ),
          onCompleteWork: (id, completionNotes) async {
            callIndex += 1;
            if (callIndex == 1) {
              throw ApiException(
                statusCode: 400,
                code: 'validation_error',
                message: 'Please review completion details.',
                details: const <String, Object>{
                  'completion_notes': <String>[
                    'Include replaced part serial number.',
                  ],
                },
              );
            }
            repo.currentDetail = _copyDetail(
              repo.currentDetail,
              status: 'completed',
              availableActions: const <String>[],
            );
            throw ApiException(
              statusCode: 400,
              code: 'invalid_transition',
              message:
                  "Cannot transition request from 'completed' to 'completed'.",
            );
          },
        );

        await tester.pumpWidget(
          _wrapTechnicianApp(
            repository: repo,
            child: const RequestDetailScreen(requestId: 64),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.byKey(const Key('request_action_complete')));
        await tester.pumpAndSettle();

        const typedNotes = 'Replaced worn ballast and verified lamp output.';
        final notesField = find.byKey(const Key('complete_job_notes_field'));
        final submitFinder = find.byKey(
          const Key('complete_job_submit_button'),
        );

        await tester.enterText(notesField, typedNotes);
        await tester.pumpAndSettle();
        await tester.drag(
          find.byType(SingleChildScrollView),
          const Offset(0, -240),
        );
        await tester.pumpAndSettle();
        await tester.tap(submitFinder);
        await tester.pumpAndSettle();

        // 1. Server validation_error shown next to field + banner while keeping input.
        expect(
          find.text('Include replaced part serial number.'),
          findsOneWidget,
        );
        expect(find.text('Please review completion details.'), findsOneWidget);
        expect(
          tester.widget<TextField>(notesField).controller!.text,
          typedNotes,
        );

        // 2. Server invalid_transition shown on form, preserves input, refreshes detail.
        final getCallsBeforeStale = repo.getCalls;
        await tester.drag(
          find.byType(SingleChildScrollView),
          const Offset(0, -240),
        );
        await tester.pumpAndSettle();
        await tester.tap(submitFinder);
        await tester.pumpAndSettle();

        expect(
          find.text(
            "Cannot transition request from 'completed' to 'completed'.",
          ),
          findsOneWidget,
        );
        expect(
          tester.widget<TextField>(notesField).controller!.text,
          typedNotes,
        );
        expect(repo.getCalls, greaterThan(getCallsBeforeStale));
      },
    );
  });

  group(
    'M10 screens at required mobile viewports (360x640 & 390x844 @ 1.3x)',
    () {
      testScreenAtRequiredViewports(
        'AddTechnicianPhotosScreen renders without overflow',
        buildApp: () {
          final repo = _TrackingTechnicianRepository(
            currentDetail: _baseTechnicianDetail(),
          );
          return _wrapTechnicianApp(
            repository: repo,
            child: const AddTechnicianPhotosScreen(
              requestId: 64,
              referenceNo: 'MR-2026-0064',
              existingBeforeCount: 1,
              existingAfterCount: 2,
            ),
          );
        },
      );

      testScreenAtRequiredViewports(
        'CompleteJobScreen renders without overflow',
        buildApp: () {
          final repo = _TrackingTechnicianRepository(
            currentDetail: _baseTechnicianDetail(),
          );
          return _wrapTechnicianApp(
            repository: repo,
            child: const CompleteJobScreen(
              requestId: 64,
              referenceNo: 'MR-2026-0064',
              existingAfterCount: 0,
            ),
          );
        },
      );

      testScreenAtRequiredViewports(
        'Technician RequestDetailScreen with worklog edit/delete, attachment delete, and edit dialog renders without overflow',
        buildApp: () {
          final repo = _TrackingTechnicianRepository(
            currentDetail: _baseTechnicianDetail(
              status: 'in_progress',
              availableActions: const <String>[
                'complete',
                'add_note',
                'add_photo',
              ],
              attachments: const <RequestAttachment>[
                RequestAttachment(
                  id: 701,
                  request: 64,
                  kind: AttachmentKind.before,
                  fileUrl: 'http://localhost:8000/media/before_701.jpg',
                ),
              ],
              workLogs: const <WorkLogItem>[
                WorkLogItem(
                  id: 801,
                  request: 64,
                  technician: RequestUserBrief(
                    id: 2,
                    email: 'tech1@campusfix.test',
                    firstName: 'Marco',
                    lastName: 'Santos',
                    fullName: 'Marco Santos',
                    role: UserRole.technician,
                    rawRole: 'technician',
                  ),
                  notes: 'Checked sub-panel voltage and replaced worn connector.',
                ),
              ],
            ),
          );
          return _wrapTechnicianApp(
            repository: repo,
            child: const RequestDetailScreen(requestId: 64),
          );
        },
        verify: (tester, _) async {
          await tester.scrollUntilVisible(
            find.byKey(const Key('work_log_edit_801')),
            240,
            scrollable: find.byType(Scrollable).first,
          );
          await tester.pumpAndSettle();
          await tester.tap(find.byKey(const Key('work_log_edit_801')));
          await tester.pumpAndSettle();
          expect(find.byKey(const Key('edit_work_note_dialog')), findsOneWidget);
        },
      );
    },
  );

  group('Phase 2 Technician CRUD parity: Attachment Delete & WorkLog Edit/Delete', () {
    testWidgets(
      'shows delete ONLY on before/after attachments while in_progress for assigned technician, and deletes via viewer or thumbnail',
      (tester) async {
        configureOfflineTestEnvironment();
        final repo = _TrackingTechnicianRepository(
          currentDetail: _baseTechnicianDetail(
            status: 'in_progress',
            availableActions: const <String>['complete', 'add_photo'],
            attachments: const <RequestAttachment>[
              RequestAttachment(
                id: 711,
                request: 64,
                kind: AttachmentKind.evidence,
                fileUrl: 'http://localhost:8000/media/ev_711.jpg',
              ),
              RequestAttachment(
                id: 712,
                request: 64,
                kind: AttachmentKind.before,
                fileUrl: 'http://localhost:8000/media/bf_712.jpg',
              ),
              RequestAttachment(
                id: 713,
                request: 64,
                kind: AttachmentKind.after,
                fileUrl: 'http://localhost:8000/media/af_713.jpg',
              ),
            ],
          ),
        );

        await tester.pumpWidget(
          _wrapTechnicianApp(
            repository: repo,
            child: const RequestDetailScreen(requestId: 64),
          ),
        );
        await tester.pumpAndSettle();

        await tester.scrollUntilVisible(
          find.byKey(const Key('photo_gallery_section_after')),
          240,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.pumpAndSettle();

        // Technician NEVER sees delete on evidence (#711), ONLY on before (#712) and after (#713)!
        expect(find.byKey(const Key('gallery_delete_711')), findsNothing);
        expect(find.byKey(const Key('gallery_delete_712')), findsOneWidget);
        expect(find.byKey(const Key('gallery_delete_713')), findsOneWidget);

        // Delete #712 from full-screen viewer!
        await tester.ensureVisible(
          find.byKey(const Key('gallery_thumbnail_712')),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('gallery_thumbnail_712')));
        await tester.pumpAndSettle();

        expect(
          find.byKey(const Key('photo_viewer_delete_button')),
          findsOneWidget,
        );
        await tester.tap(find.byKey(const Key('photo_viewer_delete_button')));
        await tester.pumpAndSettle();

        expect(
          find.byKey(const Key('delete_attachment_dialog')),
          findsOneWidget,
        );
        await tester.tap(
          find.byKey(const Key('delete_attachment_confirm_button')),
        );
        await tester.pumpAndSettle();

        expect(
          repo.deleteAttachmentCalls,
          <({int requestId, int attachmentId})>[
            (requestId: 64, attachmentId: 712),
          ],
        );
        expect(find.byKey(const Key('photo_fullscreen_viewer')), findsNothing);
        expect(find.byKey(const Key('gallery_thumbnail_712')), findsNothing);

        // Once status becomes completed, delete buttons disappear even on after photos!
        repo.currentDetail = _copyDetail(
          repo.currentDetail,
          status: 'completed',
          availableActions: const <String>[],
        );
        final detailScrollable = tester.state<ScrollableState>(
          find.byType(Scrollable).first,
        );
        detailScrollable.position.jumpTo(0);
        await tester.pumpAndSettle();
        final refreshFuture = tester
            .state<RefreshIndicatorState>(find.byType(RefreshIndicator))
            .show();
        await tester.pumpAndSettle();
        await refreshFuture;
        await tester.scrollUntilVisible(
          find.byKey(const Key('photo_gallery_section_after')),
          240,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('gallery_thumbnail_713')), findsOneWidget);
        expect(find.byKey(const Key('gallery_delete_713')), findsNothing);
      },
    );

    testWidgets(
      'shows WorkLog Edit & Delete ONLY for authoring assigned technician while in_progress, edits prefilled notes, and deletes with confirmation',
      (tester) async {
        configureOfflineTestEnvironment();
        const ownTech = RequestUserBrief(
          id: 2,
          email: 'tech1@campusfix.test',
          firstName: 'Marco',
          lastName: 'Santos',
          fullName: 'Marco Santos',
          role: UserRole.technician,
          rawRole: 'technician',
        );
        const otherTech = RequestUserBrief(
          id: 99,
          email: 'tech2@campusfix.test',
          firstName: 'Paolo',
          lastName: 'Reyes',
          fullName: 'Paolo Reyes',
          role: UserRole.technician,
          rawRole: 'technician',
        );

        final repo = _TrackingTechnicianRepository(
          currentDetail: _baseTechnicianDetail(
            status: 'in_progress',
            availableActions: const <String>['complete', 'add_note'],
            workLogs: const <WorkLogItem>[
              WorkLogItem(
                id: 811,
                request: 64,
                technician: ownTech,
                notes: 'Initial voltage check: 228V nominal.',
              ),
              WorkLogItem(
                id: 812,
                request: 64,
                technician: otherTech,
                notes: 'Prior technician handoff note.',
              ),
            ],
          ),
        );

        await tester.pumpWidget(
          _wrapTechnicianApp(
            repository: repo,
            child: const RequestDetailScreen(requestId: 64),
          ),
        );
        await tester.pumpAndSettle();

        await tester.scrollUntilVisible(
          find.text('Prior technician handoff note.'),
          240,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.pumpAndSettle();

        // Own log (#811) shows Edit & Delete; another technician's log (#812) does NOT!
        expect(find.byKey(const Key('work_log_edit_811')), findsOneWidget);
        expect(find.byKey(const Key('work_log_delete_811')), findsOneWidget);
        expect(find.byKey(const Key('work_log_edit_812')), findsNothing);
        expect(find.byKey(const Key('work_log_delete_812')), findsNothing);

        // 1. Edit own work log (#811)
        await tester.ensureVisible(find.byKey(const Key('work_log_edit_811')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('work_log_edit_811')));
        await tester.pumpAndSettle();

        expect(find.byKey(const Key('edit_work_note_dialog')), findsOneWidget);
        final editField = find.byKey(const Key('edit_work_note_field'));
        expect(
          tester.widget<TextField>(editField).controller!.text,
          'Initial voltage check: 228V nominal.',
        );

        // Blank notes rejected locally
        await tester.enterText(editField, '   ');
        await tester.tap(find.byKey(const Key('edit_work_note_save_button')));
        await tester.pumpAndSettle();
        expect(
          find.text('Enter your work notes before saving.'),
          findsOneWidget,
        );
        expect(repo.updateWorkLogCalls, isEmpty);

        // Valid updated notes -> PATCH worklogs/811/ and refreshes detail!
        await tester.enterText(
          editField,
          '  Updated voltage check: 230V stable under load.  ',
        );
        await tester.tap(find.byKey(const Key('edit_work_note_save_button')));
        await tester.pumpAndSettle();

        expect(repo.updateWorkLogCalls, hasLength(1));
        expect(
          repo.updateWorkLogCalls.single.notes,
          'Updated voltage check: 230V stable under load.',
        );
        expect(
          find.text('Updated voltage check: 230V stable under load.'),
          findsOneWidget,
        );

        // 2. Delete own work log (#811) with confirmation dialog -> DELETE worklogs/811/
        await tester.ensureVisible(
          find.byKey(const Key('work_log_delete_811')),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('work_log_delete_811')));
        await tester.pumpAndSettle();

        expect(
          find.byKey(const Key('delete_work_note_dialog')),
          findsOneWidget,
        );
        await tester.tap(
          find.byKey(const Key('delete_work_note_confirm_button')),
        );
        await tester.pumpAndSettle();

        expect(repo.deleteWorkLogCalls, <({int requestId, int logId})>[
          (requestId: 64, logId: 811),
        ]);
        expect(
          find.text('Updated voltage check: 230V stable under load.'),
          findsNothing,
        );
      },
    );
  });
}

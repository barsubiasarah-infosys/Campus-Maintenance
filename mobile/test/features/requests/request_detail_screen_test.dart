import 'dart:convert';
import 'dart:typed_data';

import 'package:campusfix/core/network/api_exception.dart';
import 'package:campusfix/core/network/paged_response.dart';
import 'package:campusfix/core/theme/app_theme.dart';
import 'package:campusfix/core/theme/app_tokens.dart';
import 'package:campusfix/core/widgets/offline_banner.dart';
import 'package:campusfix/core/widgets/photo_picker.dart';
import 'package:campusfix/core/widgets/primary_button.dart';
import 'package:campusfix/core/widgets/request_photo_gallery.dart';
import 'package:campusfix/core/widgets/status_timeline.dart';
import 'package:campusfix/features/requests/data/requests_repository.dart';
import 'package:campusfix/features/requests/domain/request_models.dart';
import 'package:campusfix/features/requests/presentation/request_detail_screen.dart';
import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../helpers/pump_app.dart';

final Uint8List _kTransparentPng = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z/C/HgAGgwJ/lK3Q6wAAAABJRU5ErkJggg==',
);

class _FakeGalleryImageRenderer implements GalleryImageRenderer {
  const _FakeGalleryImageRenderer({this.failingUrls = const <String>{}});

  final Set<String> failingUrls;

  @override
  Widget buildImage({
    required BuildContext context,
    required String imageUrl,
    required BoxFit fit,
    required WidgetBuilder onError,
  }) {
    if (imageUrl.trim().isEmpty || failingUrls.contains(imageUrl)) {
      return onError(context);
    }
    return Image.memory(_kTransparentPng, fit: fit);
  }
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

class _DetailTestRequestsRepository implements RequestsRepository {
  _DetailTestRequestsRepository({required this.onGet});

  final Future<RequestDetail> Function(int id) onGet;
  final List<int> getCalls = <int>[];

  @override
  Future<RequestDetail> get(int id) {
    getCalls.add(id);
    return onGet(id);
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

const String _kFullOpenApiDetailJson = '''
{
  "id": 27,
  "reference_no": "MR-2026-0027",
  "title": "Leaking sink trap in Chemistry Lab prep area",
  "description": "Water drips steadily beneath sink #3 whenever the faucet is turned on.",
  "status": "completed",
  "priority": "high",
  "category": {
    "id": 2,
    "name": "Plumbing"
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
  "assigned_by": {
    "id": 1,
    "email": "admin@campusfix.test",
    "first_name": "Elena",
    "last_name": "Soriano",
    "full_name": "Elena Soriano",
    "role": "admin"
  },
  "review_note": "Verified leak during morning inspection.",
  "completion_notes": "Replaced P-trap washer and tested for 10 minutes with zero leaks.",
  "assigned_at": "2026-11-15T01:10:00Z",
  "started_at": "2026-11-15T02:00:00Z",
  "completed_at": "2026-11-15T03:30:00Z",
  "closed_at": null,
  "acknowledged_at": null,
  "created_at": "2026-11-15T00:30:00Z",
  "updated_at": "2026-11-15T11:30:00+08:00",
  "attachments": [
    {
      "id": 101,
      "request": 27,
      "kind": "evidence",
      "file_url": "http://localhost:8000/media/requests/2026/11/evidence_sink.jpg",
      "uploaded_by": {
        "id": 4,
        "email": "requester1@campusfix.test",
        "first_name": "Andrea",
        "last_name": "Cruz",
        "full_name": "Andrea Cruz",
        "role": "requester"
      },
      "created_at": "2026-11-15T00:31:00Z"
    },
    {
      "id": 102,
      "request": 27,
      "kind": "after",
      "file_url": "http://localhost:8000/media/requests/2026/11/after_sink.jpg",
      "uploaded_by": {
        "id": 2,
        "email": "tech1@campusfix.test",
        "first_name": "Marco",
        "last_name": "Santos",
        "full_name": "Marco Santos",
        "role": "technician"
      },
      "created_at": "2026-11-15T03:28:00Z"
    }
  ],
  "work_logs": [
    {
      "id": 301,
      "request": 27,
      "technician": {
        "id": 2,
        "email": "tech1@campusfix.test",
        "first_name": "Marco",
        "last_name": "Santos",
        "full_name": "Marco Santos",
        "role": "technician"
      },
      "notes": "Shut off under-sink valve and disassembled worn PVC trap.",
      "created_at": "2026-11-15T02:15:00Z"
    }
  ],
  "status_history": [
    {
      "id": 401,
      "request": 27,
      "from_status": "",
      "to_status": "submitted",
      "changed_by": {
        "id": 4,
        "email": "requester1@campusfix.test",
        "first_name": "Andrea",
        "last_name": "Cruz",
        "full_name": "Andrea Cruz",
        "role": "requester"
      },
      "note": "Initial submission",
      "created_at": "2026-11-15T00:30:00Z"
    },
    {
      "id": 402,
      "request": 27,
      "from_status": "submitted",
      "to_status": "under_review",
      "changed_by": {
        "id": 1,
        "email": "admin@campusfix.test",
        "first_name": "Elena",
        "last_name": "Soriano",
        "full_name": "Elena Soriano",
        "role": "admin"
      },
      "note": "Verified leak during morning inspection.",
      "created_at": "2026-11-15T00:50:00Z"
    },
    {
      "id": 403,
      "request": 27,
      "from_status": "under_review",
      "to_status": "under_review",
      "changed_by": {
        "id": 1,
        "email": "admin@campusfix.test",
        "first_name": "Elena",
        "last_name": "Soriano",
        "full_name": "Elena Soriano",
        "role": "admin"
      },
      "note": "Priority raised to High to prevent cabinet water damage.",
      "created_at": "2026-11-15T00:55:00Z"
    },
    {
      "id": 404,
      "request": 27,
      "from_status": "in_progress",
      "to_status": "completed",
      "changed_by": {
        "id": 2,
        "email": "tech1@campusfix.test",
        "first_name": "Marco",
        "last_name": "Santos",
        "full_name": "Marco Santos",
        "role": "technician"
      },
      "note": "Replaced P-trap washer and tested for 10 minutes with zero leaks.",
      "created_at": "2026-11-15T03:30:00Z"
    }
  ],
  "available_actions": [
    "acknowledge"
  ]
}
''';

RequestDetail _parseSampleDetail({
  String? statusOverride,
  List<String>? availableActionsOverride,
  List<Map<String, Object?>>? attachmentsOverride,
}) {
  final map = Map<String, dynamic>.from(
    jsonDecode(_kFullOpenApiDetailJson) as Map,
  );
  if (statusOverride != null) {
    map['status'] = statusOverride;
  }
  if (availableActionsOverride != null) {
    map['available_actions'] = availableActionsOverride;
  }
  if (attachmentsOverride != null) {
    map['attachments'] = attachmentsOverride;
  }
  return RequestDetail.fromJson(map);
}

Widget _buildDetailScreenApp({
  Key? scopeKey,
  required int requestId,
  required RequestsRepository repository,
  Set<String> failingImageUrls = const <String>{},
}) {
  return ProviderScope(
    key: scopeKey,
    overrides: [
      connectivitySourceProvider.overrideWithValue(
        const _AlwaysOnlineConnectivitySource(),
      ),
      galleryImageRendererProvider.overrideWithValue(
        _FakeGalleryImageRenderer(failingUrls: failingImageUrls),
      ),
      requestsRepositoryProvider.overrideWithValue(repository),
    ],
    child: MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: AppTheme.light,
      home: RequestDetailScreen(requestId: requestId),
    ),
  );
}

void main() {
  setUpAll(configureOfflineTestEnvironment);

  group('ServiceRequestDetail OpenAPI JSON contract and tolerant parsing', () {
    test('parses complete ServiceRequestDetail JSON with attachments, logs, history, and actions', () {
      final detail = _parseSampleDetail();

      expect(detail.id, 27);
      expect(detail.referenceNo, 'MR-2026-0027');
      expect(detail.title, 'Leaking sink trap in Chemistry Lab prep area');
      expect(detail.status, 'completed');
      expect(detail.priority, 'high');
      expect(detail.category, const Category(id: 2, name: 'Plumbing'));
      expect(
        detail.building,
        const Building(id: 2, name: 'Science', code: 'SCI'),
      );
      expect(detail.room?.name, 'Room 102 - Chemistry Lab');
      expect(detail.requester.fullName, 'Andrea Cruz');
      expect(detail.technician?.fullName, 'Marco Santos');
      expect(detail.assignedBy?.fullName, 'Elena Soriano');
      expect(detail.reviewNote, 'Verified leak during morning inspection.');
      expect(
        detail.completionNotes,
        'Replaced P-trap washer and tested for 10 minutes with zero leaks.',
      );
      expect(detail.assignedAt, DateTime.utc(2026, 11, 15, 1, 10));
      expect(detail.startedAt, DateTime.utc(2026, 11, 15, 2, 0));
      expect(detail.completedAt, DateTime.utc(2026, 11, 15, 3, 30));
      expect(detail.closedAt, isNull);
      expect(detail.acknowledgedAt, isNull);
      expect(detail.attachments, hasLength(2));
      expect(detail.attachmentsForKind(AttachmentKind.evidence), hasLength(1));
      expect(detail.attachmentsForKind(AttachmentKind.before), isEmpty);
      expect(detail.attachmentsForKind(AttachmentKind.after), hasLength(1));
      expect(detail.workLogs, hasLength(1));
      expect(detail.statusHistory, hasLength(4));
      expect(detail.availableActions, <String>['acknowledge']);
    });

    test(
      'tolerates omitted or null optional/nullable fields without throwing',
      () {
        const minimalPayload = '''
{
  "id": 31,
  "reference_no": "MR-2026-0031",
  "title": "Loose lobby noticeboard frame",
  "status": "submitted",
  "priority": "low",
  "category": {"id": 4, "name": "Carpentry/Furniture"},
  "building": {"id": 1, "name": "Administration", "code": "ADM"},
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
  "assigned_by": null,
  "created_at": "2026-11-15T04:00:00Z"
}
''';

        final detail = RequestDetail.fromJson(jsonDecode(minimalPayload));
        expect(detail.id, 31);
        expect(detail.description, '');
        expect(detail.room, isNull);
        expect(detail.technician, isNull);
        expect(detail.assignedBy, isNull);
        expect(detail.reviewNote, '');
        expect(detail.completionNotes, '');
        expect(detail.assignedAt, isNull);
        expect(detail.startedAt, isNull);
        expect(detail.completedAt, isNull);
        expect(detail.closedAt, isNull);
        expect(detail.acknowledgedAt, isNull);
        expect(detail.updatedAt, detail.createdAt);
        expect(detail.attachments, isEmpty);
        expect(detail.workLogs, isEmpty);
        expect(detail.statusHistory, isEmpty);
        expect(detail.availableActions, isEmpty);
      },
    );
  });

  group('StatusTimeline labels and Asia/Manila timestamps', () {
    test('formats initial status, transitions, and "Priority changed" when from_status == to_status', () {
      final detail = _parseSampleDetail();
      final labels = detail.statusHistory
          .map((e) => e.transitionLabel)
          .toList();

      expect(labels, <String>[
        'Submitted',
        'Submitted → Under review',
        'Priority changed',
        'In progress → Completed',
      ]);
      expect(
        StatusTimeline.labelForTransition(
          fromStatus: 'assigned',
          toStatus: 'assigned',
          note: 'Priority changed from medium to urgent.',
        ),
        'Priority changed',
      );
      expect(
        StatusTimeline.labelForTransition(
          fromStatus: 'assigned',
          toStatus: 'assigned',
          note: 'Reassigned to Marco Santos.',
        ),
        'Technician reassigned',
      );
      expect(
        StatusTimeline.labelForTransition(
          fromStatus: 'submitted',
          toStatus: 'submitted',
          note: 'Updated title and room.',
        ),
        'Details updated',
      );
      expect(
        StatusTimeline.labelForTransition(
          fromStatus: 'under_review',
          toStatus: 'rejected',
        ),
        'Under review → Rejected',
      );
      expect(
        StatusTimeline.labelForTransition(
          fromStatus: 'submitted',
          toStatus: 'cancelled',
        ),
        'Submitted → Cancelled',
      );
      expect(
        StatusTimeline.formatManilaTimestamp(
          DateTime.parse('2026-11-15T00:55:00Z'),
        ),
        '15 Nov 2026, 8:55 AM',
      );
    });
  });

  group('Server-driven available_actions buttons on RequestDetailScreen', () {
    testWidgets(
      'submitted with ["edit", "add_photo"] shows enabled Edit and Add photo buttons only',
      (tester) async {
        final repo = _DetailTestRequestsRepository(
          onGet: (_) async => _parseSampleDetail(
            statusOverride: 'submitted',
            availableActionsOverride: const <String>['edit', 'add_photo'],
          ),
        );

        await tester.pumpWidget(
          _buildDetailScreenApp(requestId: 27, repository: repo),
        );
        await tester.pumpAndSettle();

        final editButtonFinder = find.byKey(const Key('request_action_edit'));
        expect(editButtonFinder, findsOneWidget);
        final editButton = tester.widget<PrimaryButton>(editButtonFinder);
        expect(editButton.onPressed, isNotNull);
        expect(find.text('Edit request'), findsOneWidget);

        final addPhotoFinder = find.byKey(
          const Key('request_action_add_photo'),
        );
        expect(addPhotoFinder, findsOneWidget);
        expect(find.text('Add evidence photo'), findsOneWidget);

        expect(find.text('Available in the next update'), findsNothing);
        expect(
          find.byKey(const Key('request_action_acknowledge')),
          findsNothing,
        );
      },
    );

    testWidgets(
      'completed with ["acknowledge"] shows enabled Acknowledge button only',
      (tester) async {
        final repo = _DetailTestRequestsRepository(
          onGet: (_) async => _parseSampleDetail(
            statusOverride: 'completed',
            availableActionsOverride: const <String>['acknowledge'],
          ),
        );

        await tester.pumpWidget(
          _buildDetailScreenApp(requestId: 27, repository: repo),
        );
        await tester.pumpAndSettle();

        final ackButtonFinder = find.byKey(
          const Key('request_action_acknowledge'),
        );
        expect(ackButtonFinder, findsOneWidget);
        final ackButton = tester.widget<PrimaryButton>(ackButtonFinder);
        expect(ackButton.onPressed, isNotNull);
        expect(find.text('Acknowledge completion'), findsOneWidget);
        expect(find.text('Available in the next update'), findsNothing);
        expect(find.byKey(const Key('request_action_edit')), findsNothing);
        expect(find.byKey(const Key('request_action_add_photo')), findsNothing);
      },
    );

    testWidgets(
      'never computes actions from status when available_actions is empty',
      (tester) async {
        // Even if status is "submitted", empty `available_actions` must show zero action buttons!
        final repo = _DetailTestRequestsRepository(
          onGet: (_) async => _parseSampleDetail(
            statusOverride: 'submitted',
            availableActionsOverride: const <String>[],
          ),
        );

        await tester.pumpWidget(
          _buildDetailScreenApp(requestId: 27, repository: repo),
        );
        await tester.pumpAndSettle();

        expect(find.byKey(const Key('request_action_edit')), findsNothing);
        expect(find.byKey(const Key('request_action_add_photo')), findsNothing);
        expect(
          find.byKey(const Key('request_action_acknowledge')),
          findsNothing,
        );
      },
    );
  });

  group('Photo gallery grouping, full-screen viewer, and error states', () {
    testWidgets(
      'groups Evidence/Before/After, shows empty message per empty group, opens zoomable viewer, and handles failed images',
      (tester) async {
        const brokenAfterUrl =
            'http://localhost:8000/media/requests/2026/11/after_sink.jpg';
        final repo = _DetailTestRequestsRepository(
          onGet: (_) async => _parseSampleDetail(),
        );

        await tester.pumpWidget(
          _buildDetailScreenApp(
            requestId: 27,
            repository: repo,
            failingImageUrls: const <String>{brokenAfterUrl},
          ),
        );
        await tester.pumpAndSettle();

        // Scroll down to Photos section
        await tester.scrollUntilVisible(
          find.byKey(const Key('photo_gallery_section_after')),
          220,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.pumpAndSettle();

        // Evidence has 1 photo, Before has 0 ("No before photos"), After has 1 broken photo ("Unavailable")
        expect(find.text('Evidence'), findsOneWidget);
        expect(find.text('Before'), findsOneWidget);
        expect(find.text('No before photos'), findsOneWidget);
        expect(find.text('After'), findsOneWidget);
        expect(find.text('Unavailable'), findsOneWidget);

        // Tap Evidence thumbnail -> opens full-screen viewer with InteractiveViewer and >=48px close target
        final evidenceThumbFinder = find.byKey(
          const Key('gallery_thumbnail_101'),
        );
        await tester.ensureVisible(evidenceThumbFinder);
        await tester.pumpAndSettle();
        await tester.tap(evidenceThumbFinder);
        await tester.pumpAndSettle();

        expect(
          find.byKey(const Key('photo_fullscreen_viewer')),
          findsOneWidget,
        );
        expect(
          find.byKey(const Key('photo_interactive_viewer')),
          findsOneWidget,
        );
        expect(find.text('Uploaded by Andrea Cruz'), findsOneWidget);

        final closeButtonSize = tester.getSize(
          find.byKey(const Key('photo_viewer_close_button')),
        );
        expect(
          closeButtonSize.width,
          greaterThanOrEqualTo(AppSpacing.minTouchTarget),
        );
        expect(
          closeButtonSize.height,
          greaterThanOrEqualTo(AppSpacing.minTouchTarget),
        );

        await tester.tap(find.byKey(const Key('photo_viewer_close_button')));
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('photo_fullscreen_viewer')), findsNothing);

        // Tap broken After thumbnail -> viewer shows "Unable to load photo" placeholder
        final brokenAfterThumbFinder = find.byKey(
          const Key('gallery_thumbnail_102'),
        );
        await tester.ensureVisible(brokenAfterThumbFinder);
        await tester.pumpAndSettle();
        await tester.tap(brokenAfterThumbFinder);
        await tester.pumpAndSettle();
        expect(find.text('Unable to load photo'), findsOneWidget);
        await tester.tap(find.byKey(const Key('photo_viewer_close_button')));
        await tester.pumpAndSettle();
      },
    );

    testWidgets(
      'shows friendly "Request not found" screen for HTTP 404 and ErrorState with Retry for transient errors',
      (tester) async {
        // 1. 404 Not Found
        final notFoundRepo = _DetailTestRequestsRepository(
          onGet: (_) async => throw ApiException(
            statusCode: 404,
            code: 'not_found',
            message: 'Not found.',
          ),
        );

        await tester.pumpWidget(
          _buildDetailScreenApp(
            scopeKey: const ValueKey<String>('not_found_scope'),
            requestId: 999,
            repository: notFoundRepo,
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('Request not found'), findsOneWidget);
        expect(find.byKey(const Key('not_found_back_button')), findsOneWidget);
        expect(notFoundRepo.getCalls, <int>[999]);

        // 2. Transient network error -> ErrorState -> Retry loads detail
        var shouldFail = true;
        final retryRepo = _DetailTestRequestsRepository(
          onGet: (_) async {
            if (shouldFail) {
              throw ApiException(
                statusCode: null,
                code: ApiException.networkErrorCode,
                message: ApiException.networkErrorMessage,
              );
            }
            return _parseSampleDetail();
          },
        );

        await tester.pumpWidget(
          _buildDetailScreenApp(
            scopeKey: const ValueKey<String>('retry_scope'),
            requestId: 27,
            repository: retryRepo,
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text(ApiException.networkErrorMessage), findsOneWidget);
        shouldFail = false;
        await tester.tap(find.text('Retry'));
        await tester.pumpAndSettle();

        expect(
          find.text('Leaking sink trap in Chemistry Lab prep area'),
          findsOneWidget,
        );
        expect(retryRepo.getCalls, <int>[27, 27]);
      },
    );
  });

  group('RequestDetailScreen required mobile viewports @ 1.3x text scale', () {
    testScreenAtRequiredViewports(
      'RequestDetailScreen populated view renders and scrolls without overflow',
      buildApp: () => _buildDetailScreenApp(
        requestId: 27,
        repository: _DetailTestRequestsRepository(
          onGet: (_) async => _parseSampleDetail(),
        ),
      ),
      verify: (tester, viewport) async {
        expect(find.text('MR-2026-0027'), findsWidgets);
        expect(
          find.text('Leaking sink trap in Chemistry Lab prep area'),
          findsOneWidget,
        );

        // Scroll through the entire screen to ensure timeline & work logs also lay out cleanly at 1.3x
        await tester.scrollUntilVisible(
          find.text('Priority changed'),
          240,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.pumpAndSettle();
        expect(find.text('Priority changed'), findsOneWidget);

        await tester.scrollUntilVisible(
          find.text(
            'Shut off under-sink valve and disassembled worn PVC trap.',
          ),
          240,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.pumpAndSettle();
      },
    );

    testScreenAtRequiredViewports(
      'RequestDetailScreen 404 Request not found state renders without overflow',
      buildApp: () => _buildDetailScreenApp(
        requestId: 404,
        repository: _DetailTestRequestsRepository(
          onGet: (_) async => throw ApiException(
            statusCode: 404,
            code: 'not_found',
            message: 'Request not found.',
          ),
        ),
      ),
      verify: (tester, viewport) async {
        expect(find.text('Request not found'), findsOneWidget);
      },
    );
  });
}

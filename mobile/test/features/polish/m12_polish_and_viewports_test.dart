import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:campusfix/app.dart';
import 'package:campusfix/core/network/paged_response.dart';
import 'package:campusfix/core/theme/app_theme.dart';
import 'package:campusfix/core/theme/app_tokens.dart';
import 'package:campusfix/core/widgets/offline_banner.dart';
import 'package:campusfix/core/widgets/request_photo_gallery.dart';
import 'package:campusfix/features/auth/application/session_controller.dart';
import 'package:campusfix/features/auth/application/session_state.dart';
import 'package:campusfix/features/auth/data/auth_repository.dart';
import 'package:campusfix/features/auth/data/session_storage.dart';
import 'package:campusfix/features/auth/domain/auth_user.dart';
import 'package:campusfix/features/auth/presentation/admin_notice_screen.dart';
import 'package:campusfix/features/auth/presentation/login_screen.dart';
import 'package:campusfix/features/auth/presentation/session_bootstrap_screen.dart';
import 'package:campusfix/features/auth/presentation/unknown_role_screen.dart';
import 'package:campusfix/features/notifications/data/notifications_repository.dart';
import 'package:campusfix/features/notifications/domain/notification_models.dart';
import 'package:campusfix/features/notifications/presentation/notifications_screen.dart';
import 'package:campusfix/features/profile/presentation/change_password_screen.dart';
import 'package:campusfix/features/profile/presentation/edit_profile_screen.dart';
import 'package:campusfix/features/profile/presentation/profile_screen.dart';
import 'package:campusfix/features/requests/data/lookups_repository.dart';
import 'package:campusfix/features/requests/data/requests_repository.dart';
import 'package:campusfix/features/requests/domain/request_models.dart';
import 'package:campusfix/features/requests/presentation/add_evidence_photos_screen.dart';
import 'package:campusfix/features/requests/presentation/edit_request_screen.dart';
import 'package:campusfix/features/requests/presentation/home_screen.dart';
import 'package:campusfix/features/requests/presentation/new_request_screen.dart';
import 'package:campusfix/features/requests/presentation/request_detail_screen.dart';
import 'package:campusfix/features/technician/presentation/add_technician_photos_screen.dart';
import 'package:campusfix/features/technician/presentation/complete_job_screen.dart';
import 'package:campusfix/features/technician/presentation/technician_jobs_screen.dart';
import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../helpers/pump_app.dart';
import '../auth/auth_fakes.dart';
import '../requests/requests_list_and_home_screen_test.dart'
    show FakeRequestsRepository;

final Uint8List _kDotPng = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z/C/HgAGgwJ/lK3Q6wAAAABJRU5ErkJggg==',
);

const List<Size> _kAllPolishViewports = <Size>[
  Size(360, 640),
  Size(390, 844),
  Size(600, 960),
];

class _PolishConnectivity implements ConnectivitySource {
  const _PolishConnectivity(this.results);
  final List<ConnectivityResult> results;

  @override
  Future<List<ConnectivityResult>> checkConnectivity() async => results;

  @override
  Stream<List<ConnectivityResult>> get onConnectivityChanged =>
      const Stream<List<ConnectivityResult>>.empty();
}

class _PolishGalleryRenderer implements GalleryImageRenderer {
  const _PolishGalleryRenderer();

  @override
  Widget buildImage({
    required BuildContext context,
    required String imageUrl,
    required BoxFit fit,
    required WidgetBuilder onError,
  }) {
    if (imageUrl.trim().isEmpty) return onError(context);
    return Image.memory(_kDotPng, fit: fit);
  }
}

class _FixedSessionNotifier extends SessionController {
  _FixedSessionNotifier(this._fixed);
  final SessionState _fixed;

  @override
  SessionState build() => _fixed;
}

class _PolishLookupsRepository implements LookupsRepository {
  const _PolishLookupsRepository();

  @override
  Future<List<Category>> listCategories() async => const <Category>[
    Category(id: 1, name: 'Electrical'),
    Category(id: 2, name: 'Plumbing'),
  ];

  @override
  Future<List<Building>> listBuildings() async => const <Building>[
    Building(id: 2, name: 'Science Complex', code: 'SCI'),
  ];

  @override
  Future<List<Room>> listRooms({required int buildingId}) async => const <Room>[
    Room(
      id: 5,
      building: 2,
      buildingName: 'Science Complex',
      buildingCode: 'SCI',
      name: 'Chem Lab 204',
      floor: '2F',
    ),
  ];
}

class _PolishNotificationsRepository implements NotificationsRepository {
  const _PolishNotificationsRepository();

  @override
  Future<PagedResponse<NotificationItem>> list({int? page}) async {
    return PagedResponse<NotificationItem>(
      count: 1,
      next: null,
      previous: null,
      results: <NotificationItem>[
        NotificationItem(
          id: 1,
          requestId: 42,
          referenceNo: 'MR-2026-0042',
          title: 'Request assigned',
          message: 'Marco Santos is assigned to MR-2026-0042.',
          isRead: false,
          createdAt: DateTime.utc(2026, 11, 29, 8, 30),
        ),
      ],
    );
  }

  @override
  Future<PagedResponse<NotificationItem>> listFromUrl(String nextUrl) async {
    return PagedResponse<NotificationItem>(
      count: 1,
      next: null,
      previous: null,
      results: const <NotificationItem>[],
    );
  }

  @override
  Future<NotificationItem> markRead(int id) async {
    return NotificationItem(
      id: id,
      requestId: 42,
      referenceNo: 'MR-2026-0042',
      title: 'Request assigned',
      message: 'Marco Santos is assigned to MR-2026-0042.',
      isRead: true,
      createdAt: DateTime.utc(2026, 11, 29, 8, 30),
    );
  }

  @override
  Future<int> markAllRead() async => 0;

  @override
  Future<int> getUnreadCount() async => 1;

  @override
  Future<void> deleteNotification(int id) async {}

  @override
  Future<int> clearReadNotifications() async => 0;
}

RequestDetail _sampleDetail({
  String status = 'submitted',
  List<String> availableActions = const <String>['edit', 'add_photo'],
}) {
  final ts = DateTime.utc(2026, 11, 29, 8, 0);
  return RequestDetail(
    id: 42,
    referenceNo: 'MR-2026-0042',
    title: 'Replace flickering LED panel in Science Lecture Hall',
    description: 'Front row panel flickers continuously.',
    status: status,
    priority: 'high',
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
    assignedAt: null,
    startedAt: null,
    completedAt: null,
    closedAt: null,
    acknowledgedAt: null,
    createdAt: ts,
    updatedAt: ts,
    availableActions: availableActions,
  );
}

Widget _wrapPolishScreen(
  Widget screen, {
  SessionState? session,
  List<ConnectivityResult> connectivity = const <ConnectivityResult>[
    ConnectivityResult.none,
  ],
}) {
  final effectiveSession =
      session ?? SessionAuthenticated(user: buildTestUser(role: 'requester'));
  final summary = RequestSummary(
    id: 42,
    referenceNo: 'MR-2026-0042',
    title: 'Replace flickering LED panel in Science Lecture Hall',
    status: 'assigned',
    priority: 'high',
    category: const Category(id: 1, name: 'Electrical'),
    building: const Building(id: 2, name: 'Science Complex', code: 'SCI'),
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
    createdAt: DateTime.utc(2026, 11, 29, 8, 0),
    updatedAt: DateTime.utc(2026, 11, 29, 8, 0),
  );
  final reqRepo = FakeRequestsRepository(
    onList: ({status, page}) async => PagedResponse<RequestSummary>(
      count: 1,
      next: null,
      previous: null,
      results: <RequestSummary>[summary],
    ),
    onGet: (_) async => _sampleDetail(),
  );

  return ProviderScope(
    overrides: [
      sessionStorageProvider.overrideWithValue(SessionStorage.inMemory()),
      authRepositoryProvider.overrideWithValue(FakeAuthRepository()),
      requestsRepositoryProvider.overrideWithValue(reqRepo),
      lookupsRepositoryProvider.overrideWithValue(
        const _PolishLookupsRepository(),
      ),
      notificationsRepositoryProvider.overrideWithValue(
        const _PolishNotificationsRepository(),
      ),
      sessionControllerProvider.overrideWith(
        () => _FixedSessionNotifier(effectiveSession),
      ),
      connectivitySourceProvider.overrideWithValue(
        _PolishConnectivity(connectivity),
      ),
      galleryImageRendererProvider.overrideWithValue(
        const _PolishGalleryRenderer(),
      ),
    ],
    child: MaterialApp(theme: AppTheme.light, home: screen),
  );
}

void main() {
  setUpAll(configureOfflineTestEnvironment);

  group(
    'M12 Release configuration, HTTPS-only manifests, and version audit',
    () {
      test('verifies version 1.0.0+1, release key.properties signing config, adaptive icon/splash assets, and zero cleartext in main/profile manifests', () {
        final pubspec = File('pubspec.yaml').readAsStringSync();
        expect(pubspec, contains('version: 1.0.0+1'));

        final mainManifest = File('android/app/src/main/AndroidManifest.xml')
            .readAsStringSync();
        expect(mainManifest, contains('android.permission.INTERNET'));
        expect(mainManifest, contains('android:label="CampusFix"'));
        expect(mainManifest.contains('usesCleartextTraffic'), isFalse);
        expect(mainManifest.contains('networkSecurityConfig'), isFalse);

        final profileManifest = File(
          'android/app/src/profile/AndroidManifest.xml',
        ).readAsStringSync();
        expect(profileManifest.contains('usesCleartextTraffic'), isFalse);
        expect(profileManifest.contains('networkSecurityConfig'), isFalse);

        // Debug cleartext is isolated strictly to android/app/src/debug/.
        final debugManifest = File('android/app/src/debug/AndroidManifest.xml')
            .readAsStringSync();
        final debugNetConfig = File(
          'android/app/src/debug/res/xml/network_security_config.xml',
        ).readAsStringSync();
        expect(debugManifest, contains('network_security_config'));
        expect(debugNetConfig, contains('cleartextTrafficPermitted="true"'));

        // Release signing reads gitignored android/key.properties and no keystore exists in repo.
        final gradleKts = File('android/app/build.gradle.kts')
            .readAsStringSync();
        final mobileGitignore = File('.gitignore').readAsStringSync();
        expect(gradleKts, contains('rootProject.file("key.properties")'));
        expect(gradleKts, contains('create("release")'));
        expect(mobileGitignore, contains('android/key.properties'));
        expect(mobileGitignore, contains('*.jks'));
        final keystoreFiles = Directory('.')
            .listSync(recursive: true, followLinks: false)
            .whereType<File>()
            .where(
              (f) => f.path.endsWith('.jks') || f.path.endsWith('.keystore'),
            );
        expect(keystoreFiles, isEmpty);

        // Launcher adaptive icon and accent splash resources exist.
        expect(
          File('android/app/src/main/res/mipmap-anydpi-v26/ic_launcher.xml')
              .existsSync(),
          isTrue,
        );
        expect(
          File('android/app/src/main/res/drawable/ic_launcher_foreground.xml')
              .existsSync(),
          isTrue,
        );
        expect(
          File('android/app/src/main/res/drawable/ic_splash_mark.xml')
              .existsSync(),
          isTrue,
        );
      });
    },
  );

  group('M12 Comprehensive viewport audit across 360x640, 390x844, and 600x960 @ 1.3x text scale', () {
    final screensUnderAudit = <String, Widget Function()>{
      'LoginScreen': () => _wrapPolishScreen(
        const LoginScreen(),
        session: const SessionUnauthenticated(
          infoMessage: 'Your session expired',
        ),
      ),
      'SessionBootstrapScreen (checking)': () => _wrapPolishScreen(
        const SessionBootstrapScreen(),
        session: const SessionChecking(),
      ),
      'SessionBootstrapScreen (recoverable error)': () => _wrapPolishScreen(
        const SessionBootstrapScreen(),
        session: const SessionCheckFailed(
          message: 'Unable to reach server. Check your connection.',
        ),
      ),
      'AdminNoticeScreen': () => _wrapPolishScreen(
        const AdminNoticeScreen(),
        session: SessionAuthenticated(user: buildTestUser(role: 'admin')),
      ),
      'UnknownRoleScreen': () => _wrapPolishScreen(
        const UnknownRoleScreen(),
        session: SessionUnknownRole(user: buildTestUser(role: 'auditor')),
      ),
      'RequesterHomeScreen': () =>
          _wrapPolishScreen(const RequesterHomeScreen()),
      'NewRequestScreen': () => _wrapPolishScreen(const NewRequestScreen()),
      'EditRequestScreen': () =>
          _wrapPolishScreen(EditRequestScreen(initialDetail: _sampleDetail())),
      'AddEvidencePhotosScreen': () => _wrapPolishScreen(
        const AddEvidencePhotosScreen(
          requestId: 42,
          referenceNo: 'MR-2026-0042',
          existingEvidenceCount: 1,
        ),
      ),
      'RequestDetailScreen (requester)': () =>
          _wrapPolishScreen(const RequestDetailScreen(requestId: 42)),
      'RequestDetailScreen (technician)': () => _wrapPolishScreen(
        const RequestDetailScreen(requestId: 42),
        session: SessionAuthenticated(
          user: buildTestUser(id: 2, role: 'technician'),
        ),
      ),
      'RequestPhotoViewerScreen': () => _wrapPolishScreen(
        const RequestPhotoViewerScreen(
          sectionTitle: 'After photos',
          photo: GalleryPhotoItem(
            id: 201,
            kind: 'after',
            imageUrl: 'http://localhost:8000/media/after_201.png',
            uploadedByName: 'Marco Santos',
          ),
        ),
      ),
      'ConfigErrorApp': () => const ConfigErrorApp(
        message: 'Insecure API_BASE_URL: release builds require https.',
      ),
      'TechnicianJobsScreen': () => _wrapPolishScreen(
        const TechnicianJobsScreen(),
        session: SessionAuthenticated(
          user: buildTestUser(id: 2, role: 'technician'),
        ),
      ),
      'AddTechnicianPhotosScreen': () => _wrapPolishScreen(
        const AddTechnicianPhotosScreen(
          requestId: 42,
          referenceNo: 'MR-2026-0042',
          existingBeforeCount: 1,
          existingAfterCount: 1,
        ),
        session: SessionAuthenticated(
          user: buildTestUser(id: 2, role: 'technician'),
        ),
      ),
      'CompleteJobScreen': () => _wrapPolishScreen(
        const CompleteJobScreen(
          requestId: 42,
          referenceNo: 'MR-2026-0042',
          existingAfterCount: 0,
        ),
        session: SessionAuthenticated(
          user: buildTestUser(id: 2, role: 'technician'),
        ),
      ),
      'NotificationsScreen': () =>
          _wrapPolishScreen(const NotificationsScreen()),
      'ProfileScreen': () => _wrapPolishScreen(const ProfileScreen()),
      'EditProfileScreen': () =>
          _wrapPolishScreen(EditProfileScreen(initialUser: buildTestUser())),
      'ChangePasswordScreen': () =>
          _wrapPolishScreen(const ChangePasswordScreen()),
    };

    for (final entry in screensUnderAudit.entries) {
      for (final viewport in _kAllPolishViewports) {
        testWidgets(
          '${entry.key} renders cleanly without overflow (${viewport.width.toInt()}x${viewport.height.toInt()} @ 1.3x)',
          (tester) async {
            await pumpIsolatedScreenAtViewport(
              tester,
              viewport: viewport,
              app: entry.value(),
              verify: (tester, _) async {
                // Verify every visible FilledButton and OutlinedButton meets >= 48px touch target height.
                for (final element in find.byType(FilledButton).evaluate()) {
                  final box = element.renderObject as RenderBox?;
                  if (box != null && box.hasSize) {
                    expect(
                      box.size.height,
                      greaterThanOrEqualTo(AppSpacing.minTouchTarget),
                    );
                  }
                }
                for (final element in find.byType(OutlinedButton).evaluate()) {
                  final box = element.renderObject as RenderBox?;
                  if (box != null && box.hasSize) {
                    expect(
                      box.size.height,
                      greaterThanOrEqualTo(AppSpacing.minTouchTarget),
                    );
                  }
                }
              },
            );
          },
        );
      }
    }
  });

  group('Full role-shell navigation at 600x960 tablet viewport @ 1.3x', () {
    testWidgets(
      'RequesterShell switches across Requests, Alerts, and Profile without overflow on 600x960 @ 1.3x',
      (tester) async {
        await pumpIsolatedScreenAtViewport(
          tester,
          viewport: const Size(600, 960),
          app: ProviderScope(
            overrides: [
              sessionStorageProvider.overrideWithValue(
                SessionStorage.inMemory(
                  initialValues: const <String, String>{
                    SessionStorage.tokenKey: 'tok_tab_req',
                    SessionStorage.expiresAtKey: kValidFutureExpiry,
                  },
                ),
              ),
              authRepositoryProvider.overrideWithValue(
                FakeAuthRepository(
                  onFetchCurrentUser: () async => buildTestUser(),
                ),
              ),
              requestsRepositoryProvider.overrideWithValue(
                FakeRequestsRepository(),
              ),
              lookupsRepositoryProvider.overrideWithValue(
                const _PolishLookupsRepository(),
              ),
              notificationsRepositoryProvider.overrideWithValue(
                const _PolishNotificationsRepository(),
              ),
              connectivitySourceProvider.overrideWithValue(
                const _PolishConnectivity(<ConnectivityResult>[
                  ConnectivityResult.wifi,
                ]),
              ),
            ],
            child: const CampusFixApp(),
          ),
          verify: (tester, _) async {
            await tester.tap(find.text('Alerts'));
            await tester.pumpAndSettle();
            expect(find.byType(NotificationsScreen), findsOneWidget);

            await tester.tap(find.text('Profile'));
            await tester.pumpAndSettle();
            expect(find.byType(ProfileScreen), findsOneWidget);
          },
        );
      },
    );
  });
}

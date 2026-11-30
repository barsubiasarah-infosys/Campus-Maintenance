import 'dart:async';

import 'package:campusfix/app.dart';
import 'package:campusfix/core/network/api_client.dart';
import 'package:campusfix/core/network/api_exception.dart';
import 'package:campusfix/core/network/auth_interceptor.dart';
import 'package:campusfix/core/router/app_router.dart';
import 'package:campusfix/features/auth/application/session_state.dart';
import 'package:campusfix/features/auth/data/auth_repository.dart';
import 'package:campusfix/features/auth/data/session_storage.dart';
import 'package:campusfix/features/auth/domain/auth_user.dart';
import 'package:campusfix/features/auth/presentation/admin_notice_screen.dart';
import 'package:campusfix/features/auth/presentation/role_shells.dart';
import 'package:campusfix/features/auth/presentation/unknown_role_screen.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../helpers/pump_app.dart';
import 'auth_fakes.dart';

void main() {
  setUpAll(configureOfflineTestEnvironment);

  group('Pure redirect guard convergence (no redirect loops)', () {
    test('every SessionState converges in at most one redirect hop', () {
      final states = <SessionState>[
        const SessionChecking(),
        const SessionCheckFailed(message: 'Network down'),
        const SessionUnauthenticated(),
        SessionAuthenticated(user: buildTestUser(role: 'requester')),
        SessionAuthenticated(user: buildTestUser(role: 'technician')),
        SessionAuthenticated(user: buildTestUser(role: 'admin')),
        SessionUnknownRole(user: buildTestUser(role: 'supervisor')),
      ];

      const samplePaths = <String>[
        '/',
        AppRoutes.startup,
        AppRoutes.login,
        AppRoutes.signup,
        AppRoutes.adminNotice,
        AppRoutes.accessDenied,
        AppRoutes.requesterRequests,
        AppRoutes.requesterAlerts,
        AppRoutes.requesterProfile,
        AppRoutes.newRequest,
        '/requests/42',
        AppRoutes.technicianJobs,
        AppRoutes.technicianAlerts,
        AppRoutes.technicianProfile,
      ];

      for (final state in states) {
        for (final path in samplePaths) {
          final firstHop = resolveSessionRedirect(state, path);
          if (firstHop != null) {
            final secondHop = resolveSessionRedirect(state, firstHop);
            expect(
              secondHop,
              isNull,
              reason:
                  'Redirect from "$path" -> "$firstHop" under $state must settle in 1 hop',
            );
          }
        }
      }

      expect(
        resolveSessionRedirect(
          const SessionUnauthenticated(),
          AppRoutes.signup,
        ),
        isNull,
      );
      expect(
        resolveSessionRedirect(
          SessionAuthenticated(user: buildTestUser(role: 'requester')),
          AppRoutes.signup,
        ),
        AppRoutes.requesterRequests,
      );
    });
  });

  group('Startup loading and recoverable network failure navigation', () {
    testWidgets(
      'holds startup loading screen without flashing Login or protected shells',
      (tester) async {
        configureOfflineTestEnvironment();
        final meCompleter = Completer<AuthUser>();
        final storage = SessionStorage.inMemory(
          initialValues: const <String, String>{
            SessionStorage.tokenKey: 'tok_pending',
            SessionStorage.expiresAtKey: kValidFutureExpiry,
          },
        );
        final repo = FakeAuthRepository(
          onFetchCurrentUser: () => meCompleter.future,
        );

        late ProviderContainer container;
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              sessionStorageProvider.overrideWithValue(storage),
              authRepositoryProvider.overrideWithValue(repo),
            ],
            child: Builder(
              builder: (context) {
                container = ProviderScope.containerOf(context, listen: false);
                return const CampusFixApp();
              },
            ),
          ),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 50));

        // Neither Login nor RequesterShell may appear while /auth/me/ is pending!
        expect(find.text('Checking your session...'), findsOneWidget);
        expect(find.byKey(const Key('login_email_field')), findsNothing);
        expect(find.byType(RequesterShell), findsNothing);

        // Attempting to navigate to a protected route during loading stays on /startup.
        container.read(appRouterProvider).go(AppRoutes.requesterRequests);
        await tester.pump();
        expect(find.text('Checking your session...'), findsOneWidget);
        expect(find.byType(RequesterShell), findsNothing);

        meCompleter.complete(buildTestUser(role: 'requester'));
        await tester.pumpAndSettle();

        expect(find.byType(RequesterShell), findsOneWidget);
      },
    );

    testWidgets(
      'shows recoverable startup error without erasing credentials and retries into shell',
      (tester) async {
        configureOfflineTestEnvironment();
        var failNetwork = true;
        final storage = SessionStorage.inMemory(
          initialValues: const <String, String>{
            SessionStorage.tokenKey: 'tok_keep_me',
            SessionStorage.expiresAtKey: kValidFutureExpiry,
          },
        );
        final repo = FakeAuthRepository(
          onFetchCurrentUser: () async {
            if (failNetwork) {
              throw ApiException(
                statusCode: null,
                code: ApiException.networkErrorCode,
                message: ApiException.networkErrorMessage,
              );
            }
            return buildTestUser(role: 'technician');
          },
        );

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              sessionStorageProvider.overrideWithValue(storage),
              authRepositoryProvider.overrideWithValue(repo),
            ],
            child: const CampusFixApp(),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('Unable to verify your session'), findsOneWidget);
        expect(find.text(ApiException.networkErrorMessage), findsOneWidget);
        expect(await storage.readToken(), 'tok_keep_me');

        failNetwork = false;
        await tester.tap(find.text('Retry'));
        await tester.pumpAndSettle();

        expect(find.byType(TechnicianShell), findsOneWidget);
      },
    );
  });

  group('Role-based shells, isolation, logout, and session expiration redirects', () {
    testWidgets(
      'routes requester to RequesterShell and blocks other roles or login',
      (tester) async {
        configureOfflineTestEnvironment();
        final storage = SessionStorage.inMemory(
          initialValues: const <String, String>{
            SessionStorage.tokenKey: 'tok_req',
            SessionStorage.expiresAtKey: kValidFutureExpiry,
          },
        );
        final repo = FakeAuthRepository(
          onFetchCurrentUser: () async => buildTestUser(role: 'requester'),
        );

        late ProviderContainer container;
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              sessionStorageProvider.overrideWithValue(storage),
              authRepositoryProvider.overrideWithValue(repo),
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

        expect(find.byType(RequesterShell), findsOneWidget);
        expect(find.text('Requests'), findsOneWidget);
        expect(find.text('Alerts'), findsOneWidget);
        expect(find.text('Profile'), findsOneWidget);

        // Authenticated user cannot stay on /login or visit /technician/jobs.
        final router = container.read(appRouterProvider);
        router.go(AppRoutes.login);
        await tester.pumpAndSettle();
        expect(find.byType(RequesterShell), findsOneWidget);
        expect(find.byKey(const Key('login_email_field')), findsNothing);

        router.go(AppRoutes.technicianJobs);
        await tester.pumpAndSettle();
        expect(find.byType(RequesterShell), findsOneWidget);
        expect(find.byType(TechnicianShell), findsNothing);
      },
    );

    testWidgets(
      'routes technician to TechnicianShell with Jobs, Alerts, Profile',
      (tester) async {
        configureOfflineTestEnvironment();
        final storage = SessionStorage.inMemory(
          initialValues: const <String, String>{
            SessionStorage.tokenKey: 'tok_tech',
            SessionStorage.expiresAtKey: kValidFutureExpiry,
          },
        );
        final repo = FakeAuthRepository(
          onFetchCurrentUser: () async => buildTestUser(
            id: 2,
            email: 'tech1@campusfix.test',
            firstName: 'Marco',
            lastName: 'Santos',
            role: 'technician',
          ),
        );

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              sessionStorageProvider.overrideWithValue(storage),
              authRepositoryProvider.overrideWithValue(repo),
            ],
            child: const CampusFixApp(),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.byType(TechnicianShell), findsOneWidget);
        expect(find.text('Jobs'), findsOneWidget);
        expect(find.text('Alerts'), findsOneWidget);
        expect(find.text('Profile'), findsOneWidget);
      },
    );

    testWidgets(
      'routes admin to AdminNoticeScreen with exact web dashboard notice and Sign out',
      (tester) async {
        configureOfflineTestEnvironment();
        final storage = SessionStorage.inMemory(
          initialValues: const <String, String>{
            SessionStorage.tokenKey: 'tok_admin',
            SessionStorage.expiresAtKey: kValidFutureExpiry,
          },
        );
        final repo = FakeAuthRepository(
          onFetchCurrentUser: () async => buildTestUser(
            id: 1,
            email: 'admin@campusfix.test',
            firstName: 'Elena',
            lastName: 'Soriano',
            role: 'admin',
          ),
        );

        late ProviderContainer container;
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              sessionStorageProvider.overrideWithValue(storage),
              authRepositoryProvider.overrideWithValue(repo),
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

        expect(find.byType(AdminNoticeScreen), findsOneWidget);
        expect(find.text('Please use the web dashboard.'), findsOneWidget);

        await tester.tap(find.text('Sign out'));
        await tester.pumpAndSettle();

        expect(find.byKey(const Key('login_email_field')), findsOneWidget);

        // Attempting to navigate back to /admin-notice after logout is blocked.
        container.read(appRouterProvider).go(AppRoutes.adminNotice);
        await tester.pumpAndSettle();
        expect(find.byType(AdminNoticeScreen), findsNothing);
        expect(find.byKey(const Key('login_email_field')), findsOneWidget);
      },
    );

    testWidgets(
      'routes unknown role to UnknownRoleScreen and never defaults to RequesterShell',
      (tester) async {
        configureOfflineTestEnvironment();
        final storage = SessionStorage.inMemory(
          initialValues: const <String, String>{
            SessionStorage.tokenKey: 'tok_unknown',
            SessionStorage.expiresAtKey: kValidFutureExpiry,
          },
        );
        final repo = FakeAuthRepository(
          onFetchCurrentUser: () async => buildTestUser(role: 'auditor'),
        );

        late ProviderContainer container;
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              sessionStorageProvider.overrideWithValue(storage),
              authRepositoryProvider.overrideWithValue(repo),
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

        expect(find.byType(UnknownRoleScreen), findsOneWidget);
        expect(find.text('Access denied'), findsOneWidget);
        expect(find.byType(RequesterShell), findsNothing);

        container.read(appRouterProvider).go(AppRoutes.requesterRequests);
        await tester.pumpAndSettle();
        expect(find.byType(RequesterShell), findsNothing);
        expect(find.byType(UnknownRoleScreen), findsOneWidget);
      },
    );

    testWidgets(
      'blocks unauthenticated access to protected routes and redirects on session expiration',
      (tester) async {
        configureOfflineTestEnvironment();
        final storage = SessionStorage.inMemory(
          initialValues: const <String, String>{
            SessionStorage.tokenKey: 'tok_expiring',
            SessionStorage.expiresAtKey: kValidFutureExpiry,
          },
        );
        final dispatcher = SessionExpirationDispatcher();
        final repo = FakeAuthRepository(
          onFetchCurrentUser: () async => buildTestUser(role: 'requester'),
        );

        late ProviderContainer container;
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              sessionStorageProvider.overrideWithValue(storage),
              sessionExpirationDispatcherProvider.overrideWithValue(dispatcher),
              authRepositoryProvider.overrideWithValue(repo),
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
        expect(find.byType(RequesterShell), findsOneWidget);

        // Simulate M2 AuthInterceptor firing a 401 expiration notice mid-session.
        await storage.clear();
        await dispatcher.notify(
          const SessionExpirationNotice(
            reason: SessionExpirationReason.tokenExpired,
            code: ApiException.tokenExpiredCode,
            message: ApiException.sessionExpiredMessage,
          ),
        );
        await tester.pumpAndSettle();

        expect(find.byType(RequesterShell), findsNothing);
        expect(find.byKey(const Key('login_email_field')), findsOneWidget);
        expect(find.text(ApiException.sessionExpiredMessage), findsOneWidget);

        // Protected routes must remain inaccessible while unauthenticated.
        final router = container.read(appRouterProvider);
        for (final protectedRoute in <String>[
          AppRoutes.requesterRequests,
          AppRoutes.requesterProfile,
          AppRoutes.technicianJobs,
          AppRoutes.adminNotice,
          AppRoutes.accessDenied,
        ]) {
          router.go(protectedRoute);
          await tester.pumpAndSettle();
          expect(find.byKey(const Key('login_email_field')), findsOneWidget);
        }
      },
    );
  });
}

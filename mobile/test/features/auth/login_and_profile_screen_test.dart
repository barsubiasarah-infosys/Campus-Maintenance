import 'dart:async';

import 'package:campusfix/app.dart';
import 'package:campusfix/core/network/api_client.dart';
import 'package:campusfix/core/network/api_exception.dart';
import 'package:campusfix/core/network/auth_interceptor.dart';
import 'package:campusfix/features/auth/application/session_controller.dart';
import 'package:campusfix/features/auth/application/session_state.dart';
import 'package:campusfix/features/auth/data/auth_repository.dart';
import 'package:campusfix/features/auth/data/session_storage.dart';
import 'package:campusfix/features/auth/domain/auth_user.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../helpers/pump_app.dart';
import 'auth_fakes.dart';

Widget _buildAuthTestApp({
  required SessionStore sessionStore,
  required AuthRepository authRepository,
  SessionExpirationDispatcher? expirationDispatcher,
}) {
  return ProviderScope(
    overrides: [
      sessionStorageProvider.overrideWithValue(sessionStore),
      authRepositoryProvider.overrideWithValue(authRepository),
      if (expirationDispatcher != null)
        sessionExpirationDispatcherProvider.overrideWithValue(
          expirationDispatcher,
        ),
    ],
    child: const CampusFixApp(),
  );
}

void main() {
  setUpAll(configureOfflineTestEnvironment);

  group('Viewport & 1.3x text-scale checks for Login and Profile screens', () {
    testScreenAtRequiredViewports(
      'LoginScreen renders cleanly with keyboard inset without overflow',
      buildApp: () => MediaQuery(
        data: const MediaQueryData(viewInsets: EdgeInsets.only(bottom: 240)),
        child: _buildAuthTestApp(
          sessionStore: SessionStorage.inMemory(),
          authRepository: FakeAuthRepository(),
        ),
      ),
      verify: (tester, viewport) async {
        expect(find.byKey(const Key('login_email_field')), findsOneWidget);
        expect(find.byKey(const Key('login_password_field')), findsOneWidget);
        expect(find.byKey(const Key('login_submit_button')), findsOneWidget);
      },
    );

    testScreenAtRequiredViewports(
      'ProfileScreen renders full and empty optional fields without overflow',
      buildApp: () => _buildAuthTestApp(
        sessionStore: SessionStorage.inMemory(
          initialValues: const <String, String>{
            SessionStorage.tokenKey: 'tok_profile',
            SessionStorage.expiresAtKey: kValidFutureExpiry,
          },
        ),
        authRepository: FakeAuthRepository(
          onFetchCurrentUser: () async =>
              buildTestUser(phone: '', department: ''),
        ),
      ),
      verify: (tester, viewport) async {
        await tester.tap(find.text('Profile'));
        await tester.pumpAndSettle();

        expect(find.text('Andrea Cruz'), findsOneWidget);
        expect(find.text('requester1@campusfix.test'), findsOneWidget);
        expect(find.text('Not specified'), findsNWidgets(2));
        expect(
          find.byKey(const Key('profile_sign_out_button')),
          findsOneWidget,
        );
      },
    );

    testScreenAtRequiredViewports(
      'AdminNoticeScreen renders without overflow at 1.3x text scale',
      buildApp: () => _buildAuthTestApp(
        sessionStore: SessionStorage.inMemory(
          initialValues: const <String, String>{
            SessionStorage.tokenKey: 'tok_admin_vp',
            SessionStorage.expiresAtKey: kValidFutureExpiry,
          },
        ),
        authRepository: FakeAuthRepository(
          onFetchCurrentUser: () async => buildTestUser(
            id: 1,
            email: 'admin@campusfix.test',
            firstName: 'Elena',
            lastName: 'Soriano',
            role: 'admin',
          ),
        ),
      ),
      verify: (tester, viewport) async {
        expect(find.text('Please use the web dashboard.'), findsOneWidget);
        expect(find.text('Sign out'), findsOneWidget);
      },
    );

    testScreenAtRequiredViewports(
      'UnknownRoleScreen renders without overflow at 1.3x text scale',
      buildApp: () => _buildAuthTestApp(
        sessionStore: SessionStorage.inMemory(
          initialValues: const <String, String>{
            SessionStorage.tokenKey: 'tok_unknown_vp',
            SessionStorage.expiresAtKey: kValidFutureExpiry,
          },
        ),
        authRepository: FakeAuthRepository(
          onFetchCurrentUser: () async => buildTestUser(role: 'supervisor'),
        ),
      ),
      verify: (tester, viewport) async {
        expect(find.text('Access denied'), findsOneWidget);
        expect(find.text('Sign out'), findsOneWidget);
      },
    );

    testScreenAtRequiredViewports(
      'SessionBootstrapScreen recoverable error state renders without overflow',
      buildApp: () => _buildAuthTestApp(
        sessionStore: SessionStorage.inMemory(
          initialValues: const <String, String>{
            SessionStorage.tokenKey: 'tok_boot_err',
            SessionStorage.expiresAtKey: kValidFutureExpiry,
          },
        ),
        authRepository: FakeAuthRepository(
          onFetchCurrentUser: () async => throw ApiException(
            statusCode: null,
            code: ApiException.networkErrorCode,
            message: ApiException.networkErrorMessage,
          ),
        ),
      ),
      verify: (tester, viewport) async {
        expect(find.text('Unable to verify your session'), findsOneWidget);
        expect(find.text('Retry'), findsOneWidget);
        expect(find.text('Sign out'), findsOneWidget);
      },
    );
  });

  group(
    'LoginScreen validation, persistence, error handling, and concurrency',
    () {
      testWidgets('validates empty email and empty password locally', (
        tester,
      ) async {
        configureOfflineTestEnvironment();
        final repo = FakeAuthRepository();

        await tester.pumpWidget(
          _buildAuthTestApp(
            sessionStore: SessionStorage.inMemory(),
            authRepository: repo,
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.byKey(const Key('login_submit_button')));
        await tester.pump();

        expect(find.text('Email is required.'), findsOneWidget);
        expect(find.text('Password is required.'), findsOneWidget);
        expect(repo.loginCalls, isEmpty);

        // Enter email only, leave password blank.
        await tester.enterText(
          find.byKey(const Key('login_email_field')),
          'requester1@campusfix.test',
        );
        await tester.tap(find.byKey(const Key('login_submit_button')));
        await tester.pump();

        expect(find.text('Email is required.'), findsNothing);
        expect(find.text('Password is required.'), findsOneWidget);
        expect(repo.loginCalls, isEmpty);
      });

      testWidgets(
        'toggles password visibility, normalizes email, persists token & expiry, and never persists password',
        (tester) async {
          configureOfflineTestEnvironment();
          final storage = InspectableSessionStore();
          final user = buildTestUser();
          final repo = FakeAuthRepository(
            onLogin: (email, password) async {
              return LoginResult(
                token: 'issued_token_xyz',
                expiresAt: kValidFutureExpiry,
                user: user,
              );
            },
          );

          await tester.pumpWidget(
            _buildAuthTestApp(sessionStore: storage, authRepository: repo),
          );
          await tester.pumpAndSettle();

          TextField passwordField() => tester.widget<TextField>(
            find.byKey(const Key('login_password_field')),
          );
          expect(passwordField().obscureText, isTrue);

          await tester.tap(
            find.byKey(const Key('login_toggle_password_visibility')),
          );
          await tester.pump();
          expect(passwordField().obscureText, isFalse);

          const secretPassword = 'SuperSecretPassword!99';
          await tester.enterText(
            find.byKey(const Key('login_email_field')),
            '  Requester1@CampusFix.TEST  ',
          );
          await tester.enterText(
            find.byKey(const Key('login_password_field')),
            secretPassword,
          );

          await tester.tap(find.byKey(const Key('login_submit_button')));
          await tester.pumpAndSettle();

          expect(repo.loginCalls, hasLength(1));
          expect(repo.loginCalls.single.email, 'requester1@campusfix.test');
          expect(await storage.readToken(), 'issued_token_xyz');
          expect(await storage.readExpiresAt(), kValidFutureExpiry);
          expect(storage.writtenValues, isNot(contains(secretPassword)));

          // Navigated to RequesterShell (RequesterHomeScreen) after persistence succeeded!
          expect(find.text('My Requests'), findsOneWidget);
        },
      );

      testWidgets('persistence failure does not publish authenticated state', (
        tester,
      ) async {
        configureOfflineTestEnvironment();
        final storage = InspectableSessionStore(throwOnWrite: true);
        final repo = FakeAuthRepository(
          onLogin: (email, password) async => LoginResult(
            token: 'tok_unpersisted',
            expiresAt: kValidFutureExpiry,
            user: buildTestUser(),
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

        await tester.enterText(
          find.byKey(const Key('login_email_field')),
          'requester1@campusfix.test',
        );
        await tester.enterText(
          find.byKey(const Key('login_password_field')),
          'password123',
        );
        await tester.tap(find.byKey(const Key('login_submit_button')));
        await tester.pumpAndSettle();

        expect(
          container.read(sessionControllerProvider),
          isA<SessionUnauthenticated>(),
        );
        expect(
          find.text('Unable to save your session securely. Please try again.'),
          findsOneWidget,
        );
        expect(find.text('My Requests'), findsNothing);
      });

      testWidgets(
        'handles invalid credentials, server validation errors, throttling, and network failures while preserving email',
        (tester) async {
          configureOfflineTestEnvironment();
          late ApiException nextError;
          final repo = FakeAuthRepository(
            onLogin: (email, password) async => throw nextError,
          );

          await tester.pumpWidget(
            _buildAuthTestApp(
              sessionStore: SessionStorage.inMemory(),
              authRepository: repo,
            ),
          );
          await tester.pumpAndSettle();

          await tester.enterText(
            find.byKey(const Key('login_email_field')),
            'requester1@campusfix.test',
          );
          await tester.enterText(
            find.byKey(const Key('login_password_field')),
            'wrongpass',
          );

          // 1. Invalid credentials (401 auth_failed)
          nextError = ApiException(
            statusCode: 401,
            code: ApiException.authFailedCode,
            message: 'Invalid email or password.',
          );
          await tester.tap(find.byKey(const Key('login_submit_button')));
          await tester.pumpAndSettle();

          expect(find.text('Invalid email or password.'), findsOneWidget);
          final emailTextField = tester.widget<TextField>(
            find.byKey(const Key('login_email_field')),
          );
          expect(emailTextField.controller!.text, 'requester1@campusfix.test');

          // 2. Server validation error (400 validation_error)
          nextError = ApiException(
            statusCode: 400,
            code: 'validation_error',
            message: 'Validation failed.',
            details: const <String, Object>{
              'email': <String>['Enter a valid email address.'],
            },
          );
          await tester.tap(find.byKey(const Key('login_submit_button')));
          await tester.pumpAndSettle();

          expect(find.text('Enter a valid email address.'), findsOneWidget);

          // 3. Throttling response (429 throttled)
          nextError = ApiException(
            statusCode: 429,
            code: 'throttled',
            message: 'Too many login attempts. Please try again in a minute.',
          );
          await tester.tap(find.byKey(const Key('login_submit_button')));
          await tester.pumpAndSettle();

          expect(
            find.text('Too many login attempts. Please try again in a minute.'),
            findsOneWidget,
          );

          // 4. Network failure (network_error)
          nextError = ApiException(
            statusCode: null,
            code: ApiException.networkErrorCode,
            message: ApiException.networkErrorMessage,
          );
          await tester.tap(find.byKey(const Key('login_submit_button')));
          await tester.pumpAndSettle();

          expect(find.text(ApiException.networkErrorMessage), findsOneWidget);
          expect(find.byIcon(Icons.wifi_off_rounded), findsOneWidget);
          expect(emailTextField.controller!.text, 'requester1@campusfix.test');
        },
      );

      testWidgets(
        'prevents repeated login submissions while request is in progress',
        (tester) async {
          configureOfflineTestEnvironment();
          final loginCompleter = Completer<LoginResult>();
          final repo = FakeAuthRepository(
            onLogin: (email, password) => loginCompleter.future,
          );

          await tester.pumpWidget(
            _buildAuthTestApp(
              sessionStore: SessionStorage.inMemory(),
              authRepository: repo,
            ),
          );
          await tester.pumpAndSettle();

          await tester.enterText(
            find.byKey(const Key('login_email_field')),
            'requester1@campusfix.test',
          );
          await tester.enterText(
            find.byKey(const Key('login_password_field')),
            'password123',
          );

          await tester.tap(find.byKey(const Key('login_submit_button')));
          await tester.pump();

          // Button is now disabled and displays loading label; tapping again does nothing.
          expect(find.text('Signing in...'), findsOneWidget);
          await tester.tap(find.byKey(const Key('login_submit_button')));
          await tester.testTextInput.receiveAction(TextInputAction.done);
          await tester.pump();

          expect(repo.loginCalls, hasLength(1));

          loginCompleter.complete(
            LoginResult(
              token: 'tok_single',
              expiresAt: kValidFutureExpiry,
              user: buildTestUser(),
            ),
          );
          await tester.pumpAndSettle();
          expect(find.text('My Requests'), findsNWidgets(2));
        },
      );
    },
  );

  group('ProfileScreen confirmation dialog and logout', () {
    testWidgets(
      'requires confirmation before signing out and handles unreachable server',
      (tester) async {
        configureOfflineTestEnvironment();
        final storage = SessionStorage.inMemory(
          initialValues: const <String, String>{
            SessionStorage.tokenKey: 'tok_prof_logout',
            SessionStorage.expiresAtKey: kValidFutureExpiry,
          },
        );
        final repo = FakeAuthRepository(
          onFetchCurrentUser: () async => buildTestUser(),
          onLogout: () async {
            throw ApiException(
              statusCode: null,
              code: ApiException.networkErrorCode,
              message: ApiException.networkErrorMessage,
            );
          },
        );

        await tester.pumpWidget(
          _buildAuthTestApp(sessionStore: storage, authRepository: repo),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.text('Profile'));
        await tester.pumpAndSettle();

        expect(find.text('Andrea Cruz'), findsOneWidget);
        expect(find.text('College of Science'), findsOneWidget);
        expect(find.text('09171000004'), findsOneWidget);

        // Cancel keeps session active.
        await tester.tap(find.byKey(const Key('profile_sign_out_button')));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Cancel'));
        await tester.pumpAndSettle();
        expect(await storage.readToken(), 'tok_prof_logout');

        // Confirm signs out locally even when server logout throws network_error.
        await tester.tap(find.byKey(const Key('profile_sign_out_button')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('confirm_logout_button')));
        await tester.pumpAndSettle();

        expect(repo.logoutCalls, 1);
        expect(await storage.readToken(), isNull);
        expect(find.byKey(const Key('login_email_field')), findsOneWidget);
      },
    );

    testWidgets(
      'tears down open confirmation dialog cleanly if 401 session expiration fires mid-dialog',
      (tester) async {
        configureOfflineTestEnvironment();
        final storage = SessionStorage.inMemory(
          initialValues: const <String, String>{
            SessionStorage.tokenKey: 'tok_mid_dialog',
            SessionStorage.expiresAtKey: kValidFutureExpiry,
          },
        );
        final dispatcher = SessionExpirationDispatcher();
        final repo = FakeAuthRepository(
          onFetchCurrentUser: () async => buildTestUser(),
        );

        await tester.pumpWidget(
          _buildAuthTestApp(
            sessionStore: storage,
            authRepository: repo,
            expirationDispatcher: dispatcher,
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.text('Profile'));
        await tester.pumpAndSettle();

        // Open the Sign-out confirmation dialog.
        await tester.tap(find.byKey(const Key('profile_sign_out_button')));
        await tester.pumpAndSettle();
        expect(
          find.text('Are you sure you want to sign out of CampusFix?'),
          findsOneWidget,
        );

        // Simulate M2 AuthInterceptor clearing credentials and notifying 401 while dialog is open.
        await storage.clear();
        await dispatcher.notify(
          const SessionExpirationNotice(
            reason: SessionExpirationReason.tokenExpired,
            code: ApiException.tokenExpiredCode,
            message: ApiException.sessionExpiredMessage,
            expiredToken: 'tok_mid_dialog',
          ),
        );
        await tester.pumpAndSettle();

        // Dialog must not linger over LoginScreen and zero disposed-WidgetRef errors may occur!
        expect(
          find.text('Are you sure you want to sign out of CampusFix?'),
          findsNothing,
        );
        expect(find.byKey(const Key('login_email_field')), findsOneWidget);
        expect(repo.logoutCalls, 0);
      },
    );
  });
}

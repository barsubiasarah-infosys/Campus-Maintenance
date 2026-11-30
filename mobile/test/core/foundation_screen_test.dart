import 'dart:ui';

import 'package:campusfix/app.dart';
import 'package:campusfix/core/theme/app_theme.dart';
import 'package:campusfix/core/theme/app_tokens.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../helpers/pump_app.dart';

void main() {
  setUpAll(configureOfflineTestEnvironment);

  group('CampusFixApp startup shell', () {
    testScreenAtRequiredViewports(
      'renders CampusFix startup shell without overflow or exceptions',
      buildApp: () => const ProviderScope(child: CampusFixApp()),
      verify: (tester, viewport) async {
        expect(find.text('CampusFix'), findsNWidgets(2));
        expect(
          find.text(
            'Campus Facility Maintenance and Service Request Management.',
          ),
          findsOneWidget,
        );
        expect(find.byIcon(Icons.handyman_rounded), findsOneWidget);
      },
    );
  });

  group('ConfigErrorApp', () {
    testScreenAtRequiredViewports(
      'renders startup configuration error cleanly without overflow',
      buildApp: () => const ConfigErrorApp(
        message: 'Insecure API_BASE_URL: release builds require https.',
      ),
      verify: (tester, viewport) async {
        expect(find.text('Configuration error'), findsOneWidget);
        expect(
          find.text('Insecure API_BASE_URL: release builds require https.'),
          findsOneWidget,
        );
      },
    );
  });

  group('Test isolation and AppTheme invariants', () {
    testWidgets('restores error handlers after isolated viewport pump', (
      tester,
    ) async {
      void customFlutterHandler(FlutterErrorDetails details) {}
      bool customPlatformHandler(Object error, StackTrace stack) => false;

      final originalFlutter = FlutterError.onError;
      final originalPlatform = PlatformDispatcher.instance.onError;
      addTearDown(() {
        FlutterError.onError = originalFlutter;
        PlatformDispatcher.instance.onError = originalPlatform;
      });

      FlutterError.onError = customFlutterHandler;
      PlatformDispatcher.instance.onError = customPlatformHandler;

      await pumpIsolatedScreenAtViewport(
        tester,
        viewport: const Size(360, 640),
        app: const ProviderScope(child: CampusFixApp()),
      );

      expect(find.text('CampusFix'), findsWidgets);
      expect(FlutterError.onError, same(customFlutterHandler));
      expect(PlatformDispatcher.instance.onError, same(customPlatformHandler));
    });

    test('exposes authoritative SPEC section 10 tokens and radii', () {
      configureOfflineTestEnvironment();
      final theme = AppTheme.light;
      final tokens = theme.extension<CampusFixTokens>();

      expect(theme.useMaterial3, isTrue);
      expect(theme.scaffoldBackgroundColor, const Color(0xFFFAFAFA));
      expect(theme.cardTheme.elevation, 0);

      final cardShape = theme.cardTheme.shape as RoundedRectangleBorder;
      expect(cardShape.borderRadius, BorderRadius.circular(AppRadii.card));

      final inputBorder =
          theme.inputDecorationTheme.enabledBorder as OutlineInputBorder;
      expect(inputBorder.borderRadius, BorderRadius.circular(AppRadii.control));

      expect(tokens, isNotNull);
      expect(tokens!.accent, const Color(0xFF4F46E5));
      expect(
        tokens.statusPair('under_review'),
        const TokenColorPair(
          background: Color(0xFFFEF3C7),
          foreground: Color(0xFF92400E),
        ),
      );
      expect(tokens.priorityColor('urgent'), const Color(0xFFDC2626));
    });
  });
}

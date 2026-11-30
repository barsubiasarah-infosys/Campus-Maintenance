import 'dart:ui';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';

const List<Size> kRequiredMobileViewports = <Size>[
  Size(360, 640),
  Size(390, 844),
];

const double kRequiredTextScale = 1.3;

void configureOfflineTestEnvironment() {
  GoogleFonts.config.allowRuntimeFetching = false;
  FlutterSecureStorage.setMockInitialValues(const <String, String>{});
}

void testScreenAtRequiredViewports(
  String description, {
  required Widget Function() buildApp,
  Future<void> Function(WidgetTester tester, Size viewport)? verify,
}) {
  for (final viewport in kRequiredMobileViewports) {
    final label =
        '$description (${viewport.width.toInt()}x${viewport.height.toInt()} @ ${kRequiredTextScale}x)';
    testWidgets(label, (WidgetTester tester) async {
      await pumpIsolatedScreenAtViewport(
        tester,
        viewport: viewport,
        app: buildApp(),
        verify: verify,
      );
    });
  }
}

Future<void> pumpIsolatedScreenAtViewport(
  WidgetTester tester, {
  required Size viewport,
  required Widget app,
  double textScale = kRequiredTextScale,
  Future<void> Function(WidgetTester tester, Size viewport)? verify,
}) async {
  configureOfflineTestEnvironment();

  final previousFlutterOnError = FlutterError.onError;
  final previousPlatformOnError = PlatformDispatcher.instance.onError;
  final capturedErrors = <String>[];
  var errorsChecked = false;

  addTearDown(() {
    FlutterError.onError = previousFlutterOnError;
    PlatformDispatcher.instance.onError = previousPlatformOnError;
    tester.view.resetPhysicalSize();
    tester.view.resetDevicePixelRatio();
    tester.platformDispatcher.clearTextScaleFactorTestValue();
    if (!errorsChecked && capturedErrors.isNotEmpty) {
      fail(
        'Captured framework/async errors before teardown:\n'
        '${capturedErrors.join('\n---\n')}',
      );
    }
  });

  FlutterError.onError = (FlutterErrorDetails details) {
    capturedErrors.add(details.toString());
  };

  PlatformDispatcher.instance.onError = (Object error, StackTrace stack) {
    capturedErrors.add('Uncaught asynchronous error: $error\n$stack');
    return true;
  };

  tester.view.devicePixelRatio = 1.0;
  tester.view.physicalSize = viewport;

  try {
    await tester.pumpWidget(
      MediaQuery(
        data: MediaQueryData(
          size: viewport,
          textScaler: TextScaler.linear(textScale),
        ),
        child: app,
      ),
    );
    await tester.pumpAndSettle();

    final initialException = tester.takeException();
    if (initialException != null) {
      capturedErrors.add('Widget build/layout exception: $initialException');
    }

    if (verify != null) {
      await verify(tester, viewport);
      final postVerifyException = tester.takeException();
      if (postVerifyException != null) {
        capturedErrors.add('Post-verify exception: $postVerifyException');
      }
    }

    errorsChecked = true;
    if (capturedErrors.isNotEmpty) {
      fail(
        'Screen failed on viewport ${viewport.width.toInt()}x${viewport.height.toInt()} '
        'at text scale $textScale:\n${capturedErrors.join('\n---\n')}',
      );
    }
  } finally {
    FlutterError.onError = previousFlutterOnError;
    PlatformDispatcher.instance.onError = previousPlatformOnError;
  }
}

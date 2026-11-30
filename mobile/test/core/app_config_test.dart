import 'package:campusfix/core/config/app_config.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('AppConfig', () {
    test('uses localhost API v1 as default development URL', () {
      expect(AppConfig.apiBaseUrl, 'http://localhost:8000/api/v1');
    });

    test('accepts cleartext http URL in debug mode', () {
      final uri = AppConfig.validateApiBaseUrl(
        url: 'http://localhost:8000/api/v1',
        isRelease: false,
      );
      expect(uri.scheme, 'http');
      expect(uri.host, 'localhost');
      expect(uri.port, 8000);
      expect(uri.path, '/api/v1');
    });

    test('accepts https URL in both debug and release modes', () {
      final debugUri = AppConfig.validateApiBaseUrl(
        url: 'https://campusfix.example.edu/api/v1',
        isRelease: false,
      );
      final releaseUri = AppConfig.validateApiBaseUrl(
        url: 'https://campusfix.example.edu/api/v1',
        isRelease: true,
      );

      expect(debugUri.scheme, 'https');
      expect(releaseUri.scheme, 'https');
      expect(releaseUri.host, 'campusfix.example.edu');
    });

    test('rejects cleartext http URL in release mode', () {
      expect(
        () => AppConfig.validateApiBaseUrl(
          url: 'http://localhost:8000/api/v1',
          isRelease: true,
        ),
        throwsA(isA<AppConfigException>()),
      );
    });

    test('rejects empty, scheme-less, host-less, and non-http schemes', () {
      const invalidUrls = <String>[
        '',
        '   ',
        'localhost:8000/api/v1',
        'https:///api/v1',
        'ftp://campusfix.example.edu/api/v1',
      ];

      for (final invalid in invalidUrls) {
        expect(
          () => AppConfig.validateApiBaseUrl(url: invalid, isRelease: false),
          throwsA(isA<AppConfigException>()),
          reason: 'Expected debug validation to reject "$invalid"',
        );
        expect(
          () => AppConfig.validateApiBaseUrl(url: invalid, isRelease: true),
          throwsA(isA<AppConfigException>()),
          reason: 'Expected release validation to reject "$invalid"',
        );
      }
    });

    test('validates debug server address input and blocks overrides when debug flag is false', () {
      expect(
        AppConfig.validateServerAddressInput(
          'http://192.168.43.131:8000/api/v1',
        ),
        isNull,
      );
      expect(
        AppConfig.validateServerAddressInput(
          'https://campusfix.example.edu/api/v1',
        ),
        isNull,
      );

      for (final invalid in const <String>[
        '',
        '   ',
        '192.168.43.131:8000/api/v1',
        'ftp://192.168.43.131:8000/api/v1',
        'http:///api/v1',
        'https://',
        'http://user@192.168.43.131:8000/api/v1',
        'http://192.168.43.131:8000/api/v1?foo=1',
        'http://192.168.43.131:8000/api/v1#frag',
        'http://192.168.43.131:8000/api v1',
      ]) {
        expect(
          AppConfig.validateServerAddressInput(invalid),
          isNotNull,
          reason: 'Expected "$invalid" to return a validation error message',
        );
      }

      expect(
        AppConfig.tryParseDebugServerOverride(
          'http://192.168.43.131:8000/api/v1',
          debugEnabled: true,
        )?.toString(),
        'http://192.168.43.131:8000/api/v1',
      );
      expect(
        AppConfig.tryParseDebugServerOverride(
          'http://192.168.43.131:8000/api/v1',
          debugEnabled: false,
        ),
        isNull,
      );
    });
  });
}

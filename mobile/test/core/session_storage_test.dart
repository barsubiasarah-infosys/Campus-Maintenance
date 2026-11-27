import 'package:campusfix/core/utils/date_time_utils.dart';
import 'package:campusfix/features/auth/data/session_storage.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('parseTimezoneAwareIso8601Utc', () {
    test('parses UTC Z timestamps accurately', () {
      final parsed = parseTimezoneAwareIso8601Utc('2026-11-28T10:30:00Z');
      expect(parsed, DateTime.utc(2026, 11, 28, 10, 30));
    });

    test('parses positive and negative timezone offsets to UTC', () {
      final manila = parseTimezoneAwareIso8601Utc(
        '2026-11-28T18:30:00.250000+08:00',
      );
      final newYork = parseTimezoneAwareIso8601Utc('2026-11-28T05:30:00-05:00');
      final compact = parseTimezoneAwareIso8601Utc('2026-11-28T18:30:00+0800');

      expect(manila, DateTime.utc(2026, 11, 28, 10, 30, 0, 250));
      expect(newYork, DateTime.utc(2026, 11, 28, 10, 30));
      expect(compact, DateTime.utc(2026, 11, 28, 10, 30));
    });

    test('rejects missing, naive, malformed, and impossible timestamps', () {
      const invalidInputs = <String?>[
        null,
        '',
        '   ',
        'not-a-timestamp',
        '2026-11-28',
        '2026-11-28T10:30:00', // Missing timezone offset
        '2026-02-30T10:30:00Z', // Impossible calendar day
        '2026-13-01T10:30:00Z', // Invalid month
        '2026-11-28T25:00:00Z', // Invalid hour
        '2026-11-28T10:60:00Z', // Invalid minute
        '2026-11-28T10:30:00+25:00', // Invalid offset hour
        '2026-11-28T10:30:00+08:60', // Invalid offset minute
      ];

      for (final raw in invalidInputs) {
        expect(
          parseTimezoneAwareIso8601Utc(raw),
          isNull,
          reason: 'Expected "$raw" to be rejected as malformed',
        );
      }
    });
  });

  group('SessionStorage', () {
    final fixedNow = DateTime.utc(2026, 11, 28, 12, 0);

    test('isExpired is true when empty or missing token/expires_at', () async {
      final storage = SessionStorage.inMemory(clock: () => fixedNow);
      expect(await storage.read(), isNull);
      expect(await storage.isExpired(), isTrue);

      final tokenOnlyStorage = SessionStorage.inMemory(
        initialValues: const <String, String>{
          SessionStorage.tokenKey: 'tok_abc',
        },
        clock: () => fixedNow,
      );
      expect(await tokenOnlyStorage.isExpired(), isTrue);
    });

    test('writes, reads, and clears session credentials', () async {
      final storage = SessionStorage.inMemory(clock: () => fixedNow);
      await storage.write(
        token: '  9944b09199c62bcf  ',
        expiresAt: '2026-12-05T20:00:00+08:00',
      );

      final session = await storage.read();
      expect(session, isNotNull);
      expect(session!.token, '9944b09199c62bcf');
      expect(session.expiresAtUtc, DateTime.utc(2026, 12, 5, 12, 0));
      expect(await storage.isExpired(), isFalse);

      await storage.clear();
      expect(await storage.read(), isNull);
      expect(await storage.readToken(), isNull);
      expect(await storage.readExpiresAt(), isNull);
      expect(await storage.isExpired(), isTrue);
    });

    test(
      'evaluates UTC and offset timestamps for past, boundary, and future',
      () async {
        final storage = SessionStorage.inMemory(clock: () => fixedNow);

        // Future (+08:00 -> 12:00:01Z > 12:00:00Z)
        await storage.write(
          token: 'tok_future',
          expiresAt: '2026-11-28T20:00:01+08:00',
        );
        expect(await storage.isExpired(), isFalse);

        // Exact boundary (20:00:00+08:00 == 12:00:00Z -> expired)
        await storage.write(
          token: 'tok_boundary',
          expiresAt: '2026-11-28T20:00:00+08:00',
        );
        expect(await storage.isExpired(), isTrue);

        // Past UTC (11:59:59Z < 12:00:00Z -> expired)
        await storage.write(
          token: 'tok_past',
          expiresAt: '2026-11-28T11:59:59Z',
        );
        expect(await storage.isExpired(), isTrue);
      },
    );

    test(
      'never treats malformed or naive expiration values as valid',
      () async {
        const malformedExpirations = <String>[
          '2099-01-01T00:00:00', // Naive (no timezone)
          '2099-01-01', // Date only
          '2099-02-30T00:00:00Z', // Impossible date
          'invalid-date',
        ];

        for (final badExpiry in malformedExpirations) {
          final storage = SessionStorage.inMemory(
            initialValues: <String, String>{
              SessionStorage.tokenKey: 'tok_123',
              SessionStorage.expiresAtKey: badExpiry,
            },
            clock: () => fixedNow,
          );

          expect(
            await storage.isExpired(),
            isTrue,
            reason: 'Malformed expiry "$badExpiry" must be treated as expired',
          );
        }
      },
    );
  });
}

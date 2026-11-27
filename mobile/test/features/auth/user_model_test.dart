import 'package:campusfix/core/network/api_exception.dart';
import 'package:campusfix/features/auth/domain/auth_user.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('AuthUser.fromJson', () {
    test('parses valid UserMe JSON using exact OpenAPI field names', () {
      final user = AuthUser.fromJson(const <String, Object?>{
        'id': 4,
        'email': 'requester1@campusfix.test',
        'first_name': 'Andrea',
        'last_name': 'Cruz',
        'role': 'requester',
        'phone': '09171000004',
        'department': 'College of Science',
      });

      expect(user.id, 4);
      expect(user.email, 'requester1@campusfix.test');
      expect(user.firstName, 'Andrea');
      expect(user.lastName, 'Cruz');
      expect(user.fullName, 'Andrea Cruz');
      expect(user.role, UserRole.requester);
      expect(user.rawRole, 'requester');
      expect(user.hasRecognizedRole, isTrue);
      expect(user.phone, '09171000004');
      expect(user.department, 'College of Science');
    });

    test(
      'handles missing and null optional phone and department as empty strings',
      () {
        final missingOptional = AuthUser.fromJson(const <String, Object?>{
          'id': 2,
          'email': 'tech1@campusfix.test',
          'first_name': 'Marco',
          'last_name': 'Santos',
          'role': 'technician',
        });
        expect(missingOptional.phone, '');
        expect(missingOptional.department, '');

        final nullOptional = AuthUser.fromJson(const <String, Object?>{
          'id': 2,
          'email': 'tech1@campusfix.test',
          'first_name': 'Marco',
          'last_name': 'Santos',
          'role': 'technician',
          'phone': null,
          'department': null,
        });
        expect(nullOptional.phone, '');
        expect(nullOptional.department, '');
      },
    );

    test('recognizes requester, technician, and admin roles explicitly', () {
      final expectedRoles = <String, UserRole>{
        'requester': UserRole.requester,
        'technician': UserRole.technician,
        'admin': UserRole.admin,
      };

      expectedRoles.forEach((wireRole, expectedEnum) {
        final user = AuthUser.fromJson(<String, Object?>{
          'id': 1,
          'email': 'user@campusfix.test',
          'first_name': 'Test',
          'last_name': 'User',
          'role': wireRole,
        });
        expect(user.role, expectedEnum);
        expect(user.hasRecognizedRole, isTrue);
      });
    });

    test('maps unrecognized role to UserRole.unknown and never defaults to requester', () {
      final user = AuthUser.fromJson(const <String, Object?>{
        'id': 99,
        'email': 'auditor@campusfix.test',
        'first_name': 'Alex',
        'last_name': 'Tan',
        'role': 'auditor',
      });

      expect(user.role, UserRole.unknown);
      expect(user.role, isNot(UserRole.requester));
      expect(user.rawRole, 'auditor');
      expect(user.hasRecognizedRole, isFalse);
    });

    test('rejects missing or invalid required fields', () {
      const invalidPayloads = <Object?>[
        null,
        'not-a-map',
        <String, Object?>{
          'id': '4', // String instead of int
          'email': 'a@campusfix.test',
          'first_name': 'A',
          'last_name': 'B',
          'role': 'requester',
        },
        <String, Object?>{
          'id': 4,
          'email': '   ', // Empty email
          'first_name': 'A',
          'last_name': 'B',
          'role': 'requester',
        },
        <String, Object?>{
          'id': 4,
          'email': 'a@campusfix.test',
          'last_name': 'B', // Missing first_name
          'role': 'requester',
        },
        <String, Object?>{
          'id': 4,
          'email': 'a@campusfix.test',
          'first_name': 'A', // Missing last_name
          'role': 'requester',
        },
        <String, Object?>{
          'id': 4,
          'email': 'a@campusfix.test',
          'first_name': 'A',
          'last_name': 'B',
          'role': '', // Empty role
        },
        <String, Object?>{
          'id': 4,
          'email': 'a@campusfix.test',
          'first_name': 'A',
          'last_name': 'B',
          'role': 'requester',
          'phone': 12345, // Non-string phone
        },
        <String, Object?>{
          'id': 4,
          'email': 'a@campusfix.test',
          'first_name': 'A',
          'last_name': 'B',
          'role': 'requester',
          'department': <String>[], // Non-string department
        },
      ];

      for (final payload in invalidPayloads) {
        expect(
          () => AuthUser.fromJson(payload),
          throwsA(isA<ApiException>()),
          reason: 'Expected invalid payload $payload to throw ApiException',
        );
      }
    });
  });

  group('LoginResult.fromJson', () {
    test(
      'parses valid LoginResponse and rejects blank token or malformed expiry',
      () {
        final result = LoginResult.fromJson(const <String, Object?>{
          'token': '9944b09199c62bcf9418ad846dd0e4bbdfc6ee4b',
          'expires_at': '2026-12-04T16:30:00+08:00',
          'user': <String, Object?>{
            'id': 4,
            'email': 'requester1@campusfix.test',
            'first_name': 'Andrea',
            'last_name': 'Cruz',
            'role': 'requester',
            'phone': '09171000004',
            'department': 'College of Science',
          },
        });

        expect(result.token, '9944b09199c62bcf9418ad846dd0e4bbdfc6ee4b');
        expect(result.expiresAt, '2026-12-04T16:30:00+08:00');
        expect(result.user.role, UserRole.requester);

        expect(
          () => LoginResult.fromJson(const <String, Object?>{
            'token': '   ',
            'expires_at': '2026-12-04T16:30:00+08:00',
            'user': <String, Object?>{
              'id': 4,
              'email': 'requester1@campusfix.test',
              'first_name': 'Andrea',
              'last_name': 'Cruz',
              'role': 'requester',
            },
          }),
          throwsA(isA<ApiException>()),
        );

        expect(
          () => LoginResult.fromJson(const <String, Object?>{
            'token': 'tok_123',
            'expires_at': '2026-12-04T16:30:00', // Naive timestamp without tz
            'user': <String, Object?>{
              'id': 4,
              'email': 'requester1@campusfix.test',
              'first_name': 'Andrea',
              'last_name': 'Cruz',
              'role': 'requester',
            },
          }),
          throwsA(isA<ApiException>()),
        );
      },
    );
  });
}

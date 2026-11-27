import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import '../../../core/utils/date_time_utils.dart';

/// Immutable snapshot of stored authentication credentials.
@immutable
class StoredSession {
  const StoredSession({
    required this.token,
    required this.expiresAtRaw,
    required this.expiresAtUtc,
  });

  final String token;
  final String? expiresAtRaw;
  final DateTime? expiresAtUtc;

  bool isExpiredAt(DateTime now) {
    final expiry = expiresAtUtc;
    if (token.trim().isEmpty || expiry == null) {
      return true;
    }
    return !now.toUtc().isBefore(expiry);
  }
}

/// Abstraction over session persistence so networking and auth tests can use
/// an in-memory implementation without platform channels.
abstract interface class SessionStore {
  Future<StoredSession?> read();

  Future<String?> readToken();

  Future<String?> readExpiresAt();

  Future<void> write({required String token, required String expiresAt});

  Future<void> clear();

  Future<bool> isExpired({DateTime? now});
}

/// Low-level key-value store backing [SessionStorage].
abstract interface class SecureKeyValueStore {
  Future<String?> read(String key);

  Future<void> write({required String key, required String value});

  Future<void> delete(String key);
}

class FlutterSecureKeyValueStore implements SecureKeyValueStore {
  const FlutterSecureKeyValueStore([
    this._storage = const FlutterSecureStorage(),
  ]);

  final FlutterSecureStorage _storage;

  @override
  Future<String?> read(String key) => _storage.read(key: key);

  @override
  Future<void> write({required String key, required String value}) =>
      _storage.write(key: key, value: value);

  @override
  Future<void> delete(String key) => _storage.delete(key: key);
}

/// In-memory [SecureKeyValueStore] for fast, deterministic unit tests.
class InMemorySecureKeyValueStore implements SecureKeyValueStore {
  InMemorySecureKeyValueStore([Map<String, String>? initialValues])
    : _values = Map<String, String>.from(initialValues ?? const {});

  final Map<String, String> _values;

  @override
  Future<String?> read(String key) async => _values[key];

  @override
  Future<void> write({required String key, required String value}) async {
    _values[key] = value;
  }

  @override
  Future<void> delete(String key) async {
    _values.remove(key);
  }
}

/// Wrapper around [FlutterSecureStorage] (via [SecureKeyValueStore]) storing
/// the DRF token and timezone-aware `expires_at` timestamp.
class SessionStorage implements SessionStore {
  SessionStorage({
    this._store = const FlutterSecureKeyValueStore(),
    DateTime Function()? clock,
  }) : _clock = clock ?? DateTime.now;

  factory SessionStorage.inMemory({
    Map<String, String>? initialValues,
    DateTime Function()? clock,
  }) {
    return SessionStorage(
      store: InMemorySecureKeyValueStore(initialValues),
      clock: clock,
    );
  }

  static const String tokenKey = 'campusfix_auth_token';
  static const String expiresAtKey = 'campusfix_auth_expires_at';

  final SecureKeyValueStore _store;
  final DateTime Function() _clock;

  @override
  Future<StoredSession?> read() async {
    final token = await readToken();
    if (token == null) {
      return null;
    }
    final expiresAtRaw = await readExpiresAt();
    final expiresAtUtc = parseTimezoneAwareIso8601Utc(expiresAtRaw);
    return StoredSession(
      token: token,
      expiresAtRaw: expiresAtRaw,
      expiresAtUtc: expiresAtUtc,
    );
  }

  @override
  Future<String?> readToken() async {
    try {
      final raw = await _store.read(tokenKey);
      if (raw == null) return null;
      final trimmed = raw.trim();
      return trimmed.isEmpty ? null : trimmed;
    } on Object {
      return null;
    }
  }

  @override
  Future<String?> readExpiresAt() async {
    try {
      final raw = await _store.read(expiresAtKey);
      if (raw == null) return null;
      final trimmed = raw.trim();
      return trimmed.isEmpty ? null : trimmed;
    } on Object {
      return null;
    }
  }

  @override
  Future<void> write({required String token, required String expiresAt}) async {
    final trimmedToken = token.trim();
    final trimmedExpiresAt = expiresAt.trim();
    if (trimmedToken.isEmpty) {
      throw ArgumentError.value(token, 'token', 'Token must not be empty.');
    }
    if (trimmedExpiresAt.isEmpty) {
      throw ArgumentError.value(
        expiresAt,
        'expiresAt',
        'Expiration timestamp must not be empty.',
      );
    }

    await _store.write(key: tokenKey, value: trimmedToken);
    await _store.write(key: expiresAtKey, value: trimmedExpiresAt);
  }

  @override
  Future<void> clear() async {
    try {
      await _store.delete(tokenKey);
    } on Object {
      // Ignore storage errors during credential cleanup.
    }
    try {
      await _store.delete(expiresAtKey);
    } on Object {
      // Ignore storage errors during credential cleanup.
    }
  }

  @override
  Future<bool> isExpired({DateTime? now}) async {
    final session = await read();
    if (session == null) {
      return true;
    }
    return session.isExpiredAt(now ?? _clock());
  }
}

final sessionStorageProvider = Provider<SessionStore>((ref) {
  return SessionStorage();
});

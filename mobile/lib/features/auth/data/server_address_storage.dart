import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/config/app_config.dart';
import 'session_storage.dart';

/// Persistence contract for the debug-only API base URL override.
abstract interface class ServerAddressStore {
  Future<String?> readOverride();

  Future<void> writeOverride(String url);

  Future<void> clearOverride();
}

/// Tiny storage helper reusing [FlutterSecureKeyValueStore] (`flutter_secure_storage`)
/// to persist a debug-only server address override for hotspot/LAN testing.
///
/// Release builds never read or write overrides.
class ServerAddressStorage implements ServerAddressStore {
  const ServerAddressStorage({
    this._store = const FlutterSecureKeyValueStore(),
  });

  factory ServerAddressStorage.inMemory({String? initialUrl}) {
    final initial = <String, String>{
      if (initialUrl != null && initialUrl.trim().isNotEmpty)
        overrideKey: initialUrl.trim(),
    };
    return ServerAddressStorage(store: InMemorySecureKeyValueStore(initial));
  }

  static const String overrideKey = 'campusfix_debug_api_base_url';

  final SecureKeyValueStore _store;

  @override
  Future<String?> readOverride() async {
    if (!kDebugMode) {
      return null;
    }
    try {
      final raw = await _store.read(overrideKey);
      if (raw == null) return null;
      final trimmed = raw.trim();
      return trimmed.isEmpty ? null : trimmed;
    } on Object {
      return null;
    }
  }

  @override
  Future<void> writeOverride(String url) async {
    if (!kDebugMode) {
      return;
    }
    final validationError = AppConfig.validateServerAddressInput(url);
    if (validationError != null) {
      throw ArgumentError.value(url, 'url', validationError);
    }
    await _store.write(key: overrideKey, value: url.trim());
  }

  @override
  Future<void> clearOverride() async {
    if (!kDebugMode) {
      return;
    }
    try {
      await _store.delete(overrideKey);
    } on Object {
      // Ignore storage cleanup failures on reset.
    }
  }
}

final serverAddressStorageProvider = Provider<ServerAddressStore>((ref) {
  return const ServerAddressStorage();
});

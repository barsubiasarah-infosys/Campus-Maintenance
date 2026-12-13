import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Injectable debug-mode flag for tests.
///
/// Even if overridden in tests, production release builds remain hard-gated by
/// compile-time [kDebugMode] via [AppConfig.isDebugOverrideActive].
final debugModeEnabledProvider = Provider<bool>((ref) => kDebugMode);

class AppConfig {
  const AppConfig._();

  static const String appName = 'CampusFix';

  static const String _envApiBaseUrl = String.fromEnvironment('API_BASE_URL');

  static const String defaultReleaseApiBaseUrl =
      'https://campusfix-api-bjjo.onrender.com/api/v1';

  static const String defaultDevApiBaseUrl = 'http://localhost:8000/api/v1';

  static const String apiBaseUrl = _envApiBaseUrl != ''
      ? _envApiBaseUrl
      : (kReleaseMode ? defaultReleaseApiBaseUrl : defaultDevApiBaseUrl);

  /// Returns `true` only in debug builds (`kDebugMode`) when [debugEnabled]
  /// is also `true`. Constant-folds to `false` in release builds.
  static bool isDebugOverrideActive({bool debugEnabled = kDebugMode}) {
    return kDebugMode && debugEnabled;
  }

  /// Validates a user-entered debug server address.
  ///
  /// Returns `null` when [rawUrl] starts with `http://` or `https://` and has
  /// a valid host, or a clear user-facing error message otherwise.
  static String? validateServerAddressInput(String rawUrl) {
    final trimmed = rawUrl.trim();
    if (trimmed.isEmpty) {
      return 'Enter a server address starting with http:// or https://.';
    }

    final lower = trimmed.toLowerCase();
    if (!lower.startsWith('http://') && !lower.startsWith('https://')) {
      return 'Server address must start with http:// or https://.';
    }

    if (trimmed.contains(RegExp(r'\s'))) {
      return 'Server address must not contain spaces.';
    }

    final uri = Uri.tryParse(trimmed);
    if (uri == null ||
        !uri.hasScheme ||
        !uri.hasAuthority ||
        uri.host.trim().isEmpty) {
      return 'Enter a valid server address with a host (for example, http://192.168.43.1:8000/api/v1).';
    }

    if (uri.userInfo.isNotEmpty || uri.hasQuery || uri.hasFragment) {
      return 'Enter a base server URL without credentials, query parameters, or fragments.';
    }

    if (uri.hasPort && (uri.port <= 0 || uri.port > 65535)) {
      return 'Enter a valid TCP port between 1 and 65535.';
    }

    return null;
  }

  /// Parses a stored debug server override into a [Uri] when allowed and valid.
  ///
  /// Always returns `null` in release builds or when [debugEnabled] is `false`.
  static Uri? tryParseDebugServerOverride(
    String? rawUrl, {
    bool debugEnabled = kDebugMode,
  }) {
    if (!isDebugOverrideActive(debugEnabled: debugEnabled)) {
      return null;
    }
    if (rawUrl == null) {
      return null;
    }
    final trimmed = rawUrl.trim();
    if (validateServerAddressInput(trimmed) != null) {
      return null;
    }
    return Uri.parse(trimmed);
  }

  static Uri validateApiBaseUrl({
    String url = apiBaseUrl,
    bool isRelease = kReleaseMode,
  }) {
    final trimmed = url.trim();
    final uri = Uri.tryParse(trimmed);
    if (uri == null || !uri.hasScheme || uri.host.isEmpty) {
      throw AppConfigException(
        'Invalid API_BASE_URL "$url": a valid http or https URL is required.',
      );
    }
    final scheme = uri.scheme.toLowerCase();
    if (isRelease && scheme != 'https') {
      throw AppConfigException(
        'Insecure API_BASE_URL "$url": release builds require https.',
      );
    }
    if (scheme != 'http' && scheme != 'https') {
      throw AppConfigException(
        'Unsupported API_BASE_URL scheme "${uri.scheme}": expected http or https.',
      );
    }
    return uri;
  }
}

class AppConfigException implements Exception {
  const AppConfigException(this.message);

  final String message;

  @override
  String toString() => 'AppConfigException: $message';
}

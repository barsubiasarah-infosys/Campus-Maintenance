import 'package:flutter/foundation.dart';

class AppConfig {
  const AppConfig._();

  static const String appName = 'CampusFix';

  static const String apiBaseUrl = String.fromEnvironment(
    'API_BASE_URL',
    defaultValue: 'http://localhost:8000/api/v1',
  );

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

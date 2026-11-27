import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';

/// Normalized API failure mapped from the `/api/v1/` error envelope or
/// transport/parsing failures without exposing raw exceptions or secrets.
@immutable
class ApiException implements Exception {
  ApiException({
    required this.statusCode,
    required this.code,
    required this.message,
    Map<String, dynamic> details = const <String, dynamic>{},
  }) : details = Map<String, dynamic>.unmodifiable(details);

  static const String networkErrorCode = 'network_error';
  static const String unknownErrorCode = 'unknown_error';
  static const String tokenExpiredCode = 'token_expired';
  static const String authFailedCode = 'auth_failed';
  static const String invalidPaginationUrlCode = 'invalid_pagination_url';

  static const String networkErrorMessage =
      "Can't reach the server. Check your connection.";
  static const String sessionExpiredMessage =
      'Your session expired. Please sign in again.';
  static const String unknownErrorMessage =
      'Something went wrong. Please try again.';
  static const String invalidPaginationUrlMessage = 'Invalid pagination link.';

  final int? statusCode;
  final String code;
  final String message;
  final Map<String, dynamic> details;

  bool get isNetworkError => code == networkErrorCode;

  bool get isUnauthorized =>
      statusCode == 401 || code == tokenExpiredCode || code == authFailedCode;

  static ApiException fromDioException(
    DioException exception, {
    bool isSessionExpired401 = false,
  }) {
    final attached = exception.error;
    if (attached is ApiException) {
      return attached;
    }

    if (_isNetworkOrTimeoutFailure(exception)) {
      return ApiException(
        statusCode: null,
        code: networkErrorCode,
        message: networkErrorMessage,
      );
    }

    final response = exception.response;
    final statusCode = response?.statusCode;
    final parsedEnvelope = tryParseErrorEnvelope(response?.data);

    if (isSessionExpired401 && statusCode == 401) {
      return ApiException(
        statusCode: 401,
        code: parsedEnvelope?.code ?? unknownErrorCode,
        message: sessionExpiredMessage,
        details: parsedEnvelope?.details ?? const <String, dynamic>{},
      );
    }

    if (parsedEnvelope != null) {
      return ApiException(
        statusCode: statusCode,
        code: parsedEnvelope.code,
        message: parsedEnvelope.message,
        details: parsedEnvelope.details,
      );
    }

    return ApiException(
      statusCode: statusCode,
      code: unknownErrorCode,
      message: unknownErrorMessage,
    );
  }

  static ParsedErrorEnvelope? tryParseErrorEnvelope(Object? rawData) {
    final map = _tryAsObjectMap(rawData);
    if (map == null) return null;

    final errorNode = _tryAsObjectMap(map['error']);
    if (errorNode == null) return null;

    final rawCode = errorNode['code'];
    final rawMessage = errorNode['message'];
    if (rawCode is! String || rawMessage is! String) {
      return null;
    }

    final code = rawCode.trim();
    final message = rawMessage.trim();
    if (code.isEmpty || message.isEmpty) {
      return null;
    }

    final detailsNode = _tryAsObjectMap(errorNode['details']);
    return ParsedErrorEnvelope(
      code: code,
      message: message,
      details: detailsNode ?? const <String, dynamic>{},
    );
  }

  static bool _isNetworkOrTimeoutFailure(DioException exception) {
    switch (exception.type) {
      case DioExceptionType.connectionTimeout:
      case DioExceptionType.sendTimeout:
      case DioExceptionType.receiveTimeout:
      case DioExceptionType.transformTimeout:
      case DioExceptionType.connectionError:
        return true;
      case DioExceptionType.unknown:
        final inner = exception.error;
        return exception.response == null &&
            (inner is SocketException ||
                inner is HttpException ||
                inner is HandshakeException);
      case DioExceptionType.badCertificate:
      case DioExceptionType.badResponse:
      case DioExceptionType.cancel:
        return false;
    }
  }

  static Map<String, dynamic>? _tryAsObjectMap(Object? value) {
    if (value is Map<String, dynamic>) {
      return Map<String, dynamic>.from(value);
    }
    if (value is Map) {
      final converted = <String, dynamic>{};
      for (final entry in value.entries) {
        if (entry.key is! String) return null;
        converted[entry.key as String] = entry.value;
      }
      return converted;
    }
    if (value is String) {
      final trimmed = value.trim();
      if (!trimmed.startsWith('{')) return null;
      try {
        final decoded = jsonDecode(trimmed);
        return _tryAsObjectMap(decoded);
      } on FormatException {
        return null;
      }
    }
    return null;
  }

  @override
  String toString() =>
      'ApiException(statusCode: $statusCode, code: $code, message: $message)';
}

@immutable
class ParsedErrorEnvelope {
  const ParsedErrorEnvelope({
    required this.code,
    required this.message,
    required this.details,
  });

  final String code;
  final String message;
  final Map<String, dynamic> details;
}

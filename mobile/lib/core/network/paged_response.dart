import 'package:flutter/foundation.dart';

import 'api_exception.dart';

/// Typed representation of DRF `PageNumberPagination` responses:
/// `{count, next, previous, results}`.
@immutable
class PagedResponse<T> {
  PagedResponse({
    required this.count,
    required this.next,
    required this.previous,
    required List<T> results,
  }) : results = List<T>.unmodifiable(results);

  factory PagedResponse.fromJson(
    Object? rawJson,
    T Function(Map<String, dynamic> item) itemFromJson,
  ) {
    if (rawJson is! Map) {
      throw ApiException(
        statusCode: null,
        code: ApiException.unknownErrorCode,
        message: ApiException.unknownErrorMessage,
      );
    }

    final count = rawJson['count'];
    final next = rawJson['next'];
    final previous = rawJson['previous'];
    final resultsRaw = rawJson['results'];

    if (count is! int ||
        count < 0 ||
        (next != null && next is! String) ||
        (previous != null && previous is! String) ||
        resultsRaw is! List) {
      throw ApiException(
        statusCode: null,
        code: ApiException.unknownErrorCode,
        message: ApiException.unknownErrorMessage,
      );
    }

    final parsedItems = <T>[];
    for (final rawItem in resultsRaw) {
      if (rawItem is! Map) {
        throw ApiException(
          statusCode: null,
          code: ApiException.unknownErrorCode,
          message: ApiException.unknownErrorMessage,
        );
      }
      final itemMap = <String, dynamic>{};
      for (final entry in rawItem.entries) {
        if (entry.key is! String) {
          throw ApiException(
            statusCode: null,
            code: ApiException.unknownErrorCode,
            message: ApiException.unknownErrorMessage,
          );
        }
        itemMap[entry.key as String] = entry.value;
      }
      try {
        parsedItems.add(itemFromJson(itemMap));
      } on ApiException {
        rethrow;
      } on Object {
        throw ApiException(
          statusCode: null,
          code: ApiException.unknownErrorCode,
          message: ApiException.unknownErrorMessage,
        );
      }
    }

    return PagedResponse<T>(
      count: count,
      next: _normalizeOptionalLink(next as String?),
      previous: _normalizeOptionalLink(previous as String?),
      results: parsedItems,
    );
  }

  final int count;
  final String? next;
  final String? previous;
  final List<T> results;

  bool get hasNext => next != null;

  bool get hasPrevious => previous != null;

  static String? _normalizeOptionalLink(String? value) {
    if (value == null) return null;
    final trimmed = value.trim();
    return trimmed.isEmpty ? null : trimmed;
  }
}

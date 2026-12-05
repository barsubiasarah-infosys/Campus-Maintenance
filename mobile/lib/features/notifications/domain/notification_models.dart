import 'package:flutter/foundation.dart' show immutable;

import '../../../core/network/api_exception.dart';
import '../../../core/utils/date_time_utils.dart';

/// Typed representation of `Notification` from `docs/api/openapi.yaml`.
@immutable
class NotificationItem {
  const NotificationItem({
    required this.id,
    required this.requestId,
    required this.referenceNo,
    required this.title,
    required this.message,
    required this.isRead,
    required this.createdAt,
  });

  factory NotificationItem.fromJson(Object? rawJson) {
    final map = _requireMap(rawJson);
    final id = map['id'];
    final rawRequest = map['request'];
    final rawReference = map['reference_no'];
    final rawTitle = map['title'];
    final rawMessage = map['message'];
    final rawIsRead = map['is_read'];
    final rawCreatedAt = map['created_at'];

    if (id is! int ||
        (rawRequest != null && rawRequest is! int) ||
        rawTitle is! String ||
        rawMessage is! String ||
        rawIsRead is! bool ||
        rawCreatedAt is! String) {
      throw _invalidPayload();
    }

    final createdAt = parseTimezoneAwareIso8601Utc(rawCreatedAt);
    if (createdAt == null) {
      throw _invalidPayload();
    }

    return NotificationItem(
      id: id,
      requestId: rawRequest as int?,
      referenceNo: rawReference is String ? rawReference.trim() : '',
      title: rawTitle.trim(),
      message: rawMessage.trim(),
      isRead: rawIsRead,
      createdAt: createdAt,
    );
  }

  final int id;
  final int? requestId;
  final String referenceNo;
  final String title;
  final String message;
  final bool isRead;
  final DateTime createdAt;

  NotificationItem copyWith({bool? isRead}) {
    return NotificationItem(
      id: id,
      requestId: requestId,
      referenceNo: referenceNo,
      title: title,
      message: message,
      isRead: isRead ?? this.isRead,
      createdAt: createdAt,
    );
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is NotificationItem &&
        other.id == id &&
        other.requestId == requestId &&
        other.referenceNo == referenceNo &&
        other.title == title &&
        other.message == message &&
        other.isRead == isRead &&
        other.createdAt == createdAt;
  }

  @override
  int get hashCode => Object.hash(
    id,
    requestId,
    referenceNo,
    title,
    message,
    isRead,
    createdAt,
  );
}

/// Parses `UnreadCount` (`{"unread_count": N}`) from `docs/api/openapi.yaml`.
int parseUnreadCount(Object? rawJson) {
  final map = _requireMap(rawJson);
  final rawCount = map['unread_count'];
  if (rawCount is! int || rawCount < 0) {
    throw _invalidPayload();
  }
  return rawCount;
}

/// Parses `{"deleted": N}` returned by `DELETE /api/v1/notifications/clear-read/`.
int parseDeletedCount(Object? rawJson) {
  final map = _requireMap(rawJson);
  final rawDeleted = map['deleted'];
  if (rawDeleted is! int || rawDeleted < 0) {
    throw _invalidPayload();
  }
  return rawDeleted;
}

Map<String, dynamic> _requireMap(Object? raw) {
  if (raw is Map<String, dynamic>) {
    return raw;
  }
  if (raw is Map) {
    final converted = <String, dynamic>{};
    for (final entry in raw.entries) {
      if (entry.key is! String) {
        throw _invalidPayload();
      }
      converted[entry.key as String] = entry.value;
    }
    return converted;
  }
  throw _invalidPayload();
}

ApiException _invalidPayload() {
  return ApiException(
    statusCode: null,
    code: ApiException.unknownErrorCode,
    message: ApiException.unknownErrorMessage,
  );
}

import 'package:flutter/foundation.dart';
import 'package:intl/intl.dart';

import '../../../core/network/api_exception.dart';
import '../../../core/utils/date_time_utils.dart';
import '../../auth/domain/auth_user.dart';

const Duration _manilaUtcOffset = Duration(hours: 8);
final DateFormat _manilaDateTimeFormat = DateFormat(
  'd MMM yyyy, h:mm a',
  'en_US',
);

/// Formats [dateTime] as `d MMM yyyy, h:mm a` in Asia/Manila (`UTC+8`, no DST).
String formatManilaDateTime(DateTime dateTime) {
  final manilaWallClock = dateTime.toUtc().add(_manilaUtcOffset);
  return _manilaDateTimeFormat.format(manilaWallClock);
}

String _statusDisplayLabel(String status) {
  switch (status) {
    case 'submitted':
      return 'Submitted';
    case 'under_review':
      return 'Under review';
    case 'assigned':
      return 'Assigned';
    case 'in_progress':
      return 'In progress';
    case 'completed':
      return 'Completed';
    case 'closed':
      return 'Closed';
    case 'cancelled':
      return 'Cancelled';
    case 'rejected':
      return 'Rejected';
    default:
      return status;
  }
}

/// Canonical workflow status enum mapped to backend `ServiceRequest.Status`.
enum RequestStatus {
  submitted(wireValue: 'submitted', label: 'Submitted'),
  underReview(wireValue: 'under_review', label: 'Under review'),
  assigned(wireValue: 'assigned', label: 'Assigned'),
  inProgress(wireValue: 'in_progress', label: 'In progress'),
  completed(wireValue: 'completed', label: 'Completed'),
  closed(wireValue: 'closed', label: 'Closed'),
  cancelled(wireValue: 'cancelled', label: 'Cancelled'),
  rejected(wireValue: 'rejected', label: 'Rejected');

  const RequestStatus({required this.wireValue, required this.label});

  final String wireValue;
  final String label;

  static RequestStatus? tryFromWire(String raw) {
    final normalized = raw.trim().toLowerCase();
    for (final item in values) {
      if (item.wireValue == normalized) {
        return item;
      }
    }
    return null;
  }
}

/// Filter chips for the requester home screen mapped strictly to
/// `GET /api/v1/requests/?status=...` enum values.
enum RequestStatusFilter {
  all(label: 'All', queryValue: null),
  submitted(label: 'Submitted', queryValue: 'submitted'),
  underReview(label: 'Under review', queryValue: 'under_review'),
  assigned(label: 'Assigned', queryValue: 'assigned'),
  inProgress(label: 'In progress', queryValue: 'in_progress'),
  completed(label: 'Completed', queryValue: 'completed'),
  closed(label: 'Closed', queryValue: 'closed'),
  cancelled(label: 'Cancelled', queryValue: 'cancelled'),
  rejected(label: 'Rejected', queryValue: 'rejected');

  const RequestStatusFilter({required this.label, required this.queryValue});

  final String label;
  final String? queryValue;
}

/// Typed representation of `Category` from `docs/api/openapi.yaml`.
@immutable
class Category {
  const Category({required this.id, required this.name});

  factory Category.fromJson(Object? rawJson) {
    final map = requireRequestJsonMap(rawJson);
    final id = map['id'];
    final name = map['name'];
    if (id is! int || name is! String || name.trim().isEmpty) {
      throw invalidRequestPayloadException();
    }
    return Category(id: id, name: name.trim());
  }

  final int id;
  final String name;

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is Category && other.id == id && other.name == name;
  }

  @override
  int get hashCode => Object.hash(id, name);
}

/// Typed representation of `Building` from `docs/api/openapi.yaml`.
@immutable
class Building {
  const Building({required this.id, required this.name, required this.code});

  factory Building.fromJson(Object? rawJson) {
    final map = requireRequestJsonMap(rawJson);
    final id = map['id'];
    final name = map['name'];
    final code = map['code'];
    if (id is! int ||
        name is! String ||
        name.trim().isEmpty ||
        code is! String ||
        code.trim().isEmpty) {
      throw invalidRequestPayloadException();
    }
    return Building(id: id, name: name.trim(), code: code.trim());
  }

  final int id;
  final String name;
  final String code;

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is Building &&
        other.id == id &&
        other.name == name &&
        other.code == code;
  }

  @override
  int get hashCode => Object.hash(id, name, code);
}

/// Typed representation of `Room` from `docs/api/openapi.yaml`.
@immutable
class Room {
  const Room({
    required this.id,
    required this.building,
    required this.buildingName,
    required this.buildingCode,
    required this.name,
    required this.floor,
  });

  factory Room.fromJson(Object? rawJson) {
    final map = requireRequestJsonMap(rawJson);
    final id = map['id'];
    final building = map['building'];
    final buildingName = map['building_name'];
    final buildingCode = map['building_code'];
    final name = map['name'];
    final floor = map['floor'];

    if (id is! int ||
        building is! int ||
        buildingName is! String ||
        buildingCode is! String ||
        name is! String ||
        name.trim().isEmpty ||
        floor is! String) {
      throw invalidRequestPayloadException();
    }

    return Room(
      id: id,
      building: building,
      buildingName: buildingName.trim(),
      buildingCode: buildingCode.trim(),
      name: name.trim(),
      floor: floor.trim(),
    );
  }

  final int id;
  final int building;
  final String buildingName;
  final String buildingCode;
  final String name;
  final String floor;

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is Room &&
        other.id == id &&
        other.building == building &&
        other.buildingName == buildingName &&
        other.buildingCode == buildingCode &&
        other.name == name &&
        other.floor == floor;
  }

  @override
  int get hashCode =>
      Object.hash(id, building, buildingName, buildingCode, name, floor);
}

/// Typed representation of `UserBrief` from `docs/api/openapi.yaml`.
@immutable
class RequestUserBrief {
  const RequestUserBrief({
    required this.id,
    required this.email,
    required this.firstName,
    required this.lastName,
    required this.fullName,
    required this.role,
    required this.rawRole,
  });

  factory RequestUserBrief.fromJson(Object? rawJson) {
    final map = requireRequestJsonMap(rawJson);
    final id = map['id'];
    final email = map['email'];
    final firstName = map['first_name'];
    final lastName = map['last_name'];
    final fullName = map['full_name'];
    final rawRole = map['role'];

    if (id is! int ||
        email is! String ||
        email.trim().isEmpty ||
        firstName is! String ||
        lastName is! String ||
        fullName is! String ||
        rawRole is! String ||
        rawRole.trim().isEmpty) {
      throw invalidRequestPayloadException();
    }

    final normalizedRole = rawRole.trim();
    final trimmedFullName = fullName.trim();
    final fallbackName = '${firstName.trim()} ${lastName.trim()}'.trim();

    return RequestUserBrief(
      id: id,
      email: email.trim(),
      firstName: firstName.trim(),
      lastName: lastName.trim(),
      fullName: trimmedFullName.isNotEmpty
          ? trimmedFullName
          : (fallbackName.isNotEmpty ? fallbackName : email.trim()),
      role: UserRole.fromWire(normalizedRole),
      rawRole: normalizedRole,
    );
  }

  final int id;
  final String email;
  final String firstName;
  final String lastName;
  final String fullName;
  final UserRole role;
  final String rawRole;

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is RequestUserBrief &&
        other.id == id &&
        other.email == email &&
        other.firstName == firstName &&
        other.lastName == lastName &&
        other.fullName == fullName &&
        other.role == role &&
        other.rawRole == rawRole;
  }

  @override
  int get hashCode =>
      Object.hash(id, email, firstName, lastName, fullName, role, rawRole);
}

/// Typed representation of `RequestComment` from `docs/api/openapi.yaml`.
@immutable
class RequestComment {
  const RequestComment({
    required this.id,
    required this.authorId,
    required this.authorName,
    required this.authorRole,
    required this.body,
    required this.createdAt,
    required this.updatedAt,
    this.isEdited = false,
    this.canEdit = false,
    this.canDelete = false,
  });

  factory RequestComment.fromJson(Object? rawJson) {
    final map = requireRequestJsonMap(rawJson);
    final id = map['id'];
    final body = map['body'];
    final rawCreatedAt = map['created_at'];
    if (id is! int || body is! String || rawCreatedAt is! String) {
      throw invalidRequestPayloadException();
    }
    final createdAt = parseTimezoneAwareIso8601Utc(rawCreatedAt);
    if (createdAt == null) {
      throw invalidRequestPayloadException();
    }
    final updatedAt = _readOptionalUtcDateTime(map['updated_at']) ?? createdAt;
    final authorRaw = map['author'];
    int authorId = 0;
    String authorName = 'User';
    String authorRole = '';
    if (authorRaw is Map) {
      final authorMap = requireRequestJsonMap(authorRaw);
      final rawAuthorId = authorMap['id'];
      if (rawAuthorId is int) {
        authorId = rawAuthorId;
      }
      final rawFullName = _readOptionalString(authorMap['full_name']);
      if (rawFullName.isNotEmpty) {
        authorName = rawFullName;
      }
      authorRole = _readOptionalString(authorMap['role']);
    }

    return RequestComment(
      id: id,
      authorId: authorId,
      authorName: authorName,
      authorRole: authorRole,
      body: body.trim(),
      createdAt: createdAt,
      updatedAt: updatedAt,
      isEdited: map['is_edited'] == true,
      canEdit: map['can_edit'] == true,
      canDelete: map['can_delete'] == true,
    );
  }

  final int id;
  final int authorId;
  final String authorName;
  final String authorRole;
  final String body;
  final DateTime createdAt;
  final DateTime updatedAt;
  final bool isEdited;
  final bool canEdit;
  final bool canDelete;

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is RequestComment &&
        other.id == id &&
        other.authorId == authorId &&
        other.authorName == authorName &&
        other.authorRole == authorRole &&
        other.body == body &&
        other.createdAt == createdAt &&
        other.updatedAt == updatedAt &&
        other.isEdited == isEdited &&
        other.canEdit == canEdit &&
        other.canDelete == canDelete;
  }

  @override
  int get hashCode => Object.hash(
    id,
    authorId,
    authorName,
    authorRole,
    body,
    createdAt,
    updatedAt,
    isEdited,
    canEdit,
    canDelete,
  );
}

/// Shared filter & sort query parameters for Requester Home and Technician Jobs.
@immutable
class RequestListFilters {
  const RequestListFilters({
    this.search = '',
    this.priority,
    this.categoryId,
    this.buildingId,
    this.overdueOnly = false,
    this.ordering = '-created_at',
  });

  final String search;
  final String? priority;
  final int? categoryId;
  final int? buildingId;
  final bool overdueOnly;
  final String ordering;

  static const String defaultOrdering = '-created_at';

  int get activeFilterCount {
    var count = 0;
    if (priority != null && priority!.trim().isNotEmpty) count++;
    if (categoryId != null) count++;
    if (buildingId != null) count++;
    if (overdueOnly) count++;
    if (ordering.trim().isNotEmpty && ordering.trim() != defaultOrdering) {
      count++;
    }
    return count;
  }

  bool get hasSearch => search.trim().isNotEmpty;

  bool get hasAnyFilterOrSearch => hasSearch || activeFilterCount > 0;

  RequestListFilters copyWith({
    String? search,
    String? priority,
    bool clearPriority = false,
    int? categoryId,
    bool clearCategoryId = false,
    int? buildingId,
    bool clearBuildingId = false,
    bool? overdueOnly,
    String? ordering,
  }) {
    return RequestListFilters(
      search: search ?? this.search,
      priority: clearPriority ? null : (priority ?? this.priority),
      categoryId: clearCategoryId ? null : (categoryId ?? this.categoryId),
      buildingId: clearBuildingId ? null : (buildingId ?? this.buildingId),
      overdueOnly: overdueOnly ?? this.overdueOnly,
      ordering: ordering ?? this.ordering,
    );
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is RequestListFilters &&
        other.search == search &&
        other.priority == priority &&
        other.categoryId == categoryId &&
        other.buildingId == buildingId &&
        other.overdueOnly == overdueOnly &&
        other.ordering == ordering;
  }

  @override
  int get hashCode => Object.hash(
    search,
    priority,
    categoryId,
    buildingId,
    overdueOnly,
    ordering,
  );
}

/// Typed representation of `ServiceRequestList` from `docs/api/openapi.yaml`.
@immutable
class RequestSummary {
  const RequestSummary({
    required this.id,
    required this.referenceNo,
    required this.title,
    required this.status,
    required this.priority,
    required this.category,
    required this.building,
    required this.room,
    required this.requester,
    required this.technician,
    required this.createdAt,
    required this.updatedAt,
    this.slaDueAt,
    this.slaState,
    this.rating,
  });

  factory RequestSummary.fromJson(Object? rawJson) {
    final map = requireRequestJsonMap(rawJson);

    final id = map['id'];
    final referenceNo = map['reference_no'];
    final title = map['title'];
    final status = map['status'];
    final priority = map['priority'];
    final rawCreatedAt = map['created_at'];
    final rawUpdatedAt = map['updated_at'];

    if (id is! int ||
        referenceNo is! String ||
        referenceNo.trim().isEmpty ||
        title is! String ||
        title.trim().isEmpty ||
        status is! String ||
        status.trim().isEmpty ||
        priority is! String ||
        priority.trim().isEmpty ||
        rawCreatedAt is! String ||
        rawUpdatedAt is! String) {
      throw invalidRequestPayloadException();
    }

    final createdAt = parseTimezoneAwareIso8601Utc(rawCreatedAt);
    final updatedAt = parseTimezoneAwareIso8601Utc(rawUpdatedAt);
    if (createdAt == null || updatedAt == null) {
      throw invalidRequestPayloadException();
    }

    final category = Category.fromJson(map['category']);
    final building = Building.fromJson(map['building']);
    final rawRoom = map['room'];
    final room = rawRoom == null ? null : Room.fromJson(rawRoom);
    final requester = RequestUserBrief.fromJson(map['requester']);
    final rawTechnician = map['technician'];
    final technician = rawTechnician == null
        ? null
        : RequestUserBrief.fromJson(rawTechnician);

    final rawSlaState = _readOptionalString(map['sla_state']);
    final rawRating = map['rating'];

    return RequestSummary(
      id: id,
      referenceNo: referenceNo.trim(),
      title: title.trim(),
      status: status.trim(),
      priority: priority.trim(),
      category: category,
      building: building,
      room: room,
      requester: requester,
      technician: technician,
      createdAt: createdAt,
      updatedAt: updatedAt,
      slaDueAt: _readOptionalUtcDateTime(map['sla_due_at']),
      slaState: rawSlaState.isEmpty ? null : rawSlaState,
      rating: rawRating is int ? rawRating : null,
    );
  }

  final int id;
  final String referenceNo;
  final String title;
  final String status;
  final String priority;
  final Category category;
  final Building building;
  final Room? room;
  final RequestUserBrief requester;
  final RequestUserBrief? technician;
  final DateTime createdAt;
  final DateTime updatedAt;
  final DateTime? slaDueAt;
  final String? slaState;
  final int? rating;

  /// Human-readable building and optional room summary for [RequestCard].
  String get locationText {
    final activeRoom = room;
    if (activeRoom == null) {
      return '${building.name} (${building.code})';
    }
    if (activeRoom.floor.isNotEmpty) {
      return '${building.name} • ${activeRoom.name} (${activeRoom.floor})';
    }
    return '${building.name} • ${activeRoom.name}';
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is RequestSummary &&
        other.id == id &&
        other.referenceNo == referenceNo &&
        other.title == title &&
        other.status == status &&
        other.priority == priority &&
        other.category == category &&
        other.building == building &&
        other.room == room &&
        other.requester == requester &&
        other.technician == technician &&
        other.createdAt == createdAt &&
        other.updatedAt == updatedAt &&
        other.slaDueAt == slaDueAt &&
        other.slaState == slaState &&
        other.rating == rating;
  }

  @override
  int get hashCode => Object.hash(
    id,
    referenceNo,
    title,
    status,
    priority,
    category,
    building,
    room,
    requester,
    technician,
    createdAt,
    updatedAt,
    slaDueAt,
    slaState,
    rating,
  );
}

/// Priority choices for creating or editing a service request, mapped strictly
/// to `ServiceRequestPriorityEnum` in `docs/api/openapi.yaml`.
enum RequestPriorityOption {
  low(label: 'Low', wireValue: 'low'),
  medium(label: 'Medium', wireValue: 'medium'),
  high(label: 'High', wireValue: 'high'),
  urgent(label: 'Urgent', wireValue: 'urgent');

  const RequestPriorityOption({required this.label, required this.wireValue});

  final String label;
  final String wireValue;
}

/// Request payload for `POST /api/v1/requests/` (`ServiceRequestCreateRequest`).
@immutable
class CreateRequestInput {
  const CreateRequestInput({
    required this.categoryId,
    required this.buildingId,
    this.roomId,
    required this.title,
    required this.description,
    this.priority = 'medium',
  });

  final int categoryId;
  final int buildingId;
  final int? roomId;
  final String title;
  final String description;
  final String priority;

  Map<String, Object?> toJson() {
    return <String, Object?>{
      'category': categoryId,
      'building': buildingId,
      'room': roomId,
      'title': title.trim(),
      'description': description.trim(),
      'priority': priority.trim(),
    };
  }
}

/// Wire values for `RequestAttachment.kind` in `docs/api/openapi.yaml`.
abstract final class AttachmentKind {
  static const String evidence = 'evidence';
  static const String before = 'before';
  static const String after = 'after';
}

/// Typed representation of `RequestAttachment` from `docs/api/openapi.yaml`.
@immutable
class RequestAttachment {
  const RequestAttachment({
    required this.id,
    required this.kind,
    required this.fileUrl,
    this.request,
    this.uploadedBy,
    this.createdAt,
  });

  factory RequestAttachment.fromJson(Object? rawJson) {
    final map = requireRequestJsonMap(rawJson);
    final id = map['id'];
    if (id is! int) {
      throw invalidRequestPayloadException();
    }

    final rawRequest = map['request'];
    final rawKind = _readOptionalString(map['kind']).toLowerCase();
    final kind = rawKind.isEmpty ? AttachmentKind.evidence : rawKind;
    final primaryUrl = _readOptionalString(map['file_url']);
    final fallbackUrl = _readOptionalString(map['file']);

    return RequestAttachment(
      id: id,
      request: rawRequest is int ? rawRequest : null,
      kind: kind,
      fileUrl: primaryUrl.isNotEmpty ? primaryUrl : fallbackUrl,
      uploadedBy: _tryParseUserBrief(map['uploaded_by']),
      createdAt: _readOptionalUtcDateTime(map['created_at']),
    );
  }

  final int id;
  final int? request;
  final String kind;
  final String fileUrl;
  final RequestUserBrief? uploadedBy;
  final DateTime? createdAt;

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is RequestAttachment &&
        other.id == id &&
        other.request == request &&
        other.kind == kind &&
        other.fileUrl == fileUrl &&
        other.uploadedBy == uploadedBy &&
        other.createdAt == createdAt;
  }

  @override
  int get hashCode =>
      Object.hash(id, request, kind, fileUrl, uploadedBy, createdAt);
}

/// Typed representation of `WorkLog` from `docs/api/openapi.yaml`.
@immutable
class WorkLogItem {
  const WorkLogItem({
    required this.id,
    required this.notes,
    this.request,
    this.technician,
    this.createdAt,
  });

  factory WorkLogItem.fromJson(Object? rawJson) {
    final map = requireRequestJsonMap(rawJson);
    final id = map['id'];
    if (id is! int) {
      throw invalidRequestPayloadException();
    }

    final rawRequest = map['request'];
    return WorkLogItem(
      id: id,
      request: rawRequest is int ? rawRequest : null,
      technician: _tryParseUserBrief(map['technician']),
      notes: _readOptionalString(map['notes']),
      createdAt: _readOptionalUtcDateTime(map['created_at']),
    );
  }

  final int id;
  final int? request;
  final RequestUserBrief? technician;
  final String notes;
  final DateTime? createdAt;

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is WorkLogItem &&
        other.id == id &&
        other.request == request &&
        other.technician == technician &&
        other.notes == notes &&
        other.createdAt == createdAt;
  }

  @override
  int get hashCode => Object.hash(id, request, technician, notes, createdAt);
}

/// Typed representation of `StatusHistory` from `docs/api/openapi.yaml`.
@immutable
class StatusHistoryEntry {
  const StatusHistoryEntry({
    required this.id,
    required this.fromStatus,
    required this.toStatus,
    required this.note,
    this.request,
    this.changedBy,
    this.createdAt,
  });

  factory StatusHistoryEntry.fromJson(Object? rawJson) {
    final map = requireRequestJsonMap(rawJson);
    final id = map['id'];
    if (id is! int) {
      throw invalidRequestPayloadException();
    }

    final rawRequest = map['request'];
    return StatusHistoryEntry(
      id: id,
      request: rawRequest is int ? rawRequest : null,
      fromStatus: _readOptionalString(map['from_status']),
      toStatus: _readOptionalString(map['to_status']),
      changedBy: _tryParseUserBrief(map['changed_by']),
      note: _readOptionalString(map['note']),
      createdAt: _readOptionalUtcDateTime(map['created_at']),
    );
  }

  final int id;
  final int? request;
  final String fromStatus;
  final String toStatus;
  final RequestUserBrief? changedBy;
  final String note;
  final DateTime? createdAt;

  /// Server records in-place updates (priority, reassignment, detail edits)
  /// as a history entry with matching non-empty statuses.
  bool get isSameStatusUpdate =>
      fromStatus.trim().isNotEmpty && fromStatus.trim() == toStatus.trim();

  /// Returns `true` when this history entry represents a priority update.
  bool get isPriorityChange =>
      isSameStatusUpdate && transitionLabel == 'Priority changed';

  /// Human-readable timeline label derived from [fromStatus], [toStatus],
  /// and [note].
  String get transitionLabel {
    final from = fromStatus.trim();
    final to = toStatus.trim();
    if (from.isNotEmpty && from == to) {
      final lowerNote = note.trim().toLowerCase();
      if (lowerNote.startsWith('priority') ||
          lowerNote.contains('priority changed')) {
        return 'Priority changed';
      }
      if (lowerNote.startsWith('reassigned')) {
        return 'Technician reassigned';
      }
      return 'Details updated';
    }
    if (from.isEmpty && to.isNotEmpty) {
      return _statusDisplayLabel(to);
    }
    if (from.isNotEmpty && to.isEmpty) {
      return _statusDisplayLabel(from);
    }
    if (from.isNotEmpty && to.isNotEmpty) {
      return '${_statusDisplayLabel(from)} → ${_statusDisplayLabel(to)}';
    }
    return 'Status updated';
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is StatusHistoryEntry &&
        other.id == id &&
        other.request == request &&
        other.fromStatus == fromStatus &&
        other.toStatus == toStatus &&
        other.changedBy == changedBy &&
        other.note == note &&
        other.createdAt == createdAt;
  }

  @override
  int get hashCode => Object.hash(
    id,
    request,
    fromStatus,
    toStatus,
    changedBy,
    note,
    createdAt,
  );
}

/// Typed representation of `ServiceRequestDetail` from `docs/api/openapi.yaml`.
///
/// Parses optional and nullable fields tolerantly so omitted or null optional
/// properties never throw.
@immutable
class RequestDetail {
  RequestDetail({
    required this.id,
    required this.referenceNo,
    required this.title,
    required this.description,
    required this.status,
    required this.priority,
    required this.category,
    required this.building,
    required this.room,
    required this.requester,
    required this.technician,
    required this.assignedBy,
    required this.reviewNote,
    required this.completionNotes,
    this.resolutionReason = '',
    required this.assignedAt,
    required this.startedAt,
    required this.completedAt,
    required this.closedAt,
    this.cancelledAt,
    this.rejectedAt,
    required this.acknowledgedAt,
    this.slaDueAt,
    this.slaState,
    this.rating,
    this.ratingFeedback = '',
    this.ratedAt,
    required this.createdAt,
    required this.updatedAt,
    List<RequestAttachment> attachments = const <RequestAttachment>[],
    List<WorkLogItem> workLogs = const <WorkLogItem>[],
    List<StatusHistoryEntry> statusHistory = const <StatusHistoryEntry>[],
    List<RequestComment> comments = const <RequestComment>[],
    List<String> availableActions = const <String>[],
  }) : attachments = List<RequestAttachment>.unmodifiable(attachments),
       workLogs = List<WorkLogItem>.unmodifiable(workLogs),
       statusHistory = List<StatusHistoryEntry>.unmodifiable(statusHistory),
       comments = List<RequestComment>.unmodifiable(comments),
       availableActions = List<String>.unmodifiable(availableActions);

  factory RequestDetail.fromJson(Object? rawJson) {
    final map = requireRequestJsonMap(rawJson);

    final id = map['id'];
    final referenceNo = map['reference_no'];
    final title = map['title'];
    final status = map['status'];
    final priority = map['priority'];
    final rawCreatedAt = map['created_at'];

    if (id is! int ||
        referenceNo is! String ||
        referenceNo.trim().isEmpty ||
        title is! String ||
        title.trim().isEmpty ||
        status is! String ||
        status.trim().isEmpty ||
        priority is! String ||
        priority.trim().isEmpty ||
        rawCreatedAt is! String) {
      throw invalidRequestPayloadException();
    }

    final createdAt = parseTimezoneAwareIso8601Utc(rawCreatedAt);
    if (createdAt == null) {
      throw invalidRequestPayloadException();
    }

    final updatedAt = _readOptionalUtcDateTime(map['updated_at']) ?? createdAt;
    final rawSlaState = _readOptionalString(map['sla_state']);
    final rawRating = map['rating'];

    return RequestDetail(
      id: id,
      referenceNo: referenceNo.trim(),
      title: title.trim(),
      description: _readOptionalString(map['description']),
      status: status.trim(),
      priority: priority.trim(),
      category: Category.fromJson(map['category']),
      building: Building.fromJson(map['building']),
      room: _tryParseRoom(map['room']),
      requester: RequestUserBrief.fromJson(map['requester']),
      technician: _tryParseUserBrief(map['technician']),
      assignedBy: _tryParseUserBrief(map['assigned_by']),
      reviewNote: _readOptionalString(map['review_note']),
      completionNotes: _readOptionalString(map['completion_notes']),
      resolutionReason: _readOptionalString(map['resolution_reason']),
      assignedAt: _readOptionalUtcDateTime(map['assigned_at']),
      startedAt: _readOptionalUtcDateTime(map['started_at']),
      completedAt: _readOptionalUtcDateTime(map['completed_at']),
      closedAt: _readOptionalUtcDateTime(map['closed_at']),
      cancelledAt: _readOptionalUtcDateTime(map['cancelled_at']),
      rejectedAt: _readOptionalUtcDateTime(map['rejected_at']),
      acknowledgedAt: _readOptionalUtcDateTime(map['acknowledged_at']),
      slaDueAt: _readOptionalUtcDateTime(map['sla_due_at']),
      slaState: rawSlaState.isEmpty ? null : rawSlaState,
      rating: rawRating is int ? rawRating : null,
      ratingFeedback: _readOptionalString(map['rating_feedback']),
      ratedAt: _readOptionalUtcDateTime(map['rated_at']),
      createdAt: createdAt,
      updatedAt: updatedAt,
      attachments: _parseTolerantList(
        map['attachments'],
        RequestAttachment.fromJson,
      ),
      workLogs: _parseTolerantList(map['work_logs'], WorkLogItem.fromJson),
      statusHistory: _parseTolerantList(
        map['status_history'],
        StatusHistoryEntry.fromJson,
      ),
      comments: _parseTolerantList(map['comments'], RequestComment.fromJson),
      availableActions: _parseActionTokens(map['available_actions']),
    );
  }

  final int id;
  final String referenceNo;
  final String title;
  final String description;
  final String status;
  final String priority;
  final Category category;
  final Building building;
  final Room? room;
  final RequestUserBrief requester;
  final RequestUserBrief? technician;
  final RequestUserBrief? assignedBy;
  final String reviewNote;
  final String completionNotes;
  final String resolutionReason;
  final DateTime? assignedAt;
  final DateTime? startedAt;
  final DateTime? completedAt;
  final DateTime? closedAt;
  final DateTime? cancelledAt;
  final DateTime? rejectedAt;
  final DateTime? acknowledgedAt;
  final DateTime? slaDueAt;
  final String? slaState;
  final int? rating;
  final String ratingFeedback;
  final DateTime? ratedAt;
  final DateTime createdAt;
  final DateTime updatedAt;
  final List<RequestAttachment> attachments;
  final List<WorkLogItem> workLogs;
  final List<StatusHistoryEntry> statusHistory;
  final List<RequestComment> comments;
  final List<String> availableActions;

  /// Human-readable building and optional room summary.
  String get locationText {
    final activeRoom = room;
    if (activeRoom == null) {
      return '${building.name} (${building.code})';
    }
    if (activeRoom.floor.isNotEmpty) {
      return '${building.name} • ${activeRoom.name} (${activeRoom.floor})';
    }
    return '${building.name} • ${activeRoom.name}';
  }

  /// Filters [attachments] matching [kind] in server order.
  List<RequestAttachment> attachmentsForKind(String kind) {
    final normalized = kind.trim().toLowerCase();
    return <RequestAttachment>[
      for (final item in attachments)
        if (item.kind == normalized) item,
    ];
  }
}

String _readOptionalString(Object? raw) {
  if (raw is String) {
    return raw.trim();
  }
  return '';
}

DateTime? _readOptionalUtcDateTime(Object? raw) {
  if (raw is String) {
    return parseTimezoneAwareIso8601Utc(raw);
  }
  return null;
}

Room? _tryParseRoom(Object? raw) {
  if (raw == null) return null;
  try {
    return Room.fromJson(raw);
  } on ApiException {
    return null;
  }
}

RequestUserBrief? _tryParseUserBrief(Object? raw) {
  if (raw == null) return null;
  try {
    return RequestUserBrief.fromJson(raw);
  } on ApiException {
    return null;
  }
}

List<T> _parseTolerantList<T>(
  Object? rawList,
  T Function(Object? item) itemFromJson,
) {
  if (rawList is! List) {
    return <T>[];
  }
  final parsed = <T>[];
  for (final element in rawList) {
    if (element == null) continue;
    try {
      parsed.add(itemFromJson(element));
    } on ApiException {
      // Skip malformed optional nested items rather than crashing the detail view.
    }
  }
  return parsed;
}

List<String> _parseActionTokens(Object? rawActions) {
  if (rawActions is! List) {
    return const <String>[];
  }
  final seen = <String>{};
  final actions = <String>[];
  for (final element in rawActions) {
    if (element is String) {
      final token = element.trim();
      if (token.isNotEmpty && seen.add(token)) {
        actions.add(token);
      }
    }
  }
  return actions;
}

Map<String, dynamic> requireRequestJsonMap(Object? raw) {
  if (raw is Map<String, dynamic>) {
    return raw;
  }
  if (raw is Map) {
    final converted = <String, dynamic>{};
    for (final entry in raw.entries) {
      if (entry.key is! String) {
        throw invalidRequestPayloadException();
      }
      converted[entry.key as String] = entry.value;
    }
    return converted;
  }
  throw invalidRequestPayloadException();
}

ApiException invalidRequestPayloadException() {
  return ApiException(
    statusCode: null,
    code: ApiException.unknownErrorCode,
    message: ApiException.unknownErrorMessage,
  );
}

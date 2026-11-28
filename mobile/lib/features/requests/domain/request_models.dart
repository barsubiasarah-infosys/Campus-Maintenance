import 'package:flutter/foundation.dart';

import '../../../core/network/api_exception.dart';
import '../../../core/utils/date_time_utils.dart';
import '../../auth/domain/auth_user.dart';

/// Filter chips for the requester home screen mapped strictly to `openapi.yaml`
/// `GET /api/v1/requests/?status=...` enum values.
enum RequestStatusFilter {
  all(label: 'All', queryValue: null),
  submitted(label: 'Submitted', queryValue: 'submitted'),
  underReview(label: 'Under review', queryValue: 'under_review'),
  assigned(label: 'Assigned', queryValue: 'assigned'),
  inProgress(label: 'In progress', queryValue: 'in_progress'),
  completed(label: 'Completed', queryValue: 'completed'),
  closed(label: 'Closed', queryValue: 'closed');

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
        other.updatedAt == updatedAt;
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
  );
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

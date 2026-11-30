import '../../../core/network/api_exception.dart';
import '../../../core/widgets/error_state.dart';

/// Returns `true` when [error] indicates that the request's server-side status,
/// ownership, or existence changed underneath the client and the detail/list
/// views should be refreshed immediately.
bool shouldRefreshAfterActionError(Object error) {
  if (error is! ApiException) {
    return false;
  }
  if (error.statusCode == 404 || error.statusCode == 403) {
    return true;
  }
  switch (error.code) {
    case 'invalid_transition':
    case 'permission_denied':
    case 'not_found':
      return true;
    default:
      return false;
  }
}

/// Maps [error] (including specific `/api/v1/` `ApiException` codes) to a
/// friendly user-facing message, preferring specific server messages when
/// present.
String mapRequesterActionError(Object error) {
  if (error is! ApiException) {
    return ErrorState.genericMessage;
  }

  final serverMessage = error.message.trim();
  final hasSpecificServerMessage =
      serverMessage.isNotEmpty &&
      serverMessage != ApiException.unknownErrorMessage;

  switch (error.code) {
    case 'invalid_transition':
      return hasSpecificServerMessage
          ? serverMessage
          : 'This action is no longer available because the request status changed.';
    case 'permission_denied':
      return hasSpecificServerMessage
          ? serverMessage
          : 'You do not have permission to perform this action.';
    case 'not_found':
      return hasSpecificServerMessage
          ? serverMessage
          : 'This request could not be found.';
    case 'file_invalid':
      return hasSpecificServerMessage
          ? serverMessage
          : 'Selected photo must be a valid JPEG, PNG, or WebP image up to 5 MB.';
    case 'validation_error':
      final detailMsg = firstValidationDetailMessage(error.details);
      if (detailMsg != null) {
        return detailMsg;
      }
      return hasSpecificServerMessage
          ? serverMessage
          : 'Please check your input and try again.';
    case ApiException.networkErrorCode:
      return hasSpecificServerMessage
          ? serverMessage
          : ApiException.networkErrorMessage;
    default:
      if (error.statusCode == 404) {
        return hasSpecificServerMessage
            ? serverMessage
            : 'This request could not be found.';
      }
      return hasSpecificServerMessage
          ? serverMessage
          : ErrorState.genericMessage;
  }
}

/// Extracts the first non-empty validation error string for [field] from
/// `ApiException.details`.
String? firstFieldValidationError(Map<String, dynamic> details, String field) {
  final value = details[field];
  if (value is String && value.trim().isNotEmpty) {
    return value.trim();
  }
  if (value is List) {
    for (final item in value) {
      if (item is String && item.trim().isNotEmpty) {
        return item.trim();
      }
    }
  }
  return null;
}

/// Extracts the first non-empty message across any field in [details].
String? firstValidationDetailMessage(Map<String, dynamic> details) {
  for (final entry in details.entries) {
    final msg = firstFieldValidationError(details, entry.key);
    if (msg != null) {
      return msg;
    }
  }
  return null;
}

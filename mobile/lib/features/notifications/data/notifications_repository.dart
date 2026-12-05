import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/network/api_client.dart';
import '../../../core/network/paged_response.dart';
import '../domain/notification_models.dart';

/// Repository contract for `/api/v1/notifications/` endpoints.
abstract interface class NotificationsRepository {
  Future<PagedResponse<NotificationItem>> list({int? page});

  Future<PagedResponse<NotificationItem>> listFromUrl(String nextUrl);

  Future<NotificationItem> markRead(int id);

  Future<int> markAllRead();

  Future<int> getUnreadCount();

  Future<void> deleteNotification(int id);

  Future<int> clearReadNotifications();
}

/// Production [NotificationsRepository] backed by M2's [ApiClient].
class ApiNotificationsRepository implements NotificationsRepository {
  const ApiNotificationsRepository({required this.apiClient});

  final ApiClient apiClient;

  @override
  Future<PagedResponse<NotificationItem>> list({int? page}) {
    return apiClient.getPage<NotificationItem>(
      'notifications/',
      page: page,
      itemFromJson: NotificationItem.fromJson,
    );
  }

  @override
  Future<PagedResponse<NotificationItem>> listFromUrl(String nextUrl) {
    return apiClient.getPageFromUrl<NotificationItem>(
      nextUrl,
      itemFromJson: NotificationItem.fromJson,
    );
  }

  @override
  Future<NotificationItem> markRead(int id) async {
    final response = await apiClient.post<Object?>('notifications/$id/read/');
    return NotificationItem.fromJson(response.data);
  }

  @override
  Future<int> markAllRead() async {
    final response = await apiClient.post<Object?>('notifications/read-all/');
    return parseUnreadCount(response.data);
  }

  @override
  Future<int> getUnreadCount() async {
    final response = await apiClient.get<Object?>(
      'notifications/unread-count/',
    );
    return parseUnreadCount(response.data);
  }

  @override
  Future<void> deleteNotification(int id) async {
    await apiClient.delete<Object?>('notifications/$id/');
  }

  @override
  Future<int> clearReadNotifications() async {
    final response = await apiClient.delete<Object?>(
      'notifications/clear-read/',
    );
    return parseDeletedCount(response.data);
  }
}

final notificationsRepositoryProvider = Provider<NotificationsRepository>((
  ref,
) {
  return ApiNotificationsRepository(apiClient: ref.watch(apiClientProvider));
});

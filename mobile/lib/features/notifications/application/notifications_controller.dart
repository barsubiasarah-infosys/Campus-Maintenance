import 'dart:async';

import 'package:flutter/foundation.dart' show immutable;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/network/api_exception.dart';
import '../../../core/widgets/error_state.dart';
import '../../auth/application/session_controller.dart';
import '../../auth/application/session_state.dart';
import '../../auth/domain/auth_user.dart';
import '../data/notifications_repository.dart';
import '../domain/notification_models.dart';

/// Synchronous [Notifier] holding the unread badge count for the bottom
/// navigation bar (`GET /api/v1/notifications/unread-count/`).
///
/// Refreshes on login/user change, pull-to-refresh, and app lifecycle resume
/// while failing silently on transient network errors so navigation shells stay
/// responsive offline.
class UnreadNotificationsCountController extends Notifier<int> {
  int _generation = 0;

  @override
  int build() {
    final generation = ++_generation;
    ref.onDispose(() {
      _generation++;
    });

    final activeMobileUserId = ref.watch(
      sessionControllerProvider.select((session) {
        if (session is SessionAuthenticated &&
            (session.user.role == UserRole.requester ||
                session.user.role == UserRole.technician)) {
          return session.user.id;
        }
        return null;
      }),
    );

    if (activeMobileUserId != null) {
      unawaited(
        Future<void>.microtask(() => _fetchUnreadCount(generation: generation)),
      );
    }

    return 0;
  }

  Future<void> _fetchUnreadCount({required int generation}) async {
    try {
      final count = await ref
          .read(notificationsRepositoryProvider)
          .getUnreadCount();
      if (generation != _generation) return;
      if (state != count) {
        state = count;
      }
    } on Object {
      // Badge count is advisory; do not surface unhandled shell errors offline.
    }
  }

  /// Refreshes the unread count from `/api/v1/notifications/unread-count/`.
  Future<void> refresh() async {
    final session = ref.read(sessionControllerProvider);
    final isMobileRole =
        session is SessionAuthenticated &&
        (session.user.role == UserRole.requester ||
            session.user.role == UserRole.technician);
    if (!isMobileRole) {
      if (state != 0) state = 0;
      return;
    }
    final generation = ++_generation;
    await _fetchUnreadCount(generation: generation);
  }

  void setCount(int value) {
    final clamped = value < 0 ? 0 : value;
    if (state != clamped) {
      state = clamped;
    }
  }

  void decrement() {
    if (state > 0) {
      state = state - 1;
    }
  }
}

final unreadNotificationsCountProvider =
    NotifierProvider<UnreadNotificationsCountController, int>(
      UnreadNotificationsCountController.new,
    );

/// Paginated state for the in-app Notifications list (`Alerts` tab).
@immutable
class NotificationsListState {
  NotificationsListState({
    required List<NotificationItem> items,
    required this.totalCount,
    required this.nextUrl,
    this.isLoadingMore = false,
    this.isMarkingAllRead = false,
    this.isClearingRead = false,
    this.loadMoreErrorMessage,
  }) : items = List<NotificationItem>.unmodifiable(items);

  final List<NotificationItem> items;
  final int totalCount;
  final String? nextUrl;
  final bool isLoadingMore;
  final bool isMarkingAllRead;
  final bool isClearingRead;
  final String? loadMoreErrorMessage;

  bool get hasMore => nextUrl != null && nextUrl!.trim().isNotEmpty;

  bool get hasUnreadInLoaded => items.any((item) => !item.isRead);

  bool get hasReadInLoaded => items.any((item) => item.isRead);

  NotificationsListState copyWith({
    List<NotificationItem>? items,
    int? totalCount,
    String? nextUrl,
    bool replaceNextUrl = false,
    bool? isLoadingMore,
    bool? isMarkingAllRead,
    bool? isClearingRead,
    String? loadMoreErrorMessage,
    bool clearLoadMoreError = false,
  }) {
    return NotificationsListState(
      items: items ?? this.items,
      totalCount: totalCount ?? this.totalCount,
      nextUrl: replaceNextUrl ? nextUrl : (nextUrl ?? this.nextUrl),
      isLoadingMore: isLoadingMore ?? this.isLoadingMore,
      isMarkingAllRead: isMarkingAllRead ?? this.isMarkingAllRead,
      isClearingRead: isClearingRead ?? this.isClearingRead,
      loadMoreErrorMessage: clearLoadMoreError
          ? null
          : (loadMoreErrorMessage ?? this.loadMoreErrorMessage),
    );
  }
}

/// Riverpod [AsyncNotifier] managing paginated notifications, pull-to-refresh,
/// app-resume refresh, mark-read, and mark-all-read.
class NotificationsController extends AsyncNotifier<NotificationsListState> {
  int _generation = 0;
  bool _loadMoreInFlight = false;

  @override
  Future<NotificationsListState> build() async {
    _loadMoreInFlight = false;
    final generation = ++_generation;
    ref.onDispose(() {
      _generation++;
      _loadMoreInFlight = false;
    });

    ref.watch(
      sessionControllerProvider.select(
        (s) => s is SessionAuthenticated ? s.user.id : null,
      ),
    );

    final repository = ref.watch(notificationsRepositoryProvider);
    final firstPage = await repository.list(page: 1);
    unawaited(ref.read(unreadNotificationsCountProvider.notifier).refresh());

    if (generation != _generation) {
      return NotificationsListState(
        items: _dedupeById(firstPage.results),
        totalCount: firstPage.count,
        nextUrl: firstPage.next,
      );
    }

    return NotificationsListState(
      items: _dedupeById(firstPage.results),
      totalCount: firstPage.count,
      nextUrl: firstPage.next,
    );
  }

  Future<void> retryInitialLoad() async {
    _loadMoreInFlight = false;
    final generation = ++_generation;
    state = const AsyncLoading<NotificationsListState>();

    try {
      final firstPage = await ref
          .read(notificationsRepositoryProvider)
          .list(page: 1);
      unawaited(ref.read(unreadNotificationsCountProvider.notifier).refresh());
      if (generation != _generation) return;
      state = AsyncData<NotificationsListState>(
        NotificationsListState(
          items: _dedupeById(firstPage.results),
          totalCount: firstPage.count,
          nextUrl: firstPage.next,
        ),
      );
    } on Object catch (error, stackTrace) {
      if (generation != _generation) return;
      state = AsyncError<NotificationsListState>(error, stackTrace);
    }
  }

  Future<void> refresh() async {
    _loadMoreInFlight = false;
    final generation = ++_generation;
    final previousData = state.asData?.value;

    try {
      final repository = ref.read(notificationsRepositoryProvider);
      final firstPage = await repository.list(page: 1);
      await ref.read(unreadNotificationsCountProvider.notifier).refresh();
      if (generation != _generation) return;
      state = AsyncData<NotificationsListState>(
        NotificationsListState(
          items: _dedupeById(firstPage.results),
          totalCount: firstPage.count,
          nextUrl: firstPage.next,
        ),
      );
    } on Object catch (error, stackTrace) {
      if (generation != _generation) return;
      if (previousData != null && previousData.items.isNotEmpty) {
        state = AsyncData<NotificationsListState>(
          previousData.copyWith(
            isLoadingMore: false,
            loadMoreErrorMessage: _messageFromError(error),
          ),
        );
      } else {
        state = AsyncError<NotificationsListState>(error, stackTrace);
      }
    }
  }

  Future<void> loadMore() async {
    if (_loadMoreInFlight) return;
    final current = state.asData?.value;
    if (current == null || current.isLoadingMore || !current.hasMore) {
      return;
    }

    final generation = _generation;
    _loadMoreInFlight = true;
    state = AsyncData<NotificationsListState>(
      current.copyWith(isLoadingMore: true, clearLoadMoreError: true),
    );

    try {
      final nextPage = await ref
          .read(notificationsRepositoryProvider)
          .listFromUrl(current.nextUrl!);
      if (generation != _generation) return;

      final merged = _dedupeById(<NotificationItem>[
        ...current.items,
        ...nextPage.results,
      ]);
      state = AsyncData<NotificationsListState>(
        current.copyWith(
          items: merged,
          totalCount: nextPage.count,
          nextUrl: nextPage.next,
          replaceNextUrl: true,
          isLoadingMore: false,
          clearLoadMoreError: true,
        ),
      );
    } on Object catch (error) {
      if (generation != _generation) return;
      state = AsyncData<NotificationsListState>(
        current.copyWith(
          isLoadingMore: false,
          loadMoreErrorMessage: _messageFromError(error),
        ),
      );
    } finally {
      if (generation == _generation) {
        _loadMoreInFlight = false;
      }
    }
  }

  /// Marks a single notification as read (`POST notifications/{id}/read/`) and
  /// decrements the unread badge count.
  Future<String?> markRead(int id) async {
    final current = state.asData?.value;
    final target = current?.items.where((item) => item.id == id).firstOrNull;
    if (target != null && target.isRead) {
      return null;
    }

    try {
      final updatedItem = await ref
          .read(notificationsRepositoryProvider)
          .markRead(id);
      final latest = state.asData?.value;
      if (latest != null) {
        final nextItems = <NotificationItem>[
          for (final item in latest.items)
            if (item.id == id) updatedItem else item,
        ];
        state = AsyncData<NotificationsListState>(
          latest.copyWith(items: nextItems),
        );
      }
      ref.read(unreadNotificationsCountProvider.notifier).decrement();
      return null;
    } on Object catch (error) {
      return _messageFromError(error);
    }
  }

  /// Marks all notifications for the current user as read
  /// (`POST notifications/read-all/`).
  Future<String?> markAllRead() async {
    final current = state.asData?.value;
    if (current == null || current.isMarkingAllRead) {
      return null;
    }

    state = AsyncData<NotificationsListState>(
      current.copyWith(isMarkingAllRead: true),
    );

    try {
      final newUnreadCount = await ref
          .read(notificationsRepositoryProvider)
          .markAllRead();
      final latest = state.asData?.value ?? current;
      final readItems = <NotificationItem>[
        for (final item in latest.items) item.copyWith(isRead: true),
      ];
      state = AsyncData<NotificationsListState>(
        latest.copyWith(items: readItems, isMarkingAllRead: false),
      );
      ref
          .read(unreadNotificationsCountProvider.notifier)
          .setCount(newUnreadCount);
      return null;
    } on Object catch (error) {
      final latest = state.asData?.value ?? current;
      state = AsyncData<NotificationsListState>(
        latest.copyWith(isMarkingAllRead: false),
      );
      return _messageFromError(error);
    }
  }

  /// Deletes a single notification (`DELETE notifications/{id}/`), removing it
  /// from loaded state and decrementing [unreadNotificationsCountProvider] when
  /// the deleted notification was unread.
  Future<String?> deleteNotification(int id) async {
    final current = state.asData?.value;
    final target = current?.items.where((item) => item.id == id).firstOrNull;

    try {
      await ref.read(notificationsRepositoryProvider).deleteNotification(id);
      final latest = state.asData?.value;
      if (latest != null) {
        final nextItems = <NotificationItem>[
          for (final item in latest.items)
            if (item.id != id) item,
        ];
        final nextCount = latest.totalCount > 0 ? latest.totalCount - 1 : 0;
        state = AsyncData<NotificationsListState>(
          latest.copyWith(items: nextItems, totalCount: nextCount),
        );
      }
      if (target != null && !target.isRead) {
        ref.read(unreadNotificationsCountProvider.notifier).decrement();
      }
      return null;
    } on Object catch (error) {
      return _messageFromError(error);
    }
  }

  /// Deletes all read notifications (`DELETE notifications/clear-read/`) and
  /// keeps the loaded list and unread badge count synchronized.
  Future<({int? deletedCount, String? errorMessage})>
  clearReadNotifications() async {
    final current = state.asData?.value;
    if (current == null || current.isClearingRead) {
      return (deletedCount: null, errorMessage: null);
    }

    state = AsyncData<NotificationsListState>(
      current.copyWith(isClearingRead: true),
    );

    try {
      final repository = ref.read(notificationsRepositoryProvider);
      final deleted = await repository.clearReadNotifications();
      final generation = ++_generation;

      try {
        final firstPage = await repository.list(page: 1);
        await ref.read(unreadNotificationsCountProvider.notifier).refresh();
        if (generation == _generation) {
          state = AsyncData<NotificationsListState>(
            NotificationsListState(
              items: _dedupeById(firstPage.results),
              totalCount: firstPage.count,
              nextUrl: firstPage.next,
            ),
          );
        }
      } on Object {
        if (generation == _generation) {
          final latest = state.asData?.value ?? current;
          final unreadOnly = <NotificationItem>[
            for (final item in latest.items)
              if (!item.isRead) item,
          ];
          final nextTotal = (latest.totalCount - deleted).clamp(
            unreadOnly.length,
            latest.totalCount,
          );
          state = AsyncData<NotificationsListState>(
            latest.copyWith(
              items: unreadOnly,
              totalCount: nextTotal,
              isClearingRead: false,
            ),
          );
        }
      }

      return (deletedCount: deleted, errorMessage: null);
    } on Object catch (error) {
      final latest = state.asData?.value ?? current;
      state = AsyncData<NotificationsListState>(
        latest.copyWith(isClearingRead: false),
      );
      return (deletedCount: null, errorMessage: _messageFromError(error));
    }
  }

  static List<NotificationItem> _dedupeById(Iterable<NotificationItem> input) {
    final seen = <int>{};
    return <NotificationItem>[
      for (final item in input)
        if (seen.add(item.id)) item,
    ];
  }

  static String _messageFromError(Object error) {
    if (error is ApiException && error.message.trim().isNotEmpty) {
      return error.message.trim();
    }
    return ErrorState.genericMessage;
  }
}

final notificationsControllerProvider =
    AsyncNotifierProvider<NotificationsController, NotificationsListState>(
      NotificationsController.new,
      retry: (_, _) => null,
    );

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/network/api_exception.dart';
import '../../../core/router/app_router.dart';
import '../../../core/theme/app_tokens.dart';
import '../../../core/widgets/empty_state.dart';
import '../../../core/widgets/error_state.dart';
import '../../../core/widgets/offline_banner.dart';
import '../../../core/widgets/request_card.dart';
import '../../../core/widgets/skeleton_list.dart';
import '../../requests/presentation/request_detail_screen.dart';
import '../application/notifications_controller.dart';
import '../domain/notification_models.dart';

/// Shared in-app Notifications screen (`Alerts` tab for both requester and
/// technician roles) with pull-to-refresh, pagination, mark-read, mark-all-read,
/// swipe/button single-delete, bulk clear-read, and tap-through to request detail.
class NotificationsScreen extends ConsumerWidget {
  const NotificationsScreen({super.key});

  Future<void> _confirmAndClearRead(
    BuildContext context,
    WidgetRef ref,
  ) async {
    final tokens = context.tokens;
    final textTheme = Theme.of(context).textTheme;

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        key: const Key('clear_read_notifications_dialog'),
        backgroundColor: tokens.surface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppRadii.card),
          side: BorderSide(color: tokens.border, width: AppSpacing.hairline),
        ),
        title: Text(
          'Clear read notifications?',
          style: textTheme.titleLarge?.copyWith(color: tokens.text),
        ),
        content: SingleChildScrollView(
          child: Text(
            'All read notifications will be permanently removed.',
            style: textTheme.bodyMedium?.copyWith(color: tokens.muted),
          ),
        ),
        actions: <Widget>[
          TextButton(
            key: const Key('clear_read_cancel_button'),
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            key: const Key('clear_read_confirm_button'),
            style: FilledButton.styleFrom(backgroundColor: tokens.danger),
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Clear read'),
          ),
        ],
      ),
    );
    if (confirmed != true || !context.mounted) return;

    final result = await ref
        .read(notificationsControllerProvider.notifier)
        .clearReadNotifications();
    if (!context.mounted) return;

    if (result.errorMessage != null) {
      ScaffoldMessenger.maybeOf(context)
        ?..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(result.errorMessage!)));
      return;
    }

    final count = result.deletedCount ?? 0;
    final message = count == 1
        ? 'Cleared 1 read notification.'
        : 'Cleared $count read notifications.';
    ScaffoldMessenger.maybeOf(context)
      ?..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final listAsync = ref.watch(notificationsControllerProvider);
    final unreadCount = ref.watch(unreadNotificationsCountProvider);
    final loadedState = listAsync.asData?.value;
    final isBusy =
        loadedState != null &&
        (loadedState.isMarkingAllRead || loadedState.isClearingRead);
    final canMarkAllRead =
        loadedState != null &&
        !isBusy &&
        (unreadCount > 0 || loadedState.hasUnreadInLoaded);
    final canClearRead =
        loadedState != null &&
        !isBusy &&
        (loadedState.hasReadInLoaded || loadedState.totalCount > unreadCount);

    final tokens = context.tokens;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Notifications'),
        bottom: const PreferredSize(
          preferredSize: Size.fromHeight(AppSpacing.hairline),
          child: Divider(height: AppSpacing.hairline),
        ),
      ),
      body: SafeArea(
        child: Column(
          children: <Widget>[
            const OfflineBanner(),
            Container(
              width: double.infinity,
              color: tokens.surface,
              padding: const EdgeInsets.symmetric(
                horizontal: AppSpacing.s12,
                vertical: AppSpacing.s4,
              ),
              child: Wrap(
                alignment: WrapAlignment.end,
                spacing: AppSpacing.s8,
                runSpacing: AppSpacing.s4,
                children: <Widget>[
                  TextButton(
                    key: const Key('notifications_mark_all_read_button'),
                    style: TextButton.styleFrom(
                      padding: const EdgeInsets.symmetric(
                        horizontal: AppSpacing.s8,
                      ),
                      minimumSize: const Size(
                        AppSpacing.minTouchTarget,
                        AppSpacing.minTouchTarget,
                      ),
                    ),
                    onPressed: canMarkAllRead
                        ? () async {
                            final error = await ref
                                .read(notificationsControllerProvider.notifier)
                                .markAllRead();
                            if (!context.mounted) return;
                            if (error != null) {
                              ScaffoldMessenger.maybeOf(context)
                                ?..hideCurrentSnackBar()
                                ..showSnackBar(SnackBar(content: Text(error)));
                            } else {
                              ScaffoldMessenger.maybeOf(context)
                                ?..hideCurrentSnackBar()
                                ..showSnackBar(
                                  const SnackBar(
                                    content: Text(
                                      'All notifications marked as read.',
                                    ),
                                  ),
                                );
                            }
                          }
                        : null,
                    child: Text(
                      loadedState != null && loadedState.isMarkingAllRead
                          ? 'Marking...'
                          : 'Mark all read',
                    ),
                  ),
                  TextButton(
                    key: const Key('notifications_clear_read_button'),
                    style: TextButton.styleFrom(
                      padding: const EdgeInsets.symmetric(
                        horizontal: AppSpacing.s8,
                      ),
                      minimumSize: const Size(
                        AppSpacing.minTouchTarget,
                        AppSpacing.minTouchTarget,
                      ),
                    ),
                    onPressed: canClearRead
                        ? () => _confirmAndClearRead(context, ref)
                        : null,
                    child: Text(
                      loadedState != null && loadedState.isClearingRead
                          ? 'Clearing...'
                          : 'Clear read',
                    ),
                  ),
                ],
              ),
            ),
            const Divider(height: AppSpacing.hairline),
            Expanded(
              child: listAsync.when(
                loading: () => const SkeletonList(),
                error: (error, _) {
                  final message = error is ApiException ? error.message : '';
                  return ErrorState(
                    message: message,
                    onRetry: () {
                      ref
                          .read(notificationsControllerProvider.notifier)
                          .retryInitialLoad();
                    },
                  );
                },
                data: (listState) =>
                    _NotificationsListContent(listState: listState),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _NotificationsListContent extends ConsumerWidget {
  const _NotificationsListContent({required this.listState});

  final NotificationsListState listState;

  Future<void> _handleTapNotification(
    BuildContext context,
    WidgetRef ref,
    NotificationItem item,
  ) async {
    if (!item.isRead) {
      final error = await ref
          .read(notificationsControllerProvider.notifier)
          .markRead(item.id);
      if (error != null && context.mounted) {
        ScaffoldMessenger.maybeOf(
          context,
        )?.showSnackBar(SnackBar(content: Text(error)));
      }
    }

    if (!context.mounted || item.requestId == null) {
      return;
    }
    final targetId = item.requestId!;
    final router = GoRouter.maybeOf(context);
    if (router != null) {
      context.push(AppRoutes.requestDetailPath(targetId));
    } else {
      Navigator.of(context).push<void>(
        MaterialPageRoute<void>(
          builder: (_) => RequestDetailScreen(requestId: targetId),
        ),
      );
    }
  }

  Future<bool> _handleDeleteNotification(
    BuildContext context,
    WidgetRef ref,
    NotificationItem item,
  ) async {
    final error = await ref
        .read(notificationsControllerProvider.notifier)
        .deleteNotification(item.id);
    if (!context.mounted) return error == null;
    if (error != null) {
      ScaffoldMessenger.maybeOf(context)
        ?..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(error)));
      return false;
    }
    ScaffoldMessenger.maybeOf(context)
      ?..hideCurrentSnackBar()
      ..showSnackBar(const SnackBar(content: Text('Notification deleted.')));
    return true;
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (listState.items.isEmpty) {
      return RefreshIndicator(
        onRefresh: () =>
            ref.read(notificationsControllerProvider.notifier).refresh(),
        child: const CustomScrollView(
          physics: AlwaysScrollableScrollPhysics(),
          slivers: <Widget>[
            SliverFillRemaining(
              hasScrollBody: false,
              child: EmptyState(
                icon: Icons.notifications_none_rounded,
                message: 'No notifications yet',
              ),
            ),
          ],
        ),
      );
    }

    final tokens = context.tokens;
    final showFooter =
        listState.isLoadingMore || listState.loadMoreErrorMessage != null;
    final totalCount = listState.items.length + (showFooter ? 1 : 0);

    return RefreshIndicator(
      onRefresh: () =>
          ref.read(notificationsControllerProvider.notifier).refresh(),
      child: NotificationListener<ScrollNotification>(
        onNotification: (notification) {
          if (notification.metrics.pixels >=
                  notification.metrics.maxScrollExtent - 160 &&
              listState.hasMore &&
              !listState.isLoadingMore &&
              listState.loadMoreErrorMessage == null) {
            ref.read(notificationsControllerProvider.notifier).loadMore();
          }
          return false;
        },
        child: ListView.separated(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.fromLTRB(
            AppSpacing.s16,
            AppSpacing.s16,
            AppSpacing.s16,
            AppSpacing.s32,
          ),
          itemCount: totalCount,
          separatorBuilder: (_, _) => const SizedBox(height: AppSpacing.s12),
          itemBuilder: (context, index) {
            if (index < listState.items.length) {
              final item = listState.items[index];
              return Dismissible(
                key: Key('notification_dismissible_${item.id}'),
                direction: DismissDirection.endToStart,
                background: Container(
                  alignment: Alignment.centerRight,
                  padding: const EdgeInsets.symmetric(
                    horizontal: AppSpacing.s20,
                  ),
                  decoration: BoxDecoration(
                    color: tokens.alertDanger.background,
                    borderRadius: BorderRadius.circular(AppRadii.card),
                    border: Border.all(
                      color: tokens.danger,
                      width: AppSpacing.hairline,
                    ),
                  ),
                  child: Icon(
                    Icons.delete_outline_rounded,
                    color: tokens.alertDanger.foreground,
                    size: AppSpacing.s24,
                  ),
                ),
                confirmDismiss: (_) =>
                    _handleDeleteNotification(context, ref, item),
                child: _NotificationCard(
                  item: item,
                  onTap: () => _handleTapNotification(context, ref, item),
                  onMarkRead: item.isRead
                      ? null
                      : () async {
                          final error = await ref
                              .read(notificationsControllerProvider.notifier)
                              .markRead(item.id);
                          if (error != null && context.mounted) {
                            ScaffoldMessenger.maybeOf(
                              context,
                            )?.showSnackBar(SnackBar(content: Text(error)));
                          }
                        },
                  onDelete: () => _handleDeleteNotification(context, ref, item),
                ),
              );
            }

            if (listState.isLoadingMore) {
              final disableAnimations =
                  MediaQuery.maybeDisableAnimationsOf(context) ?? false;
              return Padding(
                padding: const EdgeInsets.symmetric(vertical: AppSpacing.s16),
                child: Center(
                  child: SizedBox(
                    width: AppSpacing.s24,
                    height: AppSpacing.s24,
                    child: CircularProgressIndicator(
                      value: disableAnimations ? 0.7 : null,
                      strokeWidth: 2,
                      color: context.tokens.accent,
                    ),
                  ),
                ),
              );
            }

            return _NotificationsLoadMoreRetryBanner(
              message: listState.loadMoreErrorMessage!,
              onRetry: () {
                if (listState.hasMore) {
                  ref.read(notificationsControllerProvider.notifier).loadMore();
                } else {
                  ref.read(notificationsControllerProvider.notifier).refresh();
                }
              },
            );
          },
        ),
      ),
    );
  }
}

class _NotificationCard extends StatelessWidget {
  const _NotificationCard({
    required this.item,
    required this.onTap,
    this.onMarkRead,
    required this.onDelete,
  });

  final NotificationItem item;
  final VoidCallback onTap;
  final VoidCallback? onMarkRead;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final textTheme = Theme.of(context).textTheme;
    final isUnread = !item.isRead;
    final cardRadius = BorderRadius.circular(AppRadii.card);

    return Material(
      color: isUnread ? tokens.accentSoft : tokens.surface,
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: cardRadius,
        side: BorderSide(
          color: isUnread ? tokens.accent : tokens.border,
          width: AppSpacing.hairline,
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        key: Key('notification_card_${item.id}'),
        onTap: onTap,
        borderRadius: cardRadius,
        child: Padding(
          padding: const EdgeInsets.all(AppSpacing.s16),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Padding(
                padding: const EdgeInsets.only(top: AppSpacing.s4),
                child: Container(
                  width: AppSpacing.s8,
                  height: AppSpacing.s8,
                  decoration: BoxDecoration(
                    color: isUnread ? tokens.accent : Colors.transparent,
                    shape: BoxShape.circle,
                  ),
                ),
              ),
              const SizedBox(width: AppSpacing.s12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Wrap(
                      spacing: AppSpacing.s8,
                      runSpacing: AppSpacing.s4,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: <Widget>[
                        if (item.referenceNo.isNotEmpty)
                          Text(
                            item.referenceNo,
                            style: textTheme.labelMedium?.copyWith(
                              color: isUnread ? tokens.accent : tokens.muted,
                            ),
                          ),
                        Text(
                          RequestCard.formatRelativeAge(item.createdAt),
                          style: textTheme.bodySmall?.copyWith(
                            color: tokens.muted,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: AppSpacing.s4),
                    Text(
                      item.title,
                      style: textTheme.titleMedium?.copyWith(
                        color: tokens.text,
                      ),
                    ),
                    const SizedBox(height: AppSpacing.s4),
                    Text(
                      item.message,
                      style: textTheme.bodyMedium?.copyWith(
                        color: isUnread ? tokens.text : tokens.muted,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: AppSpacing.s4),
              Column(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  if (onMarkRead != null)
                    IconButton(
                      key: Key('notification_mark_read_${item.id}'),
                      tooltip: 'Mark as read',
                      constraints: const BoxConstraints(
                        minWidth: AppSpacing.minTouchTarget,
                        minHeight: AppSpacing.minTouchTarget,
                      ),
                      onPressed: onMarkRead,
                      icon: Icon(
                        Icons.done_rounded,
                        size: AppSpacing.s20,
                        color: tokens.accent,
                      ),
                    ),
                  IconButton(
                    key: Key('notification_delete_${item.id}'),
                    tooltip: 'Delete notification',
                    constraints: const BoxConstraints(
                      minWidth: AppSpacing.minTouchTarget,
                      minHeight: AppSpacing.minTouchTarget,
                    ),
                    onPressed: onDelete,
                    icon: Icon(
                      Icons.delete_outline_rounded,
                      size: AppSpacing.s20,
                      color: tokens.muted,
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _NotificationsLoadMoreRetryBanner extends StatelessWidget {
  const _NotificationsLoadMoreRetryBanner({
    required this.message,
    required this.onRetry,
  });

  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final alertColors = tokens.alertDanger;
    final textTheme = Theme.of(context).textTheme;

    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.s12,
        vertical: AppSpacing.s8,
      ),
      decoration: BoxDecoration(
        color: alertColors.background,
        borderRadius: BorderRadius.circular(AppRadii.card),
        border: Border.all(color: tokens.border, width: AppSpacing.hairline),
      ),
      child: Row(
        children: <Widget>[
          Icon(
            Icons.error_outline_rounded,
            size: AppSpacing.s20,
            color: alertColors.foreground,
          ),
          const SizedBox(width: AppSpacing.s8),
          Expanded(
            child: Text(
              message,
              style: textTheme.bodySmall?.copyWith(
                color: alertColors.foreground,
              ),
            ),
          ),
          const SizedBox(width: AppSpacing.s8),
          TextButton(
            key: const Key('notifications_load_more_retry_button'),
            onPressed: onRetry,
            child: const Text('Retry'),
          ),
        ],
      ),
    );
  }
}

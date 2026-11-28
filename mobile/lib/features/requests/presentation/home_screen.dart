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
import '../application/requests_list_controller.dart';
import '../domain/request_models.dart';

/// Requester home screen (`Requests` tab) with status filter chips,
/// paginated request cards, pull-to-refresh, offline advisory banner,
/// and the `"New request"` floating action button.
class RequesterHomeScreen extends ConsumerWidget {
  const RequesterHomeScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final selectedFilter = ref.watch(selectedRequestStatusFilterProvider);
    final listAsync = ref.watch(requestsListControllerProvider);
    final tokens = context.tokens;

    return Scaffold(
      appBar: AppBar(
        title: const Text('My Requests'),
        bottom: const PreferredSize(
          preferredSize: Size.fromHeight(AppSpacing.hairline),
          child: Divider(height: AppSpacing.hairline),
        ),
      ),
      floatingActionButton: FloatingActionButton.extended(
        key: const Key('new_request_fab'),
        elevation: 0,
        focusElevation: 0,
        hoverElevation: 0,
        highlightElevation: 0,
        backgroundColor: tokens.accent,
        foregroundColor: tokens.surface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppRadii.control),
        ),
        onPressed: () => context.push(AppRoutes.newRequest),
        icon: const Icon(Icons.add_rounded),
        label: const Text('New request'),
      ),
      body: SafeArea(
        child: Column(
          children: <Widget>[
            const OfflineBanner(),
            _StatusFilterBar(
              selectedFilter: selectedFilter,
              onSelected: (filter) {
                ref
                    .read(selectedRequestStatusFilterProvider.notifier)
                    .select(filter);
              },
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
                          .read(requestsListControllerProvider.notifier)
                          .retryInitialLoad();
                    },
                  );
                },
                data: (listState) => _RequestsListContent(
                  listState: listState,
                  selectedFilter: selectedFilter,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _StatusFilterBar extends StatelessWidget {
  const _StatusFilterBar({
    required this.selectedFilter,
    required this.onSelected,
  });

  final RequestStatusFilter selectedFilter;
  final ValueChanged<RequestStatusFilter> onSelected;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final textTheme = Theme.of(context).textTheme;

    return Container(
      color: tokens.surface,
      width: double.infinity,
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.s16,
          vertical: AppSpacing.s8,
        ),
        child: Row(
          children: <Widget>[
            for (
              var i = 0;
              i < RequestStatusFilter.values.length;
              i++
            ) ...<Widget>[
              if (i > 0) const SizedBox(width: AppSpacing.s8),
              _StatusFilterChip(
                filter: RequestStatusFilter.values[i],
                isSelected: RequestStatusFilter.values[i] == selectedFilter,
                textTheme: textTheme,
                tokens: tokens,
                onTap: () => onSelected(RequestStatusFilter.values[i]),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _StatusFilterChip extends StatelessWidget {
  const _StatusFilterChip({
    required this.filter,
    required this.isSelected,
    required this.textTheme,
    required this.tokens,
    required this.onTap,
  });

  final RequestStatusFilter filter;
  final bool isSelected;
  final TextTheme textTheme;
  final CampusFixTokens tokens;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      selected: isSelected,
      child: Material(
        color: isSelected ? tokens.accentSoft : tokens.surface,
        shape: StadiumBorder(
          side: BorderSide(
            color: isSelected ? tokens.accent : tokens.border,
            width: AppSpacing.hairline,
          ),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          key: Key('request_filter_chip_${filter.queryValue ?? 'all'}'),
          onTap: onTap,
          customBorder: const StadiumBorder(),
          child: ConstrainedBox(
            constraints: const BoxConstraints(
              minHeight: AppSpacing.minTouchTarget,
            ),
            child: Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: AppSpacing.s16,
                vertical: AppSpacing.s8,
              ),
              child: Center(
                child: Text(
                  filter.label,
                  style: textTheme.labelLarge?.copyWith(
                    color: isSelected ? tokens.accent : tokens.text,
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _RequestsListContent extends ConsumerWidget {
  const _RequestsListContent({
    required this.listState,
    required this.selectedFilter,
  });

  final RequestsListState listState;
  final RequestStatusFilter selectedFilter;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (listState.items.isEmpty) {
      return RefreshIndicator(
        onRefresh: () =>
            ref.read(requestsListControllerProvider.notifier).refresh(),
        child: CustomScrollView(
          physics: const AlwaysScrollableScrollPhysics(),
          slivers: <Widget>[
            SliverFillRemaining(
              hasScrollBody: false,
              child: Padding(
                padding: const EdgeInsets.only(bottom: AppSpacing.s32 * 2),
                child: selectedFilter == RequestStatusFilter.all
                    ? EmptyState(
                        icon: Icons.inbox_outlined,
                        message: 'No requests yet',
                        actionLabel: 'New request',
                        onAction: () => context.push(AppRoutes.newRequest),
                      )
                    : const EmptyState(
                        icon: Icons.filter_list_off_rounded,
                        message: 'No requests with this status',
                      ),
              ),
            ),
          ],
        ),
      );
    }

    final showFooter =
        listState.isLoadingMore || listState.loadMoreErrorMessage != null;
    final totalCount = listState.items.length + (showFooter ? 1 : 0);

    return RefreshIndicator(
      onRefresh: () =>
          ref.read(requestsListControllerProvider.notifier).refresh(),
      child: NotificationListener<ScrollNotification>(
        onNotification: (notification) {
          if (notification.metrics.pixels >=
                  notification.metrics.maxScrollExtent - 160 &&
              listState.hasMore &&
              !listState.isLoadingMore &&
              listState.loadMoreErrorMessage == null) {
            ref.read(requestsListControllerProvider.notifier).loadMore();
          }
          return false;
        },
        child: ListView.separated(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.fromLTRB(
            AppSpacing.s16,
            AppSpacing.s16,
            AppSpacing.s16,
            AppSpacing.s32 * 3,
          ),
          itemCount: totalCount,
          separatorBuilder: (_, _) => const SizedBox(height: AppSpacing.s12),
          itemBuilder: (context, index) {
            if (index < listState.items.length) {
              final item = listState.items[index];
              return RequestCard(
                key: Key('request_card_${item.id}'),
                reference: item.referenceNo,
                title: item.title,
                locationText: item.locationText,
                status: item.status,
                priority: item.priority,
                createdAt: item.createdAt,
                onTap: () => context.push(AppRoutes.requestDetailPath(item.id)),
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

            return _LoadMoreRetryBanner(
              message: listState.loadMoreErrorMessage!,
              onRetry: () {
                if (listState.hasMore) {
                  ref.read(requestsListControllerProvider.notifier).loadMore();
                } else {
                  ref.read(requestsListControllerProvider.notifier).refresh();
                }
              },
            );
          },
        ),
      ),
    );
  }
}

class _LoadMoreRetryBanner extends StatelessWidget {
  const _LoadMoreRetryBanner({required this.message, required this.onRetry});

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
            key: const Key('load_more_retry_button'),
            onPressed: onRetry,
            child: const Text('Retry'),
          ),
        ],
      ),
    );
  }
}

/// Temporary screen for routes scheduled for batches M6 (`/requests/:id`)
/// and M7 (`/requests/new`).
class RequestStepPlaceholderScreen extends StatelessWidget {
  const RequestStepPlaceholderScreen({
    super.key,
    required this.title,
    this.message = 'Coming in the next step',
  });

  final String title;
  final String message;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final textTheme = Theme.of(context).textTheme;

    return Scaffold(
      appBar: AppBar(
        title: Text(title),
        bottom: const PreferredSize(
          preferredSize: Size.fromHeight(AppSpacing.hairline),
          child: Divider(height: AppSpacing.hairline),
        ),
      ),
      body: SafeArea(
        child: Center(
          child: Padding(
            padding: const EdgeInsets.all(AppSpacing.s24),
            child: Card(
              child: Padding(
                padding: const EdgeInsets.all(AppSpacing.s24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    Container(
                      padding: const EdgeInsets.all(AppSpacing.s12),
                      decoration: BoxDecoration(
                        color: tokens.accentSoft,
                        shape: BoxShape.circle,
                      ),
                      child: Icon(
                        Icons.construction_rounded,
                        size: AppSpacing.s24,
                        color: tokens.accent,
                      ),
                    ),
                    const SizedBox(height: AppSpacing.s16),
                    Text(
                      message,
                      textAlign: TextAlign.center,
                      style: textTheme.titleMedium,
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

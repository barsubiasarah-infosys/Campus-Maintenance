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
import '../../requests/presentation/request_list_filter_bar.dart';
import '../application/technician_jobs_controller.dart';

/// Technician Jobs screen (`Jobs` bottom-navigation tab) with three status tabs
/// (`Assigned`, `In progress`, and `Done` merging `completed` + `closed`),
/// paginated job cards showing requester name and relative age, pull-to-refresh,
/// skeleton loading, per-tab empty states, error retry, and offline banner.
class TechnicianJobsScreen extends ConsumerWidget {
  const TechnicianJobsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final selectedTab = ref.watch(selectedTechnicianJobTabProvider);
    final filters = ref.watch(technicianListFiltersProvider);
    final jobsAsync = ref.watch(technicianJobsControllerProvider);

    return Scaffold(
      appBar: AppBar(
        title: const Text('My Jobs'),
        bottom: const PreferredSize(
          preferredSize: Size.fromHeight(AppSpacing.hairline),
          child: Divider(height: AppSpacing.hairline),
        ),
      ),
      body: SafeArea(
        child: Column(
          children: <Widget>[
            const OfflineBanner(),
            RequestSearchAndFilterBar(
              filters: filters,
              searchKeyPrefix: 'technician',
              onSearchChanged: (query) {
                ref
                    .read(technicianJobsControllerProvider.notifier)
                    .setSearch(query);
              },
              onApplyFilters: (next) {
                ref
                    .read(technicianJobsControllerProvider.notifier)
                    .applyFilters(next);
              },
            ),
            _TechnicianJobTabBar(
              selectedTab: selectedTab,
              onSelected: (tab) {
                ref.read(selectedTechnicianJobTabProvider.notifier).select(tab);
              },
            ),
            const Divider(height: AppSpacing.hairline),
            Expanded(
              child: jobsAsync.when(
                loading: () => const SkeletonList(),
                error: (error, _) {
                  final message = error is ApiException ? error.message : '';
                  return ErrorState(
                    message: message,
                    onRetry: () {
                      ref
                          .read(technicianJobsControllerProvider.notifier)
                          .retryInitialLoad();
                    },
                  );
                },
                data: (jobsState) => _TechnicianJobsListContent(
                  jobsState: jobsState,
                  selectedTab: selectedTab,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _TechnicianJobTabBar extends StatelessWidget {
  const _TechnicianJobTabBar({
    required this.selectedTab,
    required this.onSelected,
  });

  final TechnicianJobTab selectedTab;
  final ValueChanged<TechnicianJobTab> onSelected;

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
              i < TechnicianJobTab.values.length;
              i++
            ) ...<Widget>[
              if (i > 0) const SizedBox(width: AppSpacing.s8),
              _TechnicianTabChip(
                tab: TechnicianJobTab.values[i],
                isSelected: TechnicianJobTab.values[i] == selectedTab,
                textTheme: textTheme,
                tokens: tokens,
                onTap: () => onSelected(TechnicianJobTab.values[i]),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _TechnicianTabChip extends StatelessWidget {
  const _TechnicianTabChip({
    required this.tab,
    required this.isSelected,
    required this.textTheme,
    required this.tokens,
    required this.onTap,
  });

  final TechnicianJobTab tab;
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
          key: Key('technician_tab_${tab.keySuffix}'),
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
                  tab.label,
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

class _TechnicianJobsListContent extends ConsumerWidget {
  const _TechnicianJobsListContent({
    required this.jobsState,
    required this.selectedTab,
  });

  final TechnicianJobsState jobsState;
  final TechnicianJobTab selectedTab;

  static IconData _emptyIconForTab(TechnicianJobTab tab) {
    switch (tab) {
      case TechnicianJobTab.assigned:
        return Icons.assignment_turned_in_outlined;
      case TechnicianJobTab.inProgress:
        return Icons.handyman_outlined;
      case TechnicianJobTab.done:
        return Icons.task_alt_rounded;
    }
  }

  void _openJobDetail(BuildContext context, int requestId) {
    final router = GoRouter.maybeOf(context);
    if (router != null) {
      context.push(AppRoutes.requestDetailPath(requestId));
      return;
    }
    Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (_) => RequestDetailScreen(requestId: requestId),
      ),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (jobsState.items.isEmpty) {
      return RefreshIndicator(
        onRefresh: () =>
            ref.read(technicianJobsControllerProvider.notifier).refresh(),
        child: CustomScrollView(
          physics: const AlwaysScrollableScrollPhysics(),
          slivers: <Widget>[
            SliverFillRemaining(
              hasScrollBody: false,
              child: EmptyState(
                icon: _emptyIconForTab(selectedTab),
                message: selectedTab.emptyMessage,
              ),
            ),
          ],
        ),
      );
    }

    final now = ref.watch(technicianNowProvider)();
    final showFooter =
        jobsState.isLoadingMore || jobsState.loadMoreErrorMessage != null;
    final totalCount = jobsState.items.length + (showFooter ? 1 : 0);

    return RefreshIndicator(
      onRefresh: () =>
          ref.read(technicianJobsControllerProvider.notifier).refresh(),
      child: NotificationListener<ScrollNotification>(
        onNotification: (notification) {
          if (notification.metrics.pixels >=
                  notification.metrics.maxScrollExtent - 160 &&
              jobsState.hasMore &&
              !jobsState.isLoadingMore &&
              jobsState.loadMoreErrorMessage == null) {
            ref.read(technicianJobsControllerProvider.notifier).loadMore();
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
            if (index < jobsState.items.length) {
              final item = jobsState.items[index];
              return RequestCard(
                key: Key('technician_job_card_${item.id}'),
                reference: item.referenceNo,
                title: item.title,
                locationText: item.locationText,
                categoryName: item.category.name,
                slaState: item.slaState,
                requesterName: item.requester.fullName,
                createdAgoText: RequestCard.formatRelativeAge(
                  item.createdAt,
                  now: now,
                ),
                status: item.status,
                priority: item.priority,
                createdAt: item.createdAt,
                onTap: () => _openJobDetail(context, item.id),
              );
            }

            if (jobsState.isLoadingMore) {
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
              message: jobsState.loadMoreErrorMessage!,
              onRetry: () {
                if (jobsState.hasMore) {
                  ref
                      .read(technicianJobsControllerProvider.notifier)
                      .loadMore();
                } else {
                  ref.read(technicianJobsControllerProvider.notifier).refresh();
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
            key: const Key('technician_load_more_retry_button'),
            onPressed: onRetry,
            child: const Text('Retry'),
          ),
        ],
      ),
    );
  }
}

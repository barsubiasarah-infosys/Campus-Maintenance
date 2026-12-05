import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/network/api_exception.dart';
import '../../../core/widgets/error_state.dart';
import '../../auth/application/session_controller.dart';
import '../../auth/application/session_state.dart';
import '../data/requests_repository.dart';
import '../domain/request_models.dart';

/// Paginated state for the requester service-requests list.
@immutable
class RequestsListState {
  RequestsListState({
    required List<RequestSummary> items,
    required this.totalCount,
    required this.nextUrl,
    required this.selectedFilter,
    this.filters = const RequestListFilters(),
    this.isLoadingMore = false,
    this.loadMoreErrorMessage,
  }) : items = List<RequestSummary>.unmodifiable(items);

  final List<RequestSummary> items;
  final int totalCount;
  final String? nextUrl;
  final RequestStatusFilter selectedFilter;
  final RequestListFilters filters;
  final bool isLoadingMore;
  final String? loadMoreErrorMessage;

  bool get hasMore => nextUrl != null && nextUrl!.isNotEmpty;

  int get activeFilterCount => filters.activeFilterCount;

  RequestsListState copyWith({
    List<RequestSummary>? items,
    int? totalCount,
    String? nextUrl,
    bool replaceNextUrl = false,
    RequestStatusFilter? selectedFilter,
    RequestListFilters? filters,
    bool? isLoadingMore,
    String? loadMoreErrorMessage,
    bool clearLoadMoreError = false,
  }) {
    return RequestsListState(
      items: items ?? this.items,
      totalCount: totalCount ?? this.totalCount,
      nextUrl: replaceNextUrl ? nextUrl : (nextUrl ?? this.nextUrl),
      selectedFilter: selectedFilter ?? this.selectedFilter,
      filters: filters ?? this.filters,
      isLoadingMore: isLoadingMore ?? this.isLoadingMore,
      loadMoreErrorMessage: clearLoadMoreError
          ? null
          : (loadMoreErrorMessage ?? this.loadMoreErrorMessage),
    );
  }
}

/// Active status chip filter for the requester home screen.
class SelectedRequestStatusFilterNotifier
    extends Notifier<RequestStatusFilter> {
  @override
  RequestStatusFilter build() {
    // Reset filter to All whenever the authenticated user changes.
    ref.watch(
      sessionControllerProvider.select(
        (s) => s is SessionAuthenticated ? s.user.id : null,
      ),
    );
    return RequestStatusFilter.all;
  }

  void select(RequestStatusFilter filter) {
    if (state != filter) {
      state = filter;
    }
  }
}

final selectedRequestStatusFilterProvider =
    NotifierProvider<SelectedRequestStatusFilterNotifier, RequestStatusFilter>(
      SelectedRequestStatusFilterNotifier.new,
    );

/// Active search, filter, and sort state for the requester home screen.
class RequesterListFiltersNotifier extends Notifier<RequestListFilters> {
  @override
  RequestListFilters build() {
    ref.watch(
      sessionControllerProvider.select(
        (s) => s is SessionAuthenticated ? s.user.id : null,
      ),
    );
    return const RequestListFilters();
  }

  void setSearch(String query) {
    final trimmed = query.trim();
    if (state.search != trimmed) {
      state = state.copyWith(search: trimmed);
    }
  }

  void applyFilters(RequestListFilters next) {
    if (state != next) {
      state = next;
    }
  }

  void clearFilters() {
    final cleared = RequestListFilters(search: state.search);
    if (state != cleared) {
      state = cleared;
    }
  }

  void clearAll() {
    if (state != const RequestListFilters()) {
      state = const RequestListFilters();
    }
  }
}

final requesterListFiltersProvider =
    NotifierProvider<RequesterListFiltersNotifier, RequestListFilters>(
      RequesterListFiltersNotifier.new,
    );

/// Riverpod [AsyncNotifier] managing first-page fetch, status filtering,
/// deduplicated `next`-URL pagination, and pull-to-refresh.
class RequestsListController extends AsyncNotifier<RequestsListState> {
  int _generation = 0;
  bool _loadMoreInFlight = false;

  @override
  Future<RequestsListState> build() async {
    _loadMoreInFlight = false;
    final generation = ++_generation;
    ref.onDispose(() {
      _generation++;
      _loadMoreInFlight = false;
    });

    // Scope cached list to the active authenticated user.
    ref.watch(
      sessionControllerProvider.select(
        (s) => s is SessionAuthenticated ? s.user.id : null,
      ),
    );
    final selectedFilter = ref.watch(selectedRequestStatusFilterProvider);
    final filters = ref.watch(requesterListFiltersProvider);
    final repository = ref.watch(requestsRepositoryProvider);

    final firstPage = await repository.list(
      status: selectedFilter.queryValue,
      search: filters.search,
      priority: filters.priority,
      categoryId: filters.categoryId,
      buildingId: filters.buildingId,
      overdueOnly: filters.overdueOnly,
      ordering: filters.ordering,
      page: 1,
    );
    if (generation != _generation) {
      // Superseded while awaiting; return clean snapshot for the new build to replace.
      return RequestsListState(
        items: _dedupeById(firstPage.results),
        totalCount: firstPage.count,
        nextUrl: firstPage.next,
        selectedFilter: selectedFilter,
        filters: filters,
      );
    }

    return RequestsListState(
      items: _dedupeById(firstPage.results),
      totalCount: firstPage.count,
      nextUrl: firstPage.next,
      selectedFilter: selectedFilter,
      filters: filters,
    );
  }

  void setSearch(String query) {
    ref.read(requesterListFiltersProvider.notifier).setSearch(query);
  }

  void applyFilters(RequestListFilters next) {
    ref.read(requesterListFiltersProvider.notifier).applyFilters(next);
  }

  void clearFilters() {
    ref.read(requesterListFiltersProvider.notifier).clearFilters();
  }

  /// Retries initial page-1 load from an [ErrorState].
  Future<void> retryInitialLoad() async {
    _loadMoreInFlight = false;
    final generation = ++_generation;
    final selectedFilter = ref.read(selectedRequestStatusFilterProvider);
    final filters = ref.read(requesterListFiltersProvider);
    state = const AsyncLoading<RequestsListState>();

    try {
      final firstPage = await ref
          .read(requestsRepositoryProvider)
          .list(
            status: selectedFilter.queryValue,
            search: filters.search,
            priority: filters.priority,
            categoryId: filters.categoryId,
            buildingId: filters.buildingId,
            overdueOnly: filters.overdueOnly,
            ordering: filters.ordering,
            page: 1,
          );
      if (generation != _generation) return;
      state = AsyncData<RequestsListState>(
        RequestsListState(
          items: _dedupeById(firstPage.results),
          totalCount: firstPage.count,
          nextUrl: firstPage.next,
          selectedFilter: selectedFilter,
          filters: filters,
        ),
      );
    } on Object catch (error, stackTrace) {
      if (generation != _generation) return;
      state = AsyncError<RequestsListState>(error, stackTrace);
    }
  }

  /// Pull-to-refresh: reloads page 1 for the active filter.
  ///
  /// Preserves already-loaded items with an inline error notice if refresh fails.
  Future<void> refresh() async {
    _loadMoreInFlight = false;
    final generation = ++_generation;
    final selectedFilter = ref.read(selectedRequestStatusFilterProvider);
    final filters = ref.read(requesterListFiltersProvider);
    final previousData = state.asData?.value;

    try {
      final firstPage = await ref
          .read(requestsRepositoryProvider)
          .list(
            status: selectedFilter.queryValue,
            search: filters.search,
            priority: filters.priority,
            categoryId: filters.categoryId,
            buildingId: filters.buildingId,
            overdueOnly: filters.overdueOnly,
            ordering: filters.ordering,
            page: 1,
          );
      if (generation != _generation) return;
      state = AsyncData<RequestsListState>(
        RequestsListState(
          items: _dedupeById(firstPage.results),
          totalCount: firstPage.count,
          nextUrl: firstPage.next,
          selectedFilter: selectedFilter,
          filters: filters,
        ),
      );
    } on Object catch (error, stackTrace) {
      if (generation != _generation) return;
      if (previousData != null && previousData.items.isNotEmpty) {
        state = AsyncData<RequestsListState>(
          previousData.copyWith(
            isLoadingMore: false,
            loadMoreErrorMessage: _messageFromError(error),
          ),
        );
      } else {
        state = AsyncError<RequestsListState>(error, stackTrace);
      }
    }
  }

  /// Appends the next page using the server's `next` URL.
  ///
  /// Ignores concurrent duplicate calls, stops when `next` is `null`,
  /// deduplicates by request `id`, and keeps loaded items visible on error.
  Future<void> loadMore() async {
    if (_loadMoreInFlight) {
      return;
    }

    final current = state.asData?.value;
    if (current == null || current.isLoadingMore || !current.hasMore) {
      return;
    }

    final nextUrl = current.nextUrl!;
    final generation = _generation;
    _loadMoreInFlight = true;

    state = AsyncData<RequestsListState>(
      current.copyWith(isLoadingMore: true, clearLoadMoreError: true),
    );

    try {
      final nextPage = await ref
          .read(requestsRepositoryProvider)
          .listFromUrl(nextUrl);
      if (generation != _generation) {
        return;
      }

      final seenIds = current.items.map((item) => item.id).toSet();
      final merged = <RequestSummary>[
        ...current.items,
        for (final item in nextPage.results)
          if (seenIds.add(item.id)) item,
      ];

      state = AsyncData<RequestsListState>(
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
      if (generation != _generation) {
        return;
      }
      state = AsyncData<RequestsListState>(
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

  static List<RequestSummary> _dedupeById(List<RequestSummary> input) {
    final seen = <int>{};
    return <RequestSummary>[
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

final requestsListControllerProvider =
    AsyncNotifierProvider<RequestsListController, RequestsListState>(
      RequestsListController.new,
      retry: (_, _) => null,
    );

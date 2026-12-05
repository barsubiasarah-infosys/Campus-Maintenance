import 'package:flutter/foundation.dart' show immutable;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/network/api_exception.dart';
import '../../../core/widgets/error_state.dart';
import '../../auth/application/session_controller.dart';
import '../../auth/application/session_state.dart';
import '../../requests/data/requests_repository.dart';
import '../../requests/domain/request_models.dart';

/// Three job tabs shown on the technician Jobs screen.
///
/// `GET /api/v1/requests/?status=...` supports comma-separated statuses, so
/// [TechnicianJobTab.done] queries `?status=completed,closed` as a single
/// server-paginated stream.
enum TechnicianJobTab {
  assigned(
    keySuffix: 'assigned',
    label: 'Assigned',
    statuses: <RequestStatus>[RequestStatus.assigned],
    emptyMessage: 'No assigned jobs right now',
  ),
  inProgress(
    keySuffix: 'in_progress',
    label: 'In progress',
    statuses: <RequestStatus>[RequestStatus.inProgress],
    emptyMessage: 'No jobs in progress',
  ),
  done(
    keySuffix: 'done',
    label: 'Done',
    statuses: <RequestStatus>[
      RequestStatus.completed,
      RequestStatus.closed,
    ],
    emptyMessage: 'No completed jobs yet',
  );

  const TechnicianJobTab({
    required this.keySuffix,
    required this.label,
    required this.statuses,
    required this.emptyMessage,
  });

  final String keySuffix;
  final String label;
  final List<RequestStatus> statuses;
  final String emptyMessage;
}

/// Paginated state for the technician Jobs screen across `Assigned`,
/// `In progress`, and `Done` (`completed,closed`) server-paginated tabs.
@immutable
class TechnicianJobsState {
  TechnicianJobsState({
    required List<RequestSummary> items,
    required this.totalCount,
    required this.selectedTab,
    this.filters = const RequestListFilters(),
    this.nextUrl,
    this.isLoadingMore = false,
    this.loadMoreErrorMessage,
  }) : items = List<RequestSummary>.unmodifiable(items);

  final List<RequestSummary> items;
  final int totalCount;
  final TechnicianJobTab selectedTab;
  final RequestListFilters filters;
  final String? nextUrl;
  final bool isLoadingMore;
  final String? loadMoreErrorMessage;

  bool get hasMore => nextUrl != null && nextUrl!.trim().isNotEmpty;

  int get activeFilterCount => filters.activeFilterCount;

  TechnicianJobsState copyWith({
    List<RequestSummary>? items,
    int? totalCount,
    TechnicianJobTab? selectedTab,
    RequestListFilters? filters,
    String? nextUrl,
    bool replaceNextUrl = false,
    bool? isLoadingMore,
    String? loadMoreErrorMessage,
    bool clearLoadMoreError = false,
  }) {
    return TechnicianJobsState(
      items: items ?? this.items,
      totalCount: totalCount ?? this.totalCount,
      selectedTab: selectedTab ?? this.selectedTab,
      filters: filters ?? this.filters,
      nextUrl: replaceNextUrl ? nextUrl : (nextUrl ?? this.nextUrl),
      isLoadingMore: isLoadingMore ?? this.isLoadingMore,
      loadMoreErrorMessage: clearLoadMoreError
          ? null
          : (loadMoreErrorMessage ?? this.loadMoreErrorMessage),
    );
  }
}

/// Active tab notifier for the technician Jobs screen, scoped to the current user.
class SelectedTechnicianJobTabNotifier extends Notifier<TechnicianJobTab> {
  @override
  TechnicianJobTab build() {
    ref.watch(
      sessionControllerProvider.select(
        (s) => s is SessionAuthenticated ? s.user.id : null,
      ),
    );
    return TechnicianJobTab.assigned;
  }

  void select(TechnicianJobTab tab) {
    if (state != tab) {
      state = tab;
    }
  }
}

final selectedTechnicianJobTabProvider =
    NotifierProvider<SelectedTechnicianJobTabNotifier, TechnicianJobTab>(
      SelectedTechnicianJobTabNotifier.new,
    );

/// Active search, filter, and sort state for the technician Jobs screen.
class TechnicianListFiltersNotifier extends Notifier<RequestListFilters> {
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

final technicianListFiltersProvider =
    NotifierProvider<TechnicianListFiltersNotifier, RequestListFilters>(
      TechnicianListFiltersNotifier.new,
    );

/// Injectable clock for relative age labels on technician job cards.
final technicianNowProvider = Provider<DateTime Function()>((ref) {
  return DateTime.now;
});

/// Riverpod [AsyncNotifier] managing the technician Jobs tabs (`Assigned`,
/// `In progress`, and `Done` via `?status=completed,closed`).
class TechnicianJobsController extends AsyncNotifier<TechnicianJobsState> {
  int _generation = 0;
  bool _loadMoreInFlight = false;

  @override
  Future<TechnicianJobsState> build() async {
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
    final selectedTab = ref.watch(selectedTechnicianJobTabProvider);
    final filters = ref.watch(technicianListFiltersProvider);
    final repository = ref.watch(requestsRepositoryProvider);

    return _fetchInitialTabState(
      repository: repository,
      selectedTab: selectedTab,
      filters: filters,
      generation: generation,
    );
  }

  void setSearch(String query) {
    ref.read(technicianListFiltersProvider.notifier).setSearch(query);
  }

  void applyFilters(RequestListFilters next) {
    ref.read(technicianListFiltersProvider.notifier).applyFilters(next);
  }

  void clearFilters() {
    ref.read(technicianListFiltersProvider.notifier).clearFilters();
  }

  /// Retries initial load from an [ErrorState].
  Future<void> retryInitialLoad() async {
    _loadMoreInFlight = false;
    final generation = ++_generation;
    final selectedTab = ref.read(selectedTechnicianJobTabProvider);
    final filters = ref.read(technicianListFiltersProvider);
    state = const AsyncLoading<TechnicianJobsState>();

    try {
      final loaded = await _fetchInitialTabState(
        repository: ref.read(requestsRepositoryProvider),
        selectedTab: selectedTab,
        filters: filters,
        generation: generation,
      );
      if (generation != _generation) return;
      state = AsyncData<TechnicianJobsState>(loaded);
    } on Object catch (error, stackTrace) {
      if (generation != _generation) return;
      state = AsyncError<TechnicianJobsState>(error, stackTrace);
    }
  }

  /// Pull-to-refresh: reloads page 1 for the active tab.
  Future<void> refresh() async {
    _loadMoreInFlight = false;
    final generation = ++_generation;
    final selectedTab = ref.read(selectedTechnicianJobTabProvider);
    final filters = ref.read(technicianListFiltersProvider);
    final previousData = state.asData?.value;

    try {
      final loaded = await _fetchInitialTabState(
        repository: ref.read(requestsRepositoryProvider),
        selectedTab: selectedTab,
        filters: filters,
        generation: generation,
      );
      if (generation != _generation) return;
      state = AsyncData<TechnicianJobsState>(loaded);
    } on Object catch (error, stackTrace) {
      if (generation != _generation) return;
      if (previousData != null && previousData.items.isNotEmpty) {
        state = AsyncData<TechnicianJobsState>(
          previousData.copyWith(
            isLoadingMore: false,
            loadMoreErrorMessage: _messageFromError(error),
          ),
        );
      } else {
        state = AsyncError<TechnicianJobsState>(error, stackTrace);
      }
    }
  }

  /// Loads the next page for the active tab using the server-provided `next` URL.
  Future<void> loadMore() async {
    if (_loadMoreInFlight) {
      return;
    }

    final current = state.asData?.value;
    if (current == null || current.isLoadingMore || !current.hasMore) {
      return;
    }

    final generation = _generation;
    _loadMoreInFlight = true;
    state = AsyncData<TechnicianJobsState>(
      current.copyWith(isLoadingMore: true, clearLoadMoreError: true),
    );

    try {
      final nextPage = await ref
          .read(requestsRepositoryProvider)
          .listFromUrl(current.nextUrl!);
      if (generation != _generation) return;

      final merged = _dedupePreserveOrder(<RequestSummary>[
        ...current.items,
        ...nextPage.results,
      ]);
      state = AsyncData<TechnicianJobsState>(
        current.copyWith(
          items: merged,
          totalCount: nextPage.count,
          nextUrl: _normalizeUrl(nextPage.next),
          replaceNextUrl: true,
          isLoadingMore: false,
          clearLoadMoreError: true,
        ),
      );
    } on Object catch (error) {
      if (generation != _generation) return;
      state = AsyncData<TechnicianJobsState>(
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

  Future<TechnicianJobsState> _fetchInitialTabState({
    required RequestsRepository repository,
    required TechnicianJobTab selectedTab,
    required RequestListFilters filters,
    required int generation,
  }) async {
    final firstPage = await repository.list(
      statuses: selectedTab.statuses,
      search: filters.search,
      priority: filters.priority,
      categoryId: filters.categoryId,
      buildingId: filters.buildingId,
      overdueOnly: filters.overdueOnly,
      ordering: filters.ordering,
      page: 1,
    );
    return TechnicianJobsState(
      items: _dedupePreserveOrder(firstPage.results),
      totalCount: firstPage.count,
      selectedTab: selectedTab,
      filters: filters,
      nextUrl: _normalizeUrl(firstPage.next),
    );
  }

  static String? _normalizeUrl(String? rawUrl) {
    final trimmed = rawUrl?.trim();
    if (trimmed == null || trimmed.isEmpty) {
      return null;
    }
    return trimmed;
  }

  static List<RequestSummary> _dedupePreserveOrder(
    Iterable<RequestSummary> input,
  ) {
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

final technicianJobsControllerProvider =
    AsyncNotifierProvider<TechnicianJobsController, TechnicianJobsState>(
      TechnicianJobsController.new,
      retry: (_, _) => null,
    );

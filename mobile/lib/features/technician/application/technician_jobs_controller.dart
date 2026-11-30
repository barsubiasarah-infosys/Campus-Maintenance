import 'package:flutter/foundation.dart' show immutable;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/network/api_exception.dart';
import '../../../core/network/paged_response.dart';
import '../../../core/widgets/error_state.dart';
import '../../auth/application/session_controller.dart';
import '../../auth/application/session_state.dart';
import '../../requests/data/requests_repository.dart';
import '../../requests/domain/request_models.dart';

/// Three job tabs shown on the technician Jobs screen.
///
/// `GET /api/v1/requests/?status=...` in `docs/api/openapi.yaml` accepts only
/// a single status enum, so [TechnicianJobTab.done] merges `completed` and
/// `closed` streams by `createdAt` descending.
enum TechnicianJobTab {
  assigned(
    keySuffix: 'assigned',
    label: 'Assigned',
    singleStatusQuery: 'assigned',
    emptyMessage: 'No assigned jobs right now',
  ),
  inProgress(
    keySuffix: 'in_progress',
    label: 'In progress',
    singleStatusQuery: 'in_progress',
    emptyMessage: 'No jobs in progress',
  ),
  done(
    keySuffix: 'done',
    label: 'Done',
    singleStatusQuery: null,
    emptyMessage: 'No completed jobs yet',
  );

  const TechnicianJobTab({
    required this.keySuffix,
    required this.label,
    required this.singleStatusQuery,
    required this.emptyMessage,
  });

  final String keySuffix;
  final String label;
  final String? singleStatusQuery;
  final String emptyMessage;
}

/// Deduplicates [input] by `id` and sorts strictly by `createdAt` descending
/// (with `id` descending as a deterministic tie-breaker).
List<RequestSummary> mergeRequestsByCreatedAtDesc(
  Iterable<RequestSummary> input,
) {
  final byId = <int, RequestSummary>{};
  for (final item in input) {
    byId.putIfAbsent(item.id, () => item);
  }
  final merged = byId.values.toList(growable: false);
  merged.sort((a, b) {
    final createdCompare = b.createdAt.compareTo(a.createdAt);
    if (createdCompare != 0) {
      return createdCompare;
    }
    return b.id.compareTo(a.id);
  });
  return List<RequestSummary>.unmodifiable(merged);
}

/// Paginated state for the technician Jobs screen across single-status tabs
/// (`assigned`, `in_progress`) and the merged `Done` tab (`completed` + `closed`).
@immutable
class TechnicianJobsState {
  TechnicianJobsState({
    required List<RequestSummary> items,
    required this.totalCount,
    required this.selectedTab,
    this.nextUrl,
    List<RequestSummary> completedItems = const <RequestSummary>[],
    List<RequestSummary> closedItems = const <RequestSummary>[],
    this.completedNextUrl,
    this.closedNextUrl,
    this.completedCount = 0,
    this.closedCount = 0,
    this.isLoadingMore = false,
    this.loadMoreErrorMessage,
  }) : items = List<RequestSummary>.unmodifiable(items),
       completedItems = List<RequestSummary>.unmodifiable(completedItems),
       closedItems = List<RequestSummary>.unmodifiable(closedItems);

  final List<RequestSummary> items;
  final int totalCount;
  final TechnicianJobTab selectedTab;

  /// Single-stream `next` URL used by `assigned` and `in_progress` tabs.
  final String? nextUrl;

  /// Per-stream buffers and `next` URLs used by the merged `Done` tab.
  final List<RequestSummary> completedItems;
  final List<RequestSummary> closedItems;
  final String? completedNextUrl;
  final String? closedNextUrl;
  final int completedCount;
  final int closedCount;

  final bool isLoadingMore;
  final String? loadMoreErrorMessage;

  bool get hasMore {
    if (selectedTab == TechnicianJobTab.done) {
      return _hasUrl(completedNextUrl) || _hasUrl(closedNextUrl);
    }
    return _hasUrl(nextUrl);
  }

  static bool _hasUrl(String? value) =>
      value != null && value.trim().isNotEmpty;

  TechnicianJobsState copyWith({
    List<RequestSummary>? items,
    int? totalCount,
    TechnicianJobTab? selectedTab,
    String? nextUrl,
    bool replaceNextUrl = false,
    List<RequestSummary>? completedItems,
    List<RequestSummary>? closedItems,
    String? completedNextUrl,
    bool replaceCompletedNextUrl = false,
    String? closedNextUrl,
    bool replaceClosedNextUrl = false,
    int? completedCount,
    int? closedCount,
    bool? isLoadingMore,
    String? loadMoreErrorMessage,
    bool clearLoadMoreError = false,
  }) {
    return TechnicianJobsState(
      items: items ?? this.items,
      totalCount: totalCount ?? this.totalCount,
      selectedTab: selectedTab ?? this.selectedTab,
      nextUrl: replaceNextUrl ? nextUrl : (nextUrl ?? this.nextUrl),
      completedItems: completedItems ?? this.completedItems,
      closedItems: closedItems ?? this.closedItems,
      completedNextUrl: replaceCompletedNextUrl
          ? completedNextUrl
          : (completedNextUrl ?? this.completedNextUrl),
      closedNextUrl: replaceClosedNextUrl
          ? closedNextUrl
          : (closedNextUrl ?? this.closedNextUrl),
      completedCount: completedCount ?? this.completedCount,
      closedCount: closedCount ?? this.closedCount,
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

/// Injectable clock for relative age labels on technician job cards.
final technicianNowProvider = Provider<DateTime Function()>((ref) {
  return DateTime.now;
});

/// Riverpod [AsyncNotifier] managing the technician Jobs tabs (`Assigned`,
/// `In progress`, and the merged `Done` pager over `completed` + `closed`).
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
    final repository = ref.watch(requestsRepositoryProvider);

    return _fetchInitialTabState(
      repository: repository,
      selectedTab: selectedTab,
      generation: generation,
    );
  }

  /// Switches to [tab] and awaits the fresh load when changing tabs.
  Future<void> setTab(TechnicianJobTab tab) async {
    final currentTab = ref.read(selectedTechnicianJobTabProvider);
    if (currentTab == tab) {
      return;
    }
    ref.read(selectedTechnicianJobTabProvider.notifier).select(tab);
    await future;
  }

  /// Retries initial load from an [ErrorState].
  Future<void> retryInitialLoad() async {
    _loadMoreInFlight = false;
    final generation = ++_generation;
    final selectedTab = ref.read(selectedTechnicianJobTabProvider);
    state = const AsyncLoading<TechnicianJobsState>();

    try {
      final loaded = await _fetchInitialTabState(
        repository: ref.read(requestsRepositoryProvider),
        selectedTab: selectedTab,
        generation: generation,
      );
      if (generation != _generation) return;
      state = AsyncData<TechnicianJobsState>(loaded);
    } on Object catch (error, stackTrace) {
      if (generation != _generation) return;
      state = AsyncError<TechnicianJobsState>(error, stackTrace);
    }
  }

  /// Pull-to-refresh: reloads page 1 for the active tab (or page 1 of both
  /// `completed` and `closed` when on `Done`).
  Future<void> refresh() async {
    _loadMoreInFlight = false;
    final generation = ++_generation;
    final selectedTab = ref.read(selectedTechnicianJobTabProvider);
    final previousData = state.asData?.value;

    try {
      final loaded = await _fetchInitialTabState(
        repository: ref.read(requestsRepositoryProvider),
        selectedTab: selectedTab,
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

  /// Loads the next page for the active tab.
  ///
  /// On `Done`, advances whichever of `completed` and/or `closed` still has a
  /// non-null `next` URL and merges all loaded items by `createdAt` descending.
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
      final repository = ref.read(requestsRepositoryProvider);
      if (current.selectedTab == TechnicianJobTab.done) {
        await _loadMoreDone(
          repository: repository,
          current: current,
          generation: generation,
        );
      } else {
        await _loadMoreSingleStatus(
          repository: repository,
          current: current,
          generation: generation,
        );
      }
    } finally {
      if (generation == _generation) {
        _loadMoreInFlight = false;
      }
    }
  }

  Future<TechnicianJobsState> _fetchInitialTabState({
    required RequestsRepository repository,
    required TechnicianJobTab selectedTab,
    required int generation,
  }) async {
    if (selectedTab == TechnicianJobTab.done) {
      final pages = await Future.wait<PagedResponse<RequestSummary>>(
        <Future<PagedResponse<RequestSummary>>>[
          repository.list(status: 'completed', page: 1),
          repository.list(status: 'closed', page: 1),
        ],
      );
      final completedPage = pages[0];
      final closedPage = pages[1];
      final completedItems = _dedupePreserveOrder(completedPage.results);
      final closedItems = _dedupePreserveOrder(closedPage.results);
      final merged = mergeRequestsByCreatedAtDesc(<RequestSummary>[
        ...completedItems,
        ...closedItems,
      ]);

      return TechnicianJobsState(
        items: merged,
        totalCount: completedPage.count + closedPage.count,
        selectedTab: selectedTab,
        completedItems: completedItems,
        closedItems: closedItems,
        completedNextUrl: _normalizeUrl(completedPage.next),
        closedNextUrl: _normalizeUrl(closedPage.next),
        completedCount: completedPage.count,
        closedCount: closedPage.count,
      );
    }

    final firstPage = await repository.list(
      status: selectedTab.singleStatusQuery,
      page: 1,
    );
    return TechnicianJobsState(
      items: _dedupePreserveOrder(firstPage.results),
      totalCount: firstPage.count,
      selectedTab: selectedTab,
      nextUrl: _normalizeUrl(firstPage.next),
    );
  }

  Future<void> _loadMoreSingleStatus({
    required RequestsRepository repository,
    required TechnicianJobsState current,
    required int generation,
  }) async {
    try {
      final nextPage = await repository.listFromUrl(current.nextUrl!);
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
    }
  }

  Future<void> _loadMoreDone({
    required RequestsRepository repository,
    required TechnicianJobsState current,
    required int generation,
  }) async {
    var updatedCompleted = current.completedItems;
    var updatedClosed = current.closedItems;
    var updatedCompletedNext = current.completedNextUrl;
    var updatedClosedNext = current.closedNextUrl;
    var updatedCompletedCount = current.completedCount;
    var updatedClosedCount = current.closedCount;
    Object? firstError;

    final fetchCompleted =
        updatedCompletedNext != null && updatedCompletedNext.isNotEmpty
        ? repository
              .listFromUrl(updatedCompletedNext)
              .then<Object?>((page) => page, onError: (Object error) => error)
        : null;
    final fetchClosed =
        updatedClosedNext != null && updatedClosedNext.isNotEmpty
        ? repository
              .listFromUrl(updatedClosedNext)
              .then<Object?>((page) => page, onError: (Object error) => error)
        : null;

    if (fetchCompleted != null) {
      final result = await fetchCompleted;
      if (result is PagedResponse<RequestSummary>) {
        updatedCompleted = _dedupePreserveOrder(<RequestSummary>[
          ...updatedCompleted,
          ...result.results,
        ]);
        updatedCompletedNext = _normalizeUrl(result.next);
        updatedCompletedCount = result.count;
      } else if (result != null) {
        firstError ??= result;
      }
    }

    if (fetchClosed != null) {
      final result = await fetchClosed;
      if (result is PagedResponse<RequestSummary>) {
        updatedClosed = _dedupePreserveOrder(<RequestSummary>[
          ...updatedClosed,
          ...result.results,
        ]);
        updatedClosedNext = _normalizeUrl(result.next);
        updatedClosedCount = result.count;
      } else if (result != null) {
        firstError ??= result;
      }
    }

    if (generation != _generation) {
      return;
    }

    final merged = mergeRequestsByCreatedAtDesc(<RequestSummary>[
      ...updatedCompleted,
      ...updatedClosed,
    ]);

    state = AsyncData<TechnicianJobsState>(
      current.copyWith(
        items: merged,
        totalCount: updatedCompletedCount + updatedClosedCount,
        completedItems: updatedCompleted,
        closedItems: updatedClosed,
        completedNextUrl: updatedCompletedNext,
        replaceCompletedNextUrl: true,
        closedNextUrl: updatedClosedNext,
        replaceClosedNextUrl: true,
        completedCount: updatedCompletedCount,
        closedCount: updatedClosedCount,
        isLoadingMore: false,
        loadMoreErrorMessage: firstError == null
            ? null
            : _messageFromError(firstError),
        clearLoadMoreError: firstError == null,
      ),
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

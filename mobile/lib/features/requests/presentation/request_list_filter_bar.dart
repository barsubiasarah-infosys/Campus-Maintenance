import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/theme/app_tokens.dart';
import '../../../core/widgets/primary_button.dart';
import '../data/lookups_repository.dart';
import '../domain/request_models.dart';

/// Cached active categories for the Filter & Sort bottom sheet.
final filterCategoriesProvider = FutureProvider<List<Category>>((ref) async {
  try {
    return await ref.watch(lookupsRepositoryProvider).listCategories();
  } on Object {
    return const <Category>[];
  }
});

/// Cached active buildings for the Filter & Sort bottom sheet.
final filterBuildingsProvider = FutureProvider<List<Building>>((ref) async {
  try {
    return await ref.watch(lookupsRepositoryProvider).listBuildings();
  } on Object {
    return const <Building>[];
  }
});

/// Ordering options supported by `GET /api/v1/requests/?ordering=...`.
enum RequestSortOption {
  newest(label: 'Newest', wireValue: '-created_at'),
  oldest(label: 'Oldest', wireValue: 'created_at'),
  highestPriority(label: 'Highest priority', wireValue: '-priority'),
  slaDueSoonest(label: 'SLA due soonest', wireValue: 'sla_due_at');

  const RequestSortOption({required this.label, required this.wireValue});

  final String label;
  final String wireValue;
}

/// Shared 350ms debounced Search input + Filter & Sort button with active count badge.
class RequestSearchAndFilterBar extends StatefulWidget {
  const RequestSearchAndFilterBar({
    super.key,
    required this.filters,
    required this.onSearchChanged,
    required this.onApplyFilters,
    this.searchKeyPrefix = 'request',
    this.debounceDuration = const Duration(milliseconds: 350),
  });

  final RequestListFilters filters;
  final ValueChanged<String> onSearchChanged;
  final ValueChanged<RequestListFilters> onApplyFilters;
  final String searchKeyPrefix;
  final Duration debounceDuration;

  @override
  State<RequestSearchAndFilterBar> createState() =>
      _RequestSearchAndFilterBarState();
}

class _RequestSearchAndFilterBarState extends State<RequestSearchAndFilterBar> {
  late final TextEditingController _controller;
  Timer? _debounceTimer;

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(text: widget.filters.search);
  }

  @override
  void didUpdateWidget(covariant RequestSearchAndFilterBar oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.filters.search != oldWidget.filters.search &&
        widget.filters.search != _controller.text.trim()) {
      _controller.text = widget.filters.search;
    }
  }

  @override
  void dispose() {
    _debounceTimer?.cancel();
    _controller.dispose();
    super.dispose();
  }

  void _onChanged(String value) {
    setState(() {});
    _debounceTimer?.cancel();
    _debounceTimer = Timer(widget.debounceDuration, () {
      if (!mounted) return;
      widget.onSearchChanged(value.trim());
    });
  }

  void _clearSearch() {
    _debounceTimer?.cancel();
    _controller.clear();
    setState(() {});
    widget.onSearchChanged('');
  }

  Future<void> _openFilterSheet() async {
    final result = await showRequestFilterBottomSheet(
      context,
      initialFilters: widget.filters,
    );
    if (result != null && mounted) {
      widget.onApplyFilters(result);
    }
  }

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final textTheme = Theme.of(context).textTheme;
    final activeCount = widget.filters.activeFilterCount;
    final hasText = _controller.text.isNotEmpty;

    return Container(
      color: tokens.surface,
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.s16,
        AppSpacing.s8,
        AppSpacing.s16,
        AppSpacing.s4,
      ),
      child: Row(
        children: <Widget>[
          Expanded(
            child: TextField(
              key: Key('${widget.searchKeyPrefix}_search_field'),
              controller: _controller,
              textInputAction: TextInputAction.search,
              onChanged: _onChanged,
              onSubmitted: (val) {
                _debounceTimer?.cancel();
                widget.onSearchChanged(val.trim());
              },
              decoration: InputDecoration(
                hintText: 'Search ref, title, description...',
                isDense: true,
                prefixIcon: Icon(
                  Icons.search_rounded,
                  size: AppSpacing.s20,
                  color: tokens.muted,
                ),
                suffixIcon: hasText
                    ? IconButton(
                        key: Key('${widget.searchKeyPrefix}_search_clear'),
                        tooltip: 'Clear search',
                        onPressed: _clearSearch,
                        icon: Icon(
                          Icons.close_rounded,
                          size: AppSpacing.s20,
                          color: tokens.muted,
                        ),
                      )
                    : null,
                contentPadding: const EdgeInsets.symmetric(
                  horizontal: AppSpacing.s12,
                  vertical: AppSpacing.s12,
                ),
                filled: true,
                fillColor: tokens.background,
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(AppRadii.control),
                  borderSide: BorderSide(
                    color: tokens.border,
                    width: AppSpacing.hairline,
                  ),
                ),
                enabledBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(AppRadii.control),
                  borderSide: BorderSide(
                    color: tokens.border,
                    width: AppSpacing.hairline,
                  ),
                ),
                focusedBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(AppRadii.control),
                  borderSide: BorderSide(color: tokens.accent, width: 1.5),
                ),
              ),
            ),
          ),
          const SizedBox(width: AppSpacing.s8),
          Semantics(
            button: true,
            label: activeCount > 0
                ? 'Filter and sort, $activeCount active'
                : 'Filter and sort',
            child: Material(
              color: activeCount > 0 ? tokens.accentSoft : tokens.surface,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(AppRadii.control),
                side: BorderSide(
                  color: activeCount > 0 ? tokens.accent : tokens.border,
                  width: AppSpacing.hairline,
                ),
              ),
              clipBehavior: Clip.antiAlias,
              child: InkWell(
                key: Key('${widget.searchKeyPrefix}_filter_button'),
                onTap: _openFilterSheet,
                child: ConstrainedBox(
                  constraints: const BoxConstraints(
                    minWidth: AppSpacing.minTouchTarget,
                    minHeight: AppSpacing.minTouchTarget,
                  ),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: AppSpacing.s12,
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: <Widget>[
                        Icon(
                          Icons.tune_rounded,
                          size: AppSpacing.s20,
                          color: activeCount > 0 ? tokens.accent : tokens.text,
                        ),
                        if (activeCount > 0) ...<Widget>[
                          const SizedBox(width: AppSpacing.s4),
                          Container(
                            key: Key(
                              '${widget.searchKeyPrefix}_filter_count_badge',
                            ),
                            padding: const EdgeInsets.symmetric(
                              horizontal: AppSpacing.s8,
                              vertical: 2,
                            ),
                            decoration: BoxDecoration(
                              color: tokens.accent,
                              borderRadius: BorderRadius.circular(
                                AppRadii.chip,
                              ),
                            ),
                            child: Text(
                              '$activeCount',
                              style: textTheme.labelSmall?.copyWith(
                                color: tokens.surface,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Opens the responsive Filter & Sort bottom sheet populated from cached lookups.
Future<RequestListFilters?> showRequestFilterBottomSheet(
  BuildContext context, {
  required RequestListFilters initialFilters,
}) {
  return showModalBottomSheet<RequestListFilters>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (sheetContext) {
      return _RequestFilterBottomSheet(initialFilters: initialFilters);
    },
  );
}

class _RequestFilterBottomSheet extends ConsumerStatefulWidget {
  const _RequestFilterBottomSheet({required this.initialFilters});

  final RequestListFilters initialFilters;

  @override
  ConsumerState<_RequestFilterBottomSheet> createState() =>
      _RequestFilterBottomSheetState();
}

class _RequestFilterBottomSheetState
    extends ConsumerState<_RequestFilterBottomSheet> {
  String? _priority;
  int? _categoryId;
  int? _buildingId;
  late bool _overdueOnly;
  late String _ordering;

  @override
  void initState() {
    super.initState();
    _priority = widget.initialFilters.priority;
    _categoryId = widget.initialFilters.categoryId;
    _buildingId = widget.initialFilters.buildingId;
    _overdueOnly = widget.initialFilters.overdueOnly;
    _ordering = widget.initialFilters.ordering;
  }

  void _reset() {
    setState(() {
      _priority = null;
      _categoryId = null;
      _buildingId = null;
      _overdueOnly = false;
      _ordering = RequestListFilters.defaultOrdering;
    });
  }

  void _apply() {
    Navigator.of(context).pop(
      RequestListFilters(
        search: widget.initialFilters.search,
        priority: _priority,
        categoryId: _categoryId,
        buildingId: _buildingId,
        overdueOnly: _overdueOnly,
        ordering: _ordering,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final textTheme = Theme.of(context).textTheme;
    final categoriesAsync = ref.watch(filterCategoriesProvider);
    final buildingsAsync = ref.watch(filterBuildingsProvider);
    final categories = categoriesAsync.asData?.value ?? const <Category>[];
    final buildings = buildingsAsync.asData?.value ?? const <Building>[];

    final validCategoryId = categories.any((c) => c.id == _categoryId)
        ? _categoryId
        : null;
    final validBuildingId = buildings.any((b) => b.id == _buildingId)
        ? _buildingId
        : null;

    return Padding(
      padding: EdgeInsets.only(
        bottom: MediaQuery.viewInsetsOf(context).bottom,
      ),
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * 0.85,
        ),
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(AppSpacing.s16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Row(
                children: <Widget>[
                  Expanded(
                    child: Text(
                      'Filter & Sort',
                      style: textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  TextButton(
                    key: const Key('filter_sheet_reset_button'),
                    onPressed: _reset,
                    child: const Text('Reset'),
                  ),
                ],
              ),
              const SizedBox(height: AppSpacing.s12),
              Text('Priority', style: textTheme.labelLarge),
              const SizedBox(height: AppSpacing.s8),
              Wrap(
                spacing: AppSpacing.s8,
                runSpacing: AppSpacing.s8,
                children: <Widget>[
                  ChoiceChip(
                    key: const Key('filter_priority_all'),
                    label: const Text('All'),
                    selected: _priority == null,
                    onSelected: (_) => setState(() => _priority = null),
                  ),
                  for (final opt in RequestPriorityOption.values)
                    ChoiceChip(
                      key: Key('filter_priority_${opt.wireValue}'),
                      label: Text(opt.label),
                      selected: _priority == opt.wireValue,
                      onSelected: (_) => setState(
                        () => _priority = _priority == opt.wireValue
                            ? null
                            : opt.wireValue,
                      ),
                    ),
                ],
              ),
              if (categories.isNotEmpty) ...<Widget>[
                const SizedBox(height: AppSpacing.s16),
                Text('Category', style: textTheme.labelLarge),
                const SizedBox(height: AppSpacing.s8),
                DropdownButtonFormField<int?>(
                  key: const Key('filter_category_dropdown'),
                  initialValue: validCategoryId,
                  isExpanded: true,
                  decoration: InputDecoration(
                    isDense: true,
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(AppRadii.control),
                    ),
                  ),
                  items: <DropdownMenuItem<int?>>[
                    const DropdownMenuItem<int?>(
                      value: null,
                      child: Text('All categories'),
                    ),
                    for (final cat in categories)
                      DropdownMenuItem<int?>(
                        value: cat.id,
                        child: Text(
                          cat.name,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                  ],
                  onChanged: (val) => setState(() => _categoryId = val),
                ),
              ],
              if (buildings.isNotEmpty) ...<Widget>[
                const SizedBox(height: AppSpacing.s16),
                Text('Building', style: textTheme.labelLarge),
                const SizedBox(height: AppSpacing.s8),
                DropdownButtonFormField<int?>(
                  key: const Key('filter_building_dropdown'),
                  initialValue: validBuildingId,
                  isExpanded: true,
                  decoration: InputDecoration(
                    isDense: true,
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(AppRadii.control),
                    ),
                  ),
                  items: <DropdownMenuItem<int?>>[
                    const DropdownMenuItem<int?>(
                      value: null,
                      child: Text('All buildings'),
                    ),
                    for (final bldg in buildings)
                      DropdownMenuItem<int?>(
                        value: bldg.id,
                        child: Text(
                          '${bldg.name} (${bldg.code})',
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                  ],
                  onChanged: (val) => setState(() => _buildingId = val),
                ),
              ],
              const SizedBox(height: AppSpacing.s12),
              SwitchListTile(
                key: const Key('filter_overdue_switch'),
                contentPadding: EdgeInsets.zero,
                title: Text('Overdue only', style: textTheme.bodyMedium),
                subtitle: Text(
                  'Show open requests past their SLA target',
                  style: textTheme.bodySmall?.copyWith(color: tokens.muted),
                ),
                value: _overdueOnly,
                onChanged: (val) => setState(() => _overdueOnly = val),
              ),
              const SizedBox(height: AppSpacing.s12),
              Text('Sort by', style: textTheme.labelLarge),
              const SizedBox(height: AppSpacing.s8),
              Wrap(
                spacing: AppSpacing.s8,
                runSpacing: AppSpacing.s8,
                children: <Widget>[
                  for (final sort in RequestSortOption.values)
                    ChoiceChip(
                      key: Key('filter_sort_${sort.wireValue}'),
                      label: Text(sort.label),
                      selected: _ordering == sort.wireValue,
                      onSelected: (_) =>
                          setState(() => _ordering = sort.wireValue),
                    ),
                ],
              ),
              const SizedBox(height: AppSpacing.s24),
              PrimaryButton(
                key: const Key('filter_sheet_apply_button'),
                label: 'Apply filters',
                onPressed: _apply,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/theme/app_tokens.dart';
import '../../../core/widgets/empty_state.dart';
import '../../../core/widgets/error_state.dart';
import '../../../core/widgets/offline_banner.dart';
import '../../../core/widgets/primary_button.dart';
import '../../../core/widgets/skeleton_list.dart';
import '../application/edit_request_controller.dart';
import '../application/requester_action_errors.dart';
import '../domain/request_models.dart';
import 'request_form_widgets.dart';

/// Edit screen for a `submitted` maintenance request (`PATCH /api/v1/requests/{id}/`),
/// reusing [RequestCoreFormFields] prefilled with [initialDetail].
class EditRequestScreen extends ConsumerStatefulWidget {
  const EditRequestScreen({super.key, required this.initialDetail});

  final RequestDetail initialDetail;

  @override
  ConsumerState<EditRequestScreen> createState() => _EditRequestScreenState();
}

class _EditRequestScreenState extends ConsumerState<EditRequestScreen> {
  late final TextEditingController _titleController = TextEditingController(
    text: widget.initialDetail.title,
  );
  late final TextEditingController _descriptionController =
      TextEditingController(text: widget.initialDetail.description);

  @override
  void dispose() {
    _titleController.dispose();
    _descriptionController.dispose();
    super.dispose();
  }

  Future<void> _handleSave() async {
    FocusScope.of(context).unfocus();
    final provider = editRequestControllerProvider(widget.initialDetail);
    final outcome = await ref
        .read(provider.notifier)
        .submit(
          title: _titleController.text,
          description: _descriptionController.text,
        );

    if (!mounted) return;
    if (outcome.succeeded) {
      Navigator.of(context).maybePop(true);
      return;
    }

    if (outcome.stateChangedError) {
      final message =
          outcome.errorMessage ??
          'This request can no longer be edited because its status changed.';
      ScaffoldMessenger.maybeOf(context)
          ?.showSnackBar(SnackBar(content: Text(message)));
      Navigator.of(context).maybePop(false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final provider = editRequestControllerProvider(widget.initialDetail);
    final formAsync = ref.watch(provider);
    final tokens = context.tokens;

    return Scaffold(
      appBar: AppBar(
        title: Text('Edit ${widget.initialDetail.referenceNo}'),
        bottom: const PreferredSize(
          preferredSize: Size.fromHeight(AppSpacing.hairline),
          child: Divider(height: AppSpacing.hairline),
        ),
      ),
      body: SafeArea(
        child: Column(
          children: <Widget>[
            const OfflineBanner(),
            Expanded(
              child: formAsync.when(
                loading: () => const SkeletonList(itemCount: 4, itemHeight: 96),
                error: (error, _) => ErrorState(
                  message: mapRequesterActionError(error),
                  onRetry: () {
                    ref.read(provider.notifier).retryInitialLoad();
                  },
                ),
                data: (formState) {
                  if (formState.categories.isEmpty ||
                      formState.buildings.isEmpty) {
                    return const EmptyState(
                      icon: Icons.domain_disabled_rounded,
                      message: 'Categories or buildings are not available right now.',
                    );
                  }

                  final notifier = ref.read(provider.notifier);
                  final enabled = !formState.isSubmitting;

                  return SingleChildScrollView(
                    keyboardDismissBehavior:
                        ScrollViewKeyboardDismissBehavior.onDrag,
                    padding: const EdgeInsets.all(AppSpacing.s16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        if (formState.bannerErrorMessage != null) ...<Widget>[
                          RequestFormAlertBanner(
                            icon: formState.isNetworkFailure
                                ? Icons.wifi_off_rounded
                                : Icons.error_outline_rounded,
                            message: formState.bannerErrorMessage!,
                            colorPair: tokens.alertDanger,
                          ),
                          const SizedBox(height: AppSpacing.s16),
                        ],
                        RequestCoreFormFields(
                          keyPrefix: 'edit_request',
                          categories: formState.categories,
                          buildings: formState.buildings,
                          rooms: formState.rooms,
                          selectedCategoryId: formState.selectedCategoryId,
                          selectedBuildingId: formState.selectedBuildingId,
                          selectedRoomId: formState.selectedRoomId,
                          selectedPriority: formState.selectedPriority,
                          isLoadingRooms: formState.isLoadingRooms,
                          roomsErrorMessage: formState.roomsErrorMessage,
                          enabled: enabled,
                          titleController: _titleController,
                          descriptionController: _descriptionController,
                          categoryError: formState.categoryError,
                          buildingError: formState.buildingError,
                          roomError: formState.roomError,
                          priorityError: formState.priorityError,
                          titleError: formState.titleError,
                          descriptionError: formState.descriptionError,
                          onCategoryChanged: notifier.selectCategory,
                          onBuildingChanged: notifier.selectBuilding,
                          onRoomChanged: notifier.selectRoom,
                          onRetryRooms: notifier.retryLoadRooms,
                          onPriorityChanged: notifier.selectPriority,
                          onTitleChanged: (_) => notifier.clearTitleError(),
                          onDescriptionChanged: (_) =>
                              notifier.clearDescriptionError(),
                        ),
                        const SizedBox(height: AppSpacing.s24),
                        PrimaryButton(
                          key: const Key('edit_request_save_button'),
                          label: formState.isSubmitting
                              ? 'Saving changes...'
                              : 'Save changes',
                          isLoading: formState.isSubmitting,
                          onPressed: _handleSave,
                        ),
                        const SizedBox(height: AppSpacing.s24),
                      ],
                    ),
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}

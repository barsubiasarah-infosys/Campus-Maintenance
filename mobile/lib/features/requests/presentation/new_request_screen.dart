import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/network/api_exception.dart';
import '../../../core/router/app_router.dart';
import '../../../core/theme/app_tokens.dart';
import '../../../core/widgets/empty_state.dart';
import '../../../core/widgets/error_state.dart';
import '../../../core/widgets/offline_banner.dart';
import '../../../core/widgets/photo_picker.dart';
import '../../../core/widgets/primary_button.dart';
import '../../../core/widgets/skeleton_list.dart';
import '../application/new_request_controller.dart';
import 'request_form_widgets.dart';

/// Requester form screen for submitting a new maintenance service request
/// (`POST /api/v1/requests/`) followed by sequential evidence photo uploads
/// (`POST /api/v1/requests/{id}/attachments/`) with partial-failure recovery.
class NewRequestScreen extends ConsumerStatefulWidget {
  const NewRequestScreen({super.key});

  @override
  ConsumerState<NewRequestScreen> createState() => _NewRequestScreenState();
}

class _NewRequestScreenState extends ConsumerState<NewRequestScreen> {
  final TextEditingController _titleController = TextEditingController();
  final TextEditingController _descriptionController = TextEditingController();

  @override
  void dispose() {
    _titleController.dispose();
    _descriptionController.dispose();
    super.dispose();
  }

  void _navigateToCreatedRequest(int requestId) {
    if (!mounted) return;
    final router = GoRouter.maybeOf(context);
    if (router != null) {
      context.pushReplacement(AppRoutes.requestDetailPath(requestId));
    }
  }

  Future<void> _handleSubmit() async {
    FocusScope.of(context).unfocus();
    final outcome = await ref
        .read(newRequestControllerProvider.notifier)
        .submit(
          title: _titleController.text,
          description: _descriptionController.text,
        );
    if (outcome.isCompleteSuccess && outcome.createdRequestId != null) {
      _navigateToCreatedRequest(outcome.createdRequestId!);
    }
  }

  Future<void> _handleRetryFailedPhotos() async {
    final outcome = await ref
        .read(newRequestControllerProvider.notifier)
        .retryFailedPhotos();
    if (outcome.isCompleteSuccess && outcome.createdRequestId != null) {
      _navigateToCreatedRequest(outcome.createdRequestId!);
    }
  }

  @override
  Widget build(BuildContext context) {
    final formAsync = ref.watch(newRequestControllerProvider);

    return Scaffold(
      appBar: AppBar(
        title: const Text('New request'),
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
                error: (error, _) {
                  final message = error is ApiException ? error.message : '';
                  return ErrorState(
                    message: message,
                    onRetry: () {
                      ref
                          .read(newRequestControllerProvider.notifier)
                          .retryInitialLoad();
                    },
                  );
                },
                data: (formState) {
                  if (formState.categories.isEmpty ||
                      formState.buildings.isEmpty) {
                    return const EmptyState(
                      icon: Icons.domain_disabled_rounded,
                      message: 'Categories or buildings are not available right now.',
                    );
                  }

                  if (formState.createdRequest != null &&
                      (formState.hasFailedPhotos || formState.isSubmitting)) {
                    return _PhotoUploadRecoveryView(
                      formState: formState,
                      onRetryFailedPhotos: _handleRetryFailedPhotos,
                      onContinueToRequest: () => _navigateToCreatedRequest(
                        formState.createdRequest!.id,
                      ),
                    );
                  }

                  return _NewRequestFormBody(
                    formState: formState,
                    titleController: _titleController,
                    descriptionController: _descriptionController,
                    onSubmit: _handleSubmit,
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

class _NewRequestFormBody extends ConsumerWidget {
  const _NewRequestFormBody({
    required this.formState,
    required this.titleController,
    required this.descriptionController,
    required this.onSubmit,
  });

  final NewRequestFormState formState;
  final TextEditingController titleController;
  final TextEditingController descriptionController;
  final VoidCallback onSubmit;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tokens = context.tokens;
    final textTheme = Theme.of(context).textTheme;
    final notifier = ref.read(newRequestControllerProvider.notifier);
    final enabled = !formState.isSubmitting;
    final submitLabel = formState.isSubmitting
        ? (formState.submitProgressText ?? 'Submitting...')
        : 'Submit request';

    return SingleChildScrollView(
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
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
            keyPrefix: 'new_request',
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
            titleController: titleController,
            descriptionController: descriptionController,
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
            onDescriptionChanged: (_) => notifier.clearDescriptionError(),
          ),
          const SizedBox(height: AppSpacing.s12),
          RequestFormSectionCard(
            title: 'Evidence photos (optional)',
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                PhotoPicker(
                  key: const Key('new_request_photo_picker'),
                  maxPhotos: NewRequestController.maxPhotos,
                  initialPhotos: formState.photos,
                  onChanged: notifier.setPhotos,
                ),
                const SizedBox(height: AppSpacing.s8),
                Text(
                  'Up to 5 photos (JPEG, PNG, or WebP, max 5 MB each).',
                  style: textTheme.bodySmall?.copyWith(color: tokens.muted),
                ),
              ],
            ),
          ),
          const SizedBox(height: AppSpacing.s24),
          PrimaryButton(
            key: const Key('new_request_submit_button'),
            label: submitLabel,
            isLoading: formState.isSubmitting,
            onPressed: onSubmit,
          ),
          const SizedBox(height: AppSpacing.s24),
        ],
      ),
    );
  }
}

class _PhotoUploadRecoveryView extends StatelessWidget {
  const _PhotoUploadRecoveryView({
    required this.formState,
    required this.onRetryFailedPhotos,
    required this.onContinueToRequest,
  });

  final NewRequestFormState formState;
  final VoidCallback onRetryFailedPhotos;
  final VoidCallback onContinueToRequest;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final textTheme = Theme.of(context).textTheme;
    final created = formState.createdRequest!;

    return SingleChildScrollView(
      padding: const EdgeInsets.all(AppSpacing.s16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          RequestFormAlertBanner(
            icon: Icons.check_circle_outline_rounded,
            message:
                'Request ${created.referenceNo} was created. Your request is saved on the server.',
            colorPair: tokens.alertSuccess,
          ),
          const SizedBox(height: AppSpacing.s12),
          if (formState.hasFailedPhotos && !formState.isSubmitting)
            RequestFormAlertBanner(
              icon: Icons.warning_amber_rounded,
              message:
                  '${formState.failedPhotoCount} photo upload(s) failed. Retry the failed photos below or continue to your request.',
              colorPair: tokens.alertWarning,
            ),
          const SizedBox(height: AppSpacing.s16),
          RequestFormSectionCard(
            title: 'Photo upload status',
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                for (
                  var i = 0;
                  i < formState.photoUploads.length;
                  i++
                ) ...<Widget>[
                  if (i > 0) const SizedBox(height: AppSpacing.s12),
                  PhotoUploadStatusTile(status: formState.photoUploads[i]),
                ],
              ],
            ),
          ),
          const SizedBox(height: AppSpacing.s24),
          PrimaryButton(
            key: const Key('retry_failed_photos_button'),
            label: formState.isSubmitting
                ? (formState.submitProgressText ?? 'Uploading photos...')
                : 'Retry failed photos',
            isLoading: formState.isSubmitting,
            onPressed: onRetryFailedPhotos,
          ),
          const SizedBox(height: AppSpacing.s12),
          SizedBox(
            width: double.infinity,
            child: OutlinedButton(
              key: const Key('continue_to_created_request_button'),
              onPressed: formState.isSubmitting ? null : onContinueToRequest,
              child: Text(
                'View created request',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: textTheme.labelLarge?.copyWith(color: tokens.text),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

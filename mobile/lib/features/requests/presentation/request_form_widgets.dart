import 'package:material_ui/material_ui.dart';

import '../../../core/theme/app_tokens.dart';
import '../../../core/widgets/app_text_field.dart';
import '../../../core/widgets/priority_dot.dart';
import '../application/new_request_controller.dart';
import '../domain/request_models.dart';

/// Shared category, building, dependent room, priority, title, and description
/// form cards reused by both [NewRequestScreen] (create) and [EditRequestScreen] (edit).
class RequestCoreFormFields extends StatelessWidget {
  const RequestCoreFormFields({
    super.key,
    required this.keyPrefix,
    required this.categories,
    required this.buildings,
    required this.rooms,
    required this.selectedCategoryId,
    required this.selectedBuildingId,
    required this.selectedRoomId,
    required this.selectedPriority,
    required this.isLoadingRooms,
    required this.roomsErrorMessage,
    required this.enabled,
    required this.titleController,
    required this.descriptionController,
    required this.onCategoryChanged,
    required this.onBuildingChanged,
    required this.onRoomChanged,
    required this.onRetryRooms,
    required this.onPriorityChanged,
    required this.onTitleChanged,
    required this.onDescriptionChanged,
    this.categoryError,
    this.buildingError,
    this.roomError,
    this.priorityError,
    this.titleError,
    this.descriptionError,
  });

  final String keyPrefix;
  final List<Category> categories;
  final List<Building> buildings;
  final List<Room> rooms;
  final int? selectedCategoryId;
  final int? selectedBuildingId;
  final int? selectedRoomId;
  final RequestPriorityOption selectedPriority;
  final bool isLoadingRooms;
  final String? roomsErrorMessage;
  final bool enabled;
  final TextEditingController titleController;
  final TextEditingController descriptionController;

  final ValueChanged<int?> onCategoryChanged;
  final ValueChanged<int?> onBuildingChanged;
  final ValueChanged<int?> onRoomChanged;
  final VoidCallback onRetryRooms;
  final ValueChanged<RequestPriorityOption> onPriorityChanged;
  final ValueChanged<String> onTitleChanged;
  final ValueChanged<String> onDescriptionChanged;

  final String? categoryError;
  final String? buildingError;
  final String? roomError;
  final String? priorityError;
  final String? titleError;
  final String? descriptionError;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        RequestFormSectionCard(
          title: 'Category & location',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              TokenDropdownField<int>(
                dropdownKey: Key('${keyPrefix}_category_dropdown'),
                label: 'Category',
                hint: 'Select a category',
                value: selectedCategoryId,
                enabled: enabled,
                errorText: categoryError,
                items: <DropdownMenuItem<int>>[
                  for (final category in categories)
                    DropdownMenuItem<int>(
                      value: category.id,
                      child: Text(
                        category.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                ],
                onChanged: onCategoryChanged,
              ),
              const SizedBox(height: AppSpacing.s16),
              TokenDropdownField<int>(
                dropdownKey: Key('${keyPrefix}_building_dropdown'),
                label: 'Building',
                hint: 'Select a building',
                value: selectedBuildingId,
                enabled: enabled,
                errorText: buildingError,
                items: <DropdownMenuItem<int>>[
                  for (final building in buildings)
                    DropdownMenuItem<int>(
                      value: building.id,
                      child: Text(
                        '${building.name} (${building.code})',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                ],
                onChanged: onBuildingChanged,
              ),
              const SizedBox(height: AppSpacing.s16),
              _DependentRoomSelector(
                keyPrefix: keyPrefix,
                selectedBuildingId: selectedBuildingId,
                selectedRoomId: selectedRoomId,
                rooms: rooms,
                isLoadingRooms: isLoadingRooms,
                roomsErrorMessage: roomsErrorMessage,
                roomError: roomError,
                enabled: enabled,
                onChanged: onRoomChanged,
                onRetryRooms: onRetryRooms,
              ),
            ],
          ),
        ),
        const SizedBox(height: AppSpacing.s12),
        RequestFormSectionCard(
          title: 'Issue details',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              TokenDropdownField<RequestPriorityOption>(
                dropdownKey: Key('${keyPrefix}_priority_dropdown'),
                label: 'Priority',
                hint: 'Select priority',
                value: selectedPriority,
                enabled: enabled,
                errorText: priorityError,
                items: <DropdownMenuItem<RequestPriorityOption>>[
                  for (final option in RequestPriorityOption.values)
                    DropdownMenuItem<RequestPriorityOption>(
                      value: option,
                      child: PriorityDot(priority: option.wireValue),
                    ),
                ],
                onChanged: (next) {
                  if (next != null) {
                    onPriorityChanged(next);
                  }
                },
              ),
              const SizedBox(height: AppSpacing.s16),
              AppTextField(
                textFieldKey: Key('${keyPrefix}_title_field'),
                controller: titleController,
                enabled: enabled,
                label: 'Title',
                hint: 'Short summary of the maintenance issue',
                errorText: titleError,
                maxLength: NewRequestController.maxTitleLength,
                textInputAction: TextInputAction.next,
                onChanged: onTitleChanged,
              ),
              const SizedBox(height: AppSpacing.s16),
              AppTextField(
                textFieldKey: Key('${keyPrefix}_description_field'),
                controller: descriptionController,
                enabled: enabled,
                label: 'Description',
                hint: 'Describe what needs attention and any helpful location details',
                errorText: descriptionError,
                keyboardType: TextInputType.multiline,
                textInputAction: TextInputAction.newline,
                minLines: 4,
                maxLines: 6,
                onChanged: onDescriptionChanged,
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _DependentRoomSelector extends StatelessWidget {
  const _DependentRoomSelector({
    required this.keyPrefix,
    required this.selectedBuildingId,
    required this.selectedRoomId,
    required this.rooms,
    required this.isLoadingRooms,
    required this.roomsErrorMessage,
    required this.roomError,
    required this.enabled,
    required this.onChanged,
    required this.onRetryRooms,
  });

  final String keyPrefix;
  final int? selectedBuildingId;
  final int? selectedRoomId;
  final List<Room> rooms;
  final bool isLoadingRooms;
  final String? roomsErrorMessage;
  final String? roomError;
  final bool enabled;
  final ValueChanged<int?> onChanged;
  final VoidCallback onRetryRooms;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final textTheme = Theme.of(context).textTheme;

    if (selectedBuildingId == null) {
      return TokenDropdownField<int?>(
        dropdownKey: Key('${keyPrefix}_room_dropdown'),
        label: 'Room (optional)',
        hint: 'Select a building first',
        value: null,
        enabled: false,
        errorText: roomError,
        items: const <DropdownMenuItem<int?>>[],
        onChanged: (_) {},
      );
    }

    if (isLoadingRooms) {
      final disableAnimations =
          MediaQuery.maybeDisableAnimationsOf(context) ?? false;
      return Container(
        constraints: const BoxConstraints(minHeight: AppSpacing.minTouchTarget),
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.s16,
          vertical: AppSpacing.s12,
        ),
        decoration: BoxDecoration(
          color: tokens.surface,
          borderRadius: BorderRadius.circular(AppRadii.control),
          border: Border.all(color: tokens.border, width: AppSpacing.hairline),
        ),
        child: Row(
          children: <Widget>[
            SizedBox(
              width: AppSpacing.s16,
              height: AppSpacing.s16,
              child: CircularProgressIndicator(
                value: disableAnimations ? 0.7 : null,
                strokeWidth: 2,
                color: tokens.accent,
              ),
            ),
            const SizedBox(width: AppSpacing.s12),
            Expanded(
              child: Text(
                'Loading rooms...',
                style: textTheme.bodyMedium?.copyWith(color: tokens.muted),
              ),
            ),
          ],
        ),
      );
    }

    if (roomsErrorMessage != null) {
      return Container(
        padding: const EdgeInsets.all(AppSpacing.s12),
        decoration: BoxDecoration(
          color: tokens.alertDanger.background,
          borderRadius: BorderRadius.circular(AppRadii.control),
          border: Border.all(color: tokens.border, width: AppSpacing.hairline),
        ),
        child: Row(
          children: <Widget>[
            Icon(
              Icons.error_outline_rounded,
              size: AppSpacing.s20,
              color: tokens.alertDanger.foreground,
            ),
            const SizedBox(width: AppSpacing.s8),
            Expanded(
              child: Text(
                roomsErrorMessage!,
                style: textTheme.bodySmall?.copyWith(
                  color: tokens.alertDanger.foreground,
                ),
              ),
            ),
            const SizedBox(width: AppSpacing.s8),
            TextButton(
              key: Key('${keyPrefix}_retry_rooms_button'),
              onPressed: enabled ? onRetryRooms : null,
              child: const Text('Retry'),
            ),
          ],
        ),
      );
    }

    return TokenDropdownField<int?>(
      dropdownKey: Key('${keyPrefix}_room_dropdown'),
      label: 'Room (optional)',
      hint: 'General building area',
      value: selectedRoomId,
      enabled: enabled,
      errorText: roomError,
      allowNullSelection: true,
      items: <DropdownMenuItem<int?>>[
        const DropdownMenuItem<int?>(
          value: null,
          child: Text(
            'General building area (no specific room)',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ),
        for (final room in rooms)
          DropdownMenuItem<int?>(
            value: room.id,
            child: Text(
              room.floor.isNotEmpty
                  ? '${room.name} (${room.floor})'
                  : room.name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
      ],
      onChanged: onChanged,
    );
  }
}

/// Token-styled controlled dropdown field without deprecated `FormField` state.
class TokenDropdownField<T> extends StatelessWidget {
  const TokenDropdownField({
    super.key,
    required this.dropdownKey,
    required this.label,
    required this.hint,
    required this.value,
    required this.enabled,
    required this.items,
    required this.onChanged,
    this.errorText,
    this.allowNullSelection = false,
  });

  final Key dropdownKey;
  final String label;
  final String hint;
  final T? value;
  final bool enabled;
  final List<DropdownMenuItem<T>> items;
  final ValueChanged<T?> onChanged;
  final String? errorText;
  final bool allowNullSelection;

  OutlineInputBorder _buildBorder(Color color) {
    return OutlineInputBorder(
      borderRadius: BorderRadius.circular(AppRadii.control),
      borderSide: BorderSide(color: color, width: AppSpacing.hairline),
    );
  }

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final textTheme = Theme.of(context).textTheme;
    final hasSelection = allowNullSelection
        ? items.isNotEmpty
        : (value != null && items.any((item) => item.value == value));

    return InputDecorator(
      decoration: InputDecoration(
        labelText: label,
        floatingLabelBehavior: FloatingLabelBehavior.always,
        errorText: errorText,
        errorMaxLines: 2,
        filled: true,
        fillColor: tokens.surface,
        constraints: const BoxConstraints(minHeight: AppSpacing.minTouchTarget),
        contentPadding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.s16,
          vertical: AppSpacing.s8,
        ),
        border: _buildBorder(tokens.border),
        enabledBorder: _buildBorder(tokens.border),
        disabledBorder: _buildBorder(tokens.border),
        focusedBorder: _buildBorder(tokens.accent),
        errorBorder: _buildBorder(tokens.danger),
        focusedErrorBorder: _buildBorder(tokens.danger),
        errorStyle: textTheme.bodySmall?.copyWith(color: tokens.danger),
      ),
      isEmpty: !hasSelection,
      child: DropdownButtonHideUnderline(
        child: DropdownButton<T>(
          key: dropdownKey,
          value: hasSelection ? value : null,
          isExpanded: true,
          isDense: true,
          dropdownColor: tokens.surface,
          iconEnabledColor: tokens.muted,
          iconDisabledColor: tokens.border,
          style: textTheme.bodyLarge?.copyWith(color: tokens.text),
          hint: Text(
            hint,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: textTheme.bodyLarge?.copyWith(color: tokens.muted),
          ),
          disabledHint: !hasSelection
              ? Text(
                  hint,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: textTheme.bodyLarge?.copyWith(color: tokens.muted),
                )
              : null,
          items: items,
          onChanged: enabled && items.isNotEmpty ? onChanged : null,
        ),
      ),
    );
  }
}

/// Shared card wrapper for form sections and upload status panels.
class RequestFormSectionCard extends StatelessWidget {
  const RequestFormSectionCard({
    super.key,
    required this.title,
    required this.child,
  });

  final String title;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final textTheme = Theme.of(context).textTheme;

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(AppSpacing.s16),
      decoration: BoxDecoration(
        color: tokens.surface,
        borderRadius: BorderRadius.circular(AppRadii.card),
        border: Border.all(color: tokens.border, width: AppSpacing.hairline),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text(
            title,
            style: textTheme.titleMedium?.copyWith(color: tokens.text),
          ),
          const SizedBox(height: AppSpacing.s12),
          child,
        ],
      ),
    );
  }
}

/// Shared token-styled alert banner for form/upload messages.
class RequestFormAlertBanner extends StatelessWidget {
  const RequestFormAlertBanner({
    super.key,
    required this.icon,
    required this.message,
    required this.colorPair,
  });

  final IconData icon;
  final String message;
  final TokenColorPair colorPair;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final textTheme = Theme.of(context).textTheme;

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(AppSpacing.s12),
      decoration: BoxDecoration(
        color: colorPair.background,
        borderRadius: BorderRadius.circular(AppRadii.control),
        border: Border.all(color: tokens.border, width: AppSpacing.hairline),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Icon(icon, size: AppSpacing.s20, color: colorPair.foreground),
          const SizedBox(width: AppSpacing.s8),
          Expanded(
            child: Text(
              message,
              style: textTheme.bodyMedium?.copyWith(
                color: colorPair.foreground,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Shared per-photo upload status tile used by both M7 new-request recovery
/// and M8 add-photo recovery.
class PhotoUploadStatusTile extends StatelessWidget {
  const PhotoUploadStatusTile({super.key, required this.status});

  final PhotoUploadStatus status;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final textTheme = Theme.of(context).textTheme;

    final (
      IconData icon,
      Color iconColor,
      String stageLabel,
    ) = switch (status.stage) {
      PhotoUploadStage.uploaded => (
        Icons.check_circle_rounded,
        tokens.success,
        'Uploaded',
      ),
      PhotoUploadStage.uploading => (
        Icons.cloud_upload_outlined,
        tokens.accent,
        'Uploading...',
      ),
      PhotoUploadStage.pending => (
        Icons.schedule_rounded,
        tokens.muted,
        'Queued',
      ),
      PhotoUploadStage.failed => (
        Icons.error_outline_rounded,
        tokens.danger,
        status.errorMessage ?? 'Upload failed',
      ),
    };

    return Container(
      padding: const EdgeInsets.all(AppSpacing.s12),
      decoration: BoxDecoration(
        color: tokens.background,
        borderRadius: BorderRadius.circular(AppRadii.control),
        border: Border.all(color: tokens.border, width: AppSpacing.hairline),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Icon(icon, size: AppSpacing.s20, color: iconColor),
          const SizedBox(width: AppSpacing.s12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  status.photo.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: textTheme.labelLarge?.copyWith(color: tokens.text),
                ),
                const SizedBox(height: AppSpacing.s4),
                Text(
                  stageLabel,
                  style: textTheme.bodySmall?.copyWith(
                    color: status.stage == PhotoUploadStage.failed
                        ? tokens.danger
                        : tokens.muted,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

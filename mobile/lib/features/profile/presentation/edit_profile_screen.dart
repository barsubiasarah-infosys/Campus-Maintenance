import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/network/api_exception.dart';
import '../../../core/theme/app_tokens.dart';
import '../../../core/widgets/app_text_field.dart';
import '../../../core/widgets/offline_banner.dart';
import '../../../core/widgets/primary_button.dart';
import '../../auth/application/session_controller.dart';
import '../../auth/data/auth_repository.dart';
import '../../auth/domain/auth_user.dart';
import '../../requests/application/requester_action_errors.dart';
import '../../requests/presentation/request_form_widgets.dart';

/// Screen for editing the authenticated user's profile (`PATCH /api/v1/auth/me/`).
///
/// Only `first_name`, `last_name`, `phone`, and `department` are editable;
/// `email` and `role` remain read-only per `_private/SPEC.md`.
class EditProfileScreen extends ConsumerStatefulWidget {
  const EditProfileScreen({super.key, required this.initialUser});

  final AuthUser initialUser;

  @override
  ConsumerState<EditProfileScreen> createState() => _EditProfileScreenState();
}

class _EditProfileScreenState extends ConsumerState<EditProfileScreen> {
  late final TextEditingController _firstNameController = TextEditingController(
    text: widget.initialUser.firstName,
  );
  late final TextEditingController _lastNameController = TextEditingController(
    text: widget.initialUser.lastName,
  );
  late final TextEditingController _phoneController = TextEditingController(
    text: widget.initialUser.phone,
  );
  late final TextEditingController _departmentController =
      TextEditingController(text: widget.initialUser.department);

  bool _isSaving = false;
  String? _firstNameError;
  String? _lastNameError;
  String? _phoneError;
  String? _departmentError;
  String? _bannerMessage;

  @override
  void dispose() {
    _firstNameController.dispose();
    _lastNameController.dispose();
    _phoneController.dispose();
    _departmentController.dispose();
    super.dispose();
  }

  Future<void> _saveProfile() async {
    if (_isSaving) return;

    final firstName = _firstNameController.text.trim();
    final lastName = _lastNameController.text.trim();
    final phone = _phoneController.text.trim();
    final department = _departmentController.text.trim();

    final firstErr = firstName.isEmpty
        ? 'Enter your first name.'
        : (firstName.length > 150
              ? 'First name cannot exceed 150 characters.'
              : null);
    final lastErr = lastName.isEmpty
        ? 'Enter your last name.'
        : (lastName.length > 150
              ? 'Last name cannot exceed 150 characters.'
              : null);
    final phoneErr = phone.length > 20
        ? 'Phone number cannot exceed 20 characters.'
        : null;
    final deptErr = department.length > 120
        ? 'Department cannot exceed 120 characters.'
        : null;

    if (firstErr != null ||
        lastErr != null ||
        phoneErr != null ||
        deptErr != null) {
      setState(() {
        _firstNameError = firstErr;
        _lastNameError = lastErr;
        _phoneError = phoneErr;
        _departmentError = deptErr;
        _bannerMessage = null;
      });
      return;
    }

    setState(() {
      _isSaving = true;
      _firstNameError = null;
      _lastNameError = null;
      _phoneError = null;
      _departmentError = null;
      _bannerMessage = null;
    });

    try {
      final updatedUser = await ref
          .read(authRepositoryProvider)
          .updateCurrentUser(
            firstName: firstName,
            lastName: lastName,
            phone: phone,
            department: department,
          );
      if (!mounted) return;
      ref
          .read(sessionControllerProvider.notifier)
          .updateAuthenticatedUser(updatedUser);
      Navigator.of(context).maybePop(true);
    } on Object catch (error) {
      if (!mounted) return;
      String? serverFirstErr;
      String? serverLastErr;
      String? serverPhoneErr;
      String? serverDeptErr;
      if (error is ApiException && error.code == 'validation_error') {
        serverFirstErr = firstFieldValidationError(error.details, 'first_name');
        serverLastErr = firstFieldValidationError(error.details, 'last_name');
        serverPhoneErr = firstFieldValidationError(error.details, 'phone');
        serverDeptErr = firstFieldValidationError(error.details, 'department');
      }
      final hasFieldErr =
          serverFirstErr != null ||
          serverLastErr != null ||
          serverPhoneErr != null ||
          serverDeptErr != null;

      setState(() {
        _isSaving = false;
        _firstNameError = serverFirstErr;
        _lastNameError = serverLastErr;
        _phoneError = serverPhoneErr;
        _departmentError = serverDeptErr;
        _bannerMessage = hasFieldErr
            ? (error is ApiException && error.message.trim().isNotEmpty
                  ? error.message.trim()
                  : null)
            : mapRequesterActionError(error);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final textTheme = Theme.of(context).textTheme;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Edit profile'),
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
              child: SingleChildScrollView(
                keyboardDismissBehavior:
                    ScrollViewKeyboardDismissBehavior.onDrag,
                padding: const EdgeInsets.all(AppSpacing.s16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    if (_bannerMessage != null) ...<Widget>[
                      RequestFormAlertBanner(
                        icon: Icons.error_outline_rounded,
                        message: _bannerMessage!,
                        colorPair: tokens.alertDanger,
                      ),
                      const SizedBox(height: AppSpacing.s16),
                    ],
                    RequestFormSectionCard(
                      title: 'Account details',
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: <Widget>[
                          Text(
                            '${widget.initialUser.email} • ${widget.initialUser.roleLabel}',
                            style: textTheme.bodySmall?.copyWith(
                              color: tokens.muted,
                            ),
                          ),
                          const SizedBox(height: AppSpacing.s16),
                          AppTextField(
                            textFieldKey: const Key(
                              'edit_profile_first_name_field',
                            ),
                            controller: _firstNameController,
                            label: 'First name',
                            errorText: _firstNameError,
                            enabled: !_isSaving,
                            textInputAction: TextInputAction.next,
                            onChanged: (_) {
                              if (_firstNameError != null) {
                                setState(() => _firstNameError = null);
                              }
                            },
                          ),
                          const SizedBox(height: AppSpacing.s16),
                          AppTextField(
                            textFieldKey: const Key(
                              'edit_profile_last_name_field',
                            ),
                            controller: _lastNameController,
                            label: 'Last name',
                            errorText: _lastNameError,
                            enabled: !_isSaving,
                            textInputAction: TextInputAction.next,
                            onChanged: (_) {
                              if (_lastNameError != null) {
                                setState(() => _lastNameError = null);
                              }
                            },
                          ),
                          const SizedBox(height: AppSpacing.s16),
                          AppTextField(
                            textFieldKey: const Key(
                              'edit_profile_department_field',
                            ),
                            controller: _departmentController,
                            label: 'Department',
                            hint: 'e.g. College of Science',
                            errorText: _departmentError,
                            enabled: !_isSaving,
                            textInputAction: TextInputAction.next,
                            onChanged: (_) {
                              if (_departmentError != null) {
                                setState(() => _departmentError = null);
                              }
                            },
                          ),
                          const SizedBox(height: AppSpacing.s16),
                          AppTextField(
                            textFieldKey: const Key('edit_profile_phone_field'),
                            controller: _phoneController,
                            label: 'Phone',
                            hint: 'e.g. 09171000000',
                            errorText: _phoneError,
                            enabled: !_isSaving,
                            keyboardType: TextInputType.phone,
                            textInputAction: TextInputAction.done,
                            onChanged: (_) {
                              if (_phoneError != null) {
                                setState(() => _phoneError = null);
                              }
                            },
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: AppSpacing.s24),
                    PrimaryButton(
                      key: const Key('edit_profile_save_button'),
                      label: _isSaving ? 'Saving...' : 'Save changes',
                      isLoading: _isSaving,
                      onPressed: _saveProfile,
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

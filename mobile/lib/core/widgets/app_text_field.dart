import 'package:material_ui/material_ui.dart';

import '../theme/app_tokens.dart';

/// Token-styled form text field with optional password visibility toggle.
class AppTextField extends StatefulWidget {
  const AppTextField({
    super.key,
    this.textFieldKey,
    this.obscureToggleKey,
    required this.label,
    this.hint,
    this.errorText,
    this.controller,
    this.focusNode,
    this.enabled = true,
    this.keyboardType,
    this.textInputAction,
    this.obscureText = false,
    this.maxLength,
    this.maxLines = 1,
    this.minLines,
    this.autocorrect = true,
    this.enableSuggestions = true,
    this.onChanged,
    this.onSubmitted,
  });

  final Key? textFieldKey;
  final Key? obscureToggleKey;
  final String label;
  final String? hint;
  final String? errorText;
  final TextEditingController? controller;
  final FocusNode? focusNode;
  final bool enabled;
  final TextInputType? keyboardType;
  final TextInputAction? textInputAction;
  final bool obscureText;
  final int? maxLength;
  final int? maxLines;
  final int? minLines;
  final bool autocorrect;
  final bool enableSuggestions;
  final ValueChanged<String>? onChanged;
  final ValueChanged<String>? onSubmitted;

  @override
  State<AppTextField> createState() => _AppTextFieldState();
}

class _AppTextFieldState extends State<AppTextField> {
  late bool _isObscured = widget.obscureText;

  @override
  void didUpdateWidget(covariant AppTextField oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.obscureText != widget.obscureText) {
      _isObscured = widget.obscureText;
    }
  }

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
    final effectiveObscure = widget.obscureText && _isObscured;
    final effectiveMaxLines = widget.obscureText ? 1 : widget.maxLines;
    final toggleLabel = _isObscured ? 'Show password' : 'Hide password';

    return TextField(
      key: widget.textFieldKey,
      controller: widget.controller,
      focusNode: widget.focusNode,
      enabled: widget.enabled,
      keyboardType: widget.keyboardType,
      textInputAction: widget.textInputAction,
      obscureText: effectiveObscure,
      maxLength: widget.maxLength,
      maxLines: effectiveMaxLines,
      minLines: widget.obscureText ? null : widget.minLines,
      autocorrect: widget.autocorrect,
      enableSuggestions: widget.enableSuggestions,
      onChanged: widget.onChanged,
      onSubmitted: widget.onSubmitted,
      style: textTheme.bodyLarge?.copyWith(color: tokens.text),
      decoration: InputDecoration(
        labelText: widget.label,
        hintText: widget.hint,
        errorText: widget.errorText,
        errorMaxLines: 2,
        filled: true,
        fillColor: tokens.surface,
        constraints: const BoxConstraints(minHeight: AppSpacing.minTouchTarget),
        contentPadding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.s16,
          vertical: AppSpacing.s12,
        ),
        border: _buildBorder(tokens.border),
        enabledBorder: _buildBorder(tokens.border),
        disabledBorder: _buildBorder(tokens.border),
        focusedBorder: _buildBorder(tokens.accent),
        errorBorder: _buildBorder(tokens.danger),
        focusedErrorBorder: _buildBorder(tokens.danger),
        errorStyle: textTheme.bodySmall?.copyWith(color: tokens.danger),
        suffixIcon: widget.obscureText
            ? IconButton(
                key: widget.obscureToggleKey,
                tooltip: toggleLabel,
                constraints: const BoxConstraints(
                  minWidth: AppSpacing.minTouchTarget,
                  minHeight: AppSpacing.minTouchTarget,
                ),
                onPressed: widget.enabled
                    ? () {
                        setState(() {
                          _isObscured = !_isObscured;
                        });
                      }
                    : null,
                icon: Icon(
                  _isObscured
                      ? Icons.visibility_outlined
                      : Icons.visibility_off_outlined,
                  semanticLabel: toggleLabel,
                  color: tokens.muted,
                ),
              )
            : null,
      ),
    );
  }
}

import 'package:flutter/material.dart';

/// A single-line text field with a floating [label], an optional [hint]
/// and an [errorText] shown under it. Borders and colours come from the
/// theme's input decoration.
class NysanaTextField extends StatelessWidget {
  const NysanaTextField({
    super.key,
    required this.label,
    this.hint,
    this.errorText,
    this.controller,
    this.focusNode,
    this.onChanged,
    this.onSubmitted,
    this.keyboardType,
    this.textInputAction,
    this.autofillHints,
    this.obscureText = false,
    this.enabled = true,
  });

  final String label;
  final String? hint;

  /// When non-null the field shows the error state and this text.
  final String? errorText;
  final TextEditingController? controller;
  final FocusNode? focusNode;
  final ValueChanged<String>? onChanged;
  final ValueChanged<String>? onSubmitted;
  final TextInputType? keyboardType;
  final TextInputAction? textInputAction;
  final Iterable<String>? autofillHints;
  final bool obscureText;
  final bool enabled;

  @override
  Widget build(BuildContext context) => TextField(
    controller: controller,
    focusNode: focusNode,
    onChanged: onChanged,
    onSubmitted: onSubmitted,
    keyboardType: keyboardType,
    textInputAction: textInputAction,
    autofillHints: autofillHints,
    obscureText: obscureText,
    enabled: enabled,
    decoration: InputDecoration(
      labelText: label,
      hintText: hint,
      errorText: errorText,
    ),
  );
}

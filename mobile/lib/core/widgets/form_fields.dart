import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../theme.dart';

/// Compact builders for consistent, validated form inputs.
class Fields {
  static Widget text(
    TextEditingController c,
    String label, {
    String? hint,
    bool required = false,
    int maxLength = 200,
    int maxLines = 1,
    TextInputType? keyboard,
    String? Function(String)? validator,
    List<TextInputFormatter>? formatters,
    TextCapitalization caps = TextCapitalization.sentences,
    bool enabled = true,
    Widget? suffix,
  }) =>
      Padding(
        padding: const EdgeInsets.only(bottom: 14),
        child: TextFormField(
          controller: c,
          enabled: enabled,
          maxLines: maxLines,
          minLines: maxLines > 1 ? 2 : 1,
          keyboardType: keyboard ?? (maxLines > 1 ? TextInputType.multiline : TextInputType.text),
          textCapitalization: caps,
          inputFormatters: [LengthLimitingTextInputFormatter(maxLength), ...?formatters],
          decoration: InputDecoration(labelText: required ? '$label *' : label, hintText: hint, suffixIcon: suffix),
          validator: (v) {
            final s = v?.trim() ?? '';
            if (required && s.isEmpty) return '$label is required';
            if (s.isNotEmpty && validator != null) return validator(s);
            return null;
          },
        ),
      );

  static Widget number(
    TextEditingController c,
    String label, {
    bool required = false,
    double min = 0,
    double max = 1e9,
    int decimals = 3,
    String? suffixText,
    bool enabled = true,
  }) =>
      Padding(
        padding: const EdgeInsets.only(bottom: 14),
        child: TextFormField(
          controller: c,
          enabled: enabled,
          keyboardType: TextInputType.numberWithOptions(decimal: decimals > 0),
          inputFormatters: [FilteringTextInputFormatter.allow(RegExp(decimals > 0 ? r'[0-9.]' : r'[0-9]')), LengthLimitingTextInputFormatter(16)],
          decoration: InputDecoration(labelText: required ? '$label *' : label, suffixText: suffixText),
          validator: (v) {
            final s = v?.trim() ?? '';
            if (s.isEmpty) return required ? '$label is required' : null;
            final d = double.tryParse(s);
            if (d == null) return 'Enter a valid number';
            if (d < min || d > max) return 'Must be between ${_fmt(min)} and ${_fmt(max)}';
            final parts = s.split('.');
            if (parts.length == 2 && parts[1].length > decimals) return 'Up to $decimals decimal places';
            return null;
          },
        ),
      );

  static String _fmt(double v) => v == v.roundToDouble() ? v.toStringAsFixed(0) : v.toString();

  static Widget dropdown(String label, String? value, List<String> options, ValueChanged<String?> onChanged, {bool required = false, bool enabled = true}) => Padding(
        padding: const EdgeInsets.only(bottom: 14),
        child: DropdownButtonFormField<String>(
          initialValue: options.contains(value) ? value : null,
          isExpanded: true,
          decoration: InputDecoration(labelText: required ? '$label *' : label),
          items: [for (final o in options) DropdownMenuItem(value: o, child: Text(o))],
          onChanged: enabled ? onChanged : null,
          validator: (v) => required && v == null ? '$label is required' : null,
        ),
      );
}

/// Parses a numeric text field; null when blank.
double? numOf(TextEditingController c) => c.text.trim().isEmpty ? null : double.tryParse(c.text.trim());
int? intOf(TextEditingController c) => c.text.trim().isEmpty ? null : int.tryParse(c.text.trim());
String? textOf(TextEditingController c) => c.text.trim().isEmpty ? null : c.text.trim();
String textFrom(Object? v) {
  if (v == null) return '';
  var s = v.toString();
  if (s.contains('.')) {
    s = s.replaceFirst(RegExp(r'0+$'), '');
    if (s.endsWith('.')) s = s.substring(0, s.length - 1);
  }
  return s;
}

/// Shown on forms when the case is no longer editable.
class LockedBanner extends StatelessWidget {
  const LockedBanner(this.status, {super.key});
  final String status;
  @override
  Widget build(BuildContext context) => Container(
        margin: const EdgeInsets.only(bottom: 16),
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(color: AppColors.sand, borderRadius: BorderRadius.circular(14)),
        child: Row(children: [
          const Icon(Icons.lock_outline, color: AppColors.textMuted),
          const SizedBox(width: 10),
          Expanded(child: Text('Locked — the case is ${status.replaceAll('_', ' ').toLowerCase()}. You can only look.', style: const TextStyle(color: AppColors.graphite, fontSize: 14))),
        ]),
      );
}

/// Sticky save bar for forms.
class SaveBar extends StatelessWidget {
  const SaveBar({super.key, required this.onSave, this.saving = false, this.label = 'Save'});
  final VoidCallback? onSave;
  final bool saving;
  final String label;
  @override
  Widget build(BuildContext context) => SafeArea(
        top: false,
        child: Container(
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
          decoration: const BoxDecoration(color: AppColors.surface, border: Border(top: BorderSide(color: AppColors.hairline)), boxShadow: [BoxShadow(color: Color(0x141D2024), blurRadius: 16, offset: Offset(0, -4))]),
          child: FilledButton.icon(
            onPressed: saving ? null : onSave,
            icon: saving ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white)) : const Icon(Icons.check_rounded),
            label: Text(label),
          ),
        ),
      );
}

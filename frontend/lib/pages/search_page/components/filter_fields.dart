import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

const _border =
    OutlineInputBorder(borderRadius: BorderRadius.all(Radius.circular(8)));

/// The look of a field in the filters.
InputDecoration filterDecoration(String label, {Widget? suffixIcon}) =>
    InputDecoration(
      labelText: label,
      border: _border,
      contentPadding: const EdgeInsets.all(12),
      suffixIcon: suffixIcon,
    );

/// Looks like a field, and opens something to choose from. [hint] is shown
/// while there is no [value].
class FilterPickerField extends StatelessWidget {
  final InputDecoration decoration;
  final String? value;
  final String hint;
  final VoidCallback? onTap;

  const FilterPickerField({
    super.key,
    required this.decoration,
    required this.value,
    required this.hint,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(8),
      child: InputDecorator(
        decoration: decoration,
        child: Text(
          value ?? hint,
          style: TextStyle(
            fontSize: 14,
            color: value == null
                ? theme.hintColor
                : theme.textTheme.bodyLarge?.color,
          ),
        ),
      ),
    );
  }
}

/// A day that can be picked, and cleared again.
class FilterDateField extends StatelessWidget {
  final String label;
  final DateTime? date;
  final ValueChanged<DateTime?> onChanged;

  const FilterDateField({
    super.key,
    required this.label,
    required this.date,
    required this.onChanged,
  });

  Future<void> _pick(BuildContext context) async {
    final picked = await showDatePicker(
      context: context,
      initialDate: date ?? DateTime.now(),
      firstDate: DateTime(2000),
      lastDate: DateTime.now().add(const Duration(days: 365)),
    );
    if (picked != null) onChanged(picked);
  }

  @override
  Widget build(BuildContext context) {
    final date = this.date;
    return FilterPickerField(
      decoration: InputDecoration(
        labelText: label,
        border: _border,
        contentPadding: const EdgeInsets.fromLTRB(12, 20, 12, 12),
        suffixIcon: date == null
            ? const Icon(Icons.calendar_today, size: 18)
            : InkWell(
                onTap: () => onChanged(null),
                child: const Icon(Icons.clear, size: 18),
              ),
      ),
      value: date == null ? null : '${date.day}/${date.month}/${date.year}',
      hint: 'Select',
      onTap: () => _pick(context),
    );
  }
}

/// An amount. Calls [onChanged] once nothing is typed for a moment, with null
/// if there is no number.
class FilterAmountField extends StatelessWidget {
  final String label;
  final TextEditingController controller;
  final ValueChanged<double?> onChanged;

  const FilterAmountField({
    super.key,
    required this.label,
    required this.controller,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    return TextField(
      controller: controller,
      decoration: filterDecoration(label),
      keyboardType: const TextInputType.numberWithOptions(decimal: true),
      inputFormatters: [
        FilteringTextInputFormatter.allow(RegExp(r'^\d*\.?\d*')),
      ],
      onChanged: (value) async {
        await Future.delayed(const Duration(milliseconds: 300));
        if (context.mounted && controller.text == value) {
          onChanged(double.tryParse(value));
        }
      },
    );
  }
}

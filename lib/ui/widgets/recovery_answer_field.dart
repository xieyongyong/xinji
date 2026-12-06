import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// 清空时同时重置光标和输入法组合区，避免恢复答案沿用旧的编辑状态。
class RecoveryAnswerField extends StatefulWidget {
  final TextEditingController controller;
  final String label;
  final String? helperText;
  final String? errorText;
  final bool enabled;
  final VoidCallback? onChanged;

  const RecoveryAnswerField({
    super.key,
    required this.controller,
    required this.label,
    this.helperText,
    this.errorText,
    this.enabled = true,
    this.onChanged,
  });

  @override
  State<RecoveryAnswerField> createState() => _RecoveryAnswerFieldState();
}

class _RecoveryAnswerFieldState extends State<RecoveryAnswerField> {
  final _focus = FocusNode();

  @override
  void dispose() {
    _focus.dispose();
    super.dispose();
  }

  void _clear() {
    widget.controller.value = const TextEditingValue(
      selection: TextSelection.collapsed(offset: 0),
    );
    widget.onChanged?.call();
    _focus.requestFocus();
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<TextEditingValue>(
      valueListenable: widget.controller,
      builder:
          (context, value, _) => TextField(
            controller: widget.controller,
            focusNode: _focus,
            enabled: widget.enabled,
            obscureText: true,
            enableSuggestions: false,
            autocorrect: false,
            enableIMEPersonalizedLearning: false,
            inputFormatters: [
              TextInputFormatter.withFunction((oldValue, newValue) {
                // 手动删除至空字符串时，清除输入法上一轮的 composing 范围。
                return newValue.text.isEmpty
                    ? const TextEditingValue(
                      selection: TextSelection.collapsed(offset: 0),
                    )
                    : newValue;
              }),
            ],
            onChanged: (_) => widget.onChanged?.call(),
            decoration: InputDecoration(
              labelText: widget.label,
              helperText: widget.helperText,
              errorText: widget.errorText,
              border: const OutlineInputBorder(),
              suffixIcon:
                  value.text.isEmpty
                      ? null
                      : IconButton(
                        tooltip: '清空恢复答案',
                        onPressed: widget.enabled ? _clear : null,
                        icon: const Icon(Icons.clear),
                      ),
            ),
          ),
    );
  }
}

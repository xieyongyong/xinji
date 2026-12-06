import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../security/lock_service.dart';

/// PIN confirmation shares the service's persisted attempt limit.
class PinConfirmDialog extends StatefulWidget {
  final LockService lock;
  const PinConfirmDialog({super.key, required this.lock});

  @override
  State<PinConfirmDialog> createState() => _PinConfirmDialogState();
}

class _PinConfirmDialogState extends State<PinConfirmDialog> {
  final _controller = TextEditingController();
  Timer? _timer;
  bool _checking = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _watchCooldown();
  }

  void _watchCooldown() {
    if (widget.lock.retryAfterSeconds <= 0 || _timer != null) return;
    _timer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (!mounted) return;
      setState(() {
        if (widget.lock.retryAfterSeconds <= 0) {
          timer.cancel();
          _timer = null;
          _error = null;
        }
      });
    });
  }

  Future<void> _confirm() async {
    if (_checking || widget.lock.retryAfterSeconds > 0) return;
    if (_controller.text.isEmpty) {
      setState(() => _error = '请输入 PIN');
      return;
    }
    setState(() {
      _checking = true;
      _error = null;
    });
    try {
      final valid = await widget.lock.verifyPin(_controller.text.trim());
      if (!mounted) return;
      if (valid) {
        Navigator.pop(context, true);
        return;
      }
      setState(() => _error = 'PIN 不正确，请重新输入');
      _watchCooldown();
    } catch (_) {
      if (mounted) setState(() => _error = '验证未完成，请重试');
    } finally {
      if (mounted) setState(() => _checking = false);
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final remaining = widget.lock.retryAfterSeconds;
    return AlertDialog(
      title: const Text('输入 PIN 确认'),
      content: TextField(
        controller: _controller,
        enabled: !_checking && remaining == 0,
        keyboardType: TextInputType.number,
        inputFormatters: [FilteringTextInputFormatter.digitsOnly],
        obscureText: true,
        autofocus: true,
        onSubmitted: (_) => _confirm(),
        onChanged: (_) {
          if (_error != null) setState(() => _error = null);
        },
        decoration: InputDecoration(
          labelText: 'PIN',
          border: const OutlineInputBorder(),
          errorMaxLines: 2,
          errorText: remaining > 0 ? '尝试过多，请 $remaining 秒后重试' : _error,
        ),
      ),
      actions: [
        TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('取消')),
        FilledButton(
          onPressed: _checking || remaining > 0 ? null : _confirm,
          child: Text(_checking
              ? '验证中…'
              : remaining > 0
                  ? '$remaining 秒后重试'
                  : '确认'),
        ),
      ],
    );
  }
}

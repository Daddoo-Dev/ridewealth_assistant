import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../services/trial_prompt_service.dart';
import '../theme/app_themes.dart';

Future<void> showTrialStartDialog(
  BuildContext context, {
  required TrialPromptCopy copy,
}) {
  return showDialog<void>(
    context: context,
    builder: (dialogContext) => _TrialStartDialog(copy: copy),
  );
}

class _TrialStartDialog extends StatefulWidget {
  const _TrialStartDialog({required this.copy});

  final TrialPromptCopy copy;

  @override
  State<_TrialStartDialog> createState() => _TrialStartDialogState();
}

class _TrialStartDialogState extends State<_TrialStartDialog> {
  bool _loading = false;
  String? _error;

  Future<void> _startTrial() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final active = await TrialPromptService.startTrial();
      if (!mounted) return;
      if (active) {
        Navigator.of(context).pop();
      } else {
        setState(() {
          _loading = false;
          _error = 'Purchase finished but access was not granted. Try Restore, or contact support.';
        });
      }
    } on PlatformException catch (e) {
      if (!mounted) return;
      if (TrialPromptService.isPurchaseCancelled(e)) {
        setState(() => _loading = false);
        return;
      }
      setState(() {
        _loading = false;
        _error = e.message ?? e.toString();
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = e.toString();
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(widget.copy.title),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(widget.copy.body, style: Theme.of(context).textTheme.bodyLarge),
            if (_error != null) ...[
              const SizedBox(height: 12),
              Text(_error!, style: AppThemes.errorText),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: _loading ? null : () => Navigator.of(context).pop(),
          child: const Text('Not now'),
        ),
        ElevatedButton(
          onPressed: _loading ? null : _startTrial,
          child: _loading
              ? const SizedBox(
                  height: 20,
                  width: 20,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : const Text('Start Free Trial'),
        ),
      ],
    );
  }
}

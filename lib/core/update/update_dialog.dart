import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../utils/external_url.dart';
import 'app_update.dart';

/// Shows the update prompt. Force updates cannot be closed; optional ones
/// can be postponed for this [AppVersionInfo.latestVersionCode].
Future<void> showUpdateDialog(
  BuildContext context,
  AppUpdatePrompt prompt, {
  AppUpdateChecker? checker,
}) {
  final force = prompt.kind == UpdateKind.force;
  return showDialog<void>(
    context: context,
    barrierDismissible: !force,
    builder: (dialogContext) => PopScope(
      canPop: !force,
      child: _UpdateDialog(
        prompt: prompt,
        checker: checker ?? AppUpdateChecker(),
      ),
    ),
  );
}

class _UpdateDialog extends ConsumerWidget {
  const _UpdateDialog({required this.prompt, required this.checker});

  final AppUpdatePrompt prompt;
  final AppUpdateChecker checker;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final force = prompt.kind == UpdateKind.force;
    return AlertDialog(
      key: ValueKey(force ? 'update-force' : 'update-optional'),
      title: Text(force ? '업데이트가 필요해요' : '새 버전이 있어요'),
      content: Text(prompt.info.displayMessage),
      actions: [
        if (!force)
          TextButton(
            key: const ValueKey('update-later'),
            onPressed: () async {
              final latest = prompt.info.latestVersionCode;
              if (latest != null) await checker.dismissOptional(latest);
              if (context.mounted) Navigator.of(context).pop();
            },
            child: const Text('나중에'),
          ),
        TextButton(
          key: const ValueKey('update-now'),
          onPressed: () async {
            final uri = Uri.tryParse(prompt.info.resolvedStoreUrl);
            if (uri == null) return;
            await ref.read(externalUrlLauncherProvider)(uri);
          },
          child: const Text('업데이트'),
        ),
      ],
    );
  }
}

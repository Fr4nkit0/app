import 'package:flutter/material.dart';

import 'package:app/core/theme/marilin_tokens.dart';
import 'package:app/features/history/domain/customer_history_failure.dart';

/// A small row under the customer's history telling how its download from
/// the server goes (S3): downloading, failed (with a retry) or offline.
class CustomerHistoryDownloadStatus extends StatelessWidget {
  const CustomerHistoryDownloadStatus.downloading({super.key})
    : _kind = _Kind.downloading,
      errorMessage = null,
      onRetry = null;

  const CustomerHistoryDownloadStatus.failed({
    super.key,
    required String this.errorMessage,
    required VoidCallback this.onRetry,
  }) : _kind = _Kind.failed;

  const CustomerHistoryDownloadStatus.offline({super.key})
    : _kind = _Kind.offline,
      errorMessage = null,
      onRetry = null;

  final _Kind _kind;
  final String? errorMessage;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) {
    final muted = context.marilin.textMuted;
    final colors = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: switch (_kind) {
        _Kind.downloading => Semantics(
          liveRegion: true,
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              const SizedBox.square(
                dimension: 16,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
              const SizedBox(width: 12),
              Text(
                'Descargando historial…',
                style: TextStyle(fontSize: 13, color: muted),
              ),
            ],
          ),
        ),
        _Kind.failed => Row(
          children: [
            Icon(Icons.error_outline, size: 20, color: colors.error),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                errorMessage!,
                style: TextStyle(fontSize: 13, color: colors.error),
              ),
            ),
            TextButton(onPressed: onRetry, child: const Text('Reintentar')),
          ],
        ),
        _Kind.offline => Row(
          children: [
            Icon(Icons.cloud_off_outlined, size: 18, color: muted),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                offlineHistoryMessage,
                style: TextStyle(fontSize: 13, color: muted),
              ),
            ),
          ],
        ),
      },
    );
  }
}

enum _Kind { downloading, failed, offline }

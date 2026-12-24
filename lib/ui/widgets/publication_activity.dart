import 'package:flutter/material.dart';
import '../../enhanced/download/publication_progress.dart';

/// Distinguish a measured transfer from progress within a publication phase.
class PublicationActivity extends StatelessWidget {
  const PublicationActivity(this.status, {super.key, this.progress});
  final String status;
  final double? progress;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final text = status.trim().isEmpty ? '正在处理，请稍候' : status;
    final phase = PublicationProgress.fraction(text);
    final value = phase ?? progress?.clamp(0.0, 1.0).toDouble();
    final label = phase != null || value == null
        ? text
        : '$text · ${(value * 100).round()}%';
    const pending = '本步完成，文件仍需核验和保存';
    final compact = MediaQuery.sizeOf(context).height < 480;
    return Semantics(
      container: true,
      liveRegion: true,
      label: phase == 1 ? '$label，$pending' : label,
      excludeSemantics: true,
      child: Material(
        color: colors.surfaceContainerHigh,
        borderRadius: BorderRadius.circular(16),
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight:
                MediaQuery.sizeOf(context).height * (compact ? 0.35 : 0.25),
          ),
          child: SingleChildScrollView(
            primary: false,
            child: Padding(
              padding: EdgeInsets.symmetric(
                vertical: compact ? 8 : 12,
                horizontal: 16,
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  LinearProgressIndicator(
                    value: value,
                    borderRadius: BorderRadius.circular(4),
                    color: colors.primary,
                    backgroundColor: colors.surfaceContainerHighest,
                  ),
                  const SizedBox(height: 8),
                  Text(
                    label,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: colors.onSurface,
                    ),
                  ),
                  if (phase == 1)
                    Text(
                      pending,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: colors.onSurfaceVariant,
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

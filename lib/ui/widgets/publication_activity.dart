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
    // A previously reported network fraction must never follow the task
    // into an indeterminate phase such as final readback or commit.
    final checking = text.startsWith('正在核验') || text.startsWith('核验成品');
    final publishing =
        checking ||
        text.startsWith('正在保存') ||
        text.startsWith('正在准备 EPUB') ||
        PublicationProgress.values.any((p) => text.startsWith(p.label));
    final value =
        phase ??
        (publishing || progress?.isFinite != true
            ? null
            : progress!.clamp(0.0, 1.0).toDouble());
    final label = phase != null || value == null
        ? text
        : '$text · ${(value * 100).round()}%';
    final pending = checking ? '章节已检查，仍需核验资源并保存文件' : '本步完成，文件仍需核验和保存';
    final wide =
        MediaQuery.sizeOf(context).width >= 600 &&
        MediaQuery.textScalerOf(context).scale(14) <= 21;
    final icon = checking
        ? Icons.fact_check_outlined
        : text.startsWith(PublicationProgress.stage.label)
        ? Icons.photo_library_outlined
        : Icons.menu_book_outlined;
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
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (wide && publishing) ...[
                        Icon(icon, size: 20, color: colors.primary),
                        const SizedBox(width: 8),
                      ],
                      Expanded(
                        child: Text(
                          label,
                          style: theme.textTheme.bodyMedium?.copyWith(
                            color: colors.onSurface,
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                      ),
                    ],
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

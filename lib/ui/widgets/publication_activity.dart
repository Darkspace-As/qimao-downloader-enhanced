import 'package:flutter/material.dart';

/// File generation has no known fraction. Only show percentages while
/// a measured transfer is progressing, and announce each phase once.
class PublicationActivity extends StatelessWidget {
  const PublicationActivity(this.status, {super.key, this.progress});
  final String status;
  final double? progress;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final value = progress?.clamp(0.0, 1.0).toDouble();
    final text = status.trim().isEmpty ? '正在处理，请稍候' : status;
    final label = value == null ? text : '$text · ${(value * 100).round()}%';
    return Semantics(
      container: true,
      liveRegion: true,
      label: label,
      excludeSemantics: true,
      child: Material(
        color: colors.surfaceContainerHigh,
        borderRadius: BorderRadius.circular(16),
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.sizeOf(context).height * 0.25,
          ),
          child: SingleChildScrollView(
            primary: false,
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 16),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    label,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: colors.onSurface,
                    ),
                  ),
                  const SizedBox(height: 10),
                  LinearProgressIndicator(
                    value: value,
                    borderRadius: BorderRadius.circular(4),
                    color: colors.primary,
                    backgroundColor: colors.surfaceContainerHighest,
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

import 'book_prompts.dart';
import 'package:flutter/material.dart';

/// The effective task budget is confirmed at the actual entry point.
Future<int?> chooseReviewTaskBudget(
  BuildContext context, {
  required int initial,
  required String title,
}) async {
  var selected = const [0, 100, 500, 1000].contains(initial) ? initial : 0;
  final answer = await showBookEditor(
    context,
    title,
    [
      BookField(
        '本次采集额度',
        style: 'choice',
        value: '$selected',
        choices: const {
          '0': '单轮 1000 次',
          '100': '连续 100 次',
          '500': '连续 500 次',
          '1000': '连续 1000 次',
        },
        help: '单轮最多 30 分钟。连续模式分批执行，最终仅导出一个文件。暂停时保留进度，网络中断或来源拒绝时停止联网，按部分导出设置处理。',
      ),
    ],
    message: '选择本任务新增网络请求总额度。仅使用来源允许的访问范围。',
    confirm: '确认并开始',
    fallback: () async {
      final result = await showDialog<int>(
        context: context,
        builder: (context) => StatefulBuilder(
          builder: (context, update) => AlertDialog(
            scrollable: true,
            insetPadding: const EdgeInsets.symmetric(
              horizontal: 16,
              vertical: 12,
            ),
            title: Text(title),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('选择本任务新增网络请求总额度。仅使用来源允许的访问范围。'),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final n in [0, 100, 500, 1000])
                      ChoiceChip(
                        key: ValueKey('review-budget-$n'),
                        label: Text(n == 0 ? '单轮 1000 次' : '连续 $n 次'),
                        selected: selected == n,
                        onSelected: (_) => update(() => selected = n),
                      ),
                  ],
                ),
                const SizedBox(height: 12),
                Text(
                  selected == 0
                      ? '单轮模式：最多1000次新增网络请求、30分钟，达到目标或预算后结束。'
                      : '连续模式：共 $selected 次，按批顺序执行，最终仅导出一个文件。暂停时保留进度；网络中断或来源拒绝时停止联网，按部分导出设置处理。',
                ),
              ],
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context),
                child: const Text('取消'),
              ),
              FilledButton(
                key: const ValueKey('confirm-review-budget'),
                onPressed: () => Navigator.pop(context, selected),
                child: const Text('确认并开始'),
              ),
            ],
          ),
        ),
      );
      return result == null ? null : ['$result'];
    },
  );
  return answer == null ? null : int.parse(answer.single);
}

import 'package:flutter/material.dart';

class FanqieNovelScreen extends StatelessWidget {
  const FanqieNovelScreen({super.key});
  @override
  Widget build(BuildContext context) => const Center(child: Column(mainAxisSize: MainAxisSize.min, children: [
    Text('番茄小说'), Text('在线搜索番茄小说（书名或 ID）'), Text('在线查询和文件导出需要原生端。'),
  ]));
}

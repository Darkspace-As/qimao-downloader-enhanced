import 'package:flutter/material.dart';

class FanqieNovelScreen extends StatelessWidget {
  const FanqieNovelScreen({super.key});
  @override
  Widget build(BuildContext context) => const Center(child: Column(mainAxisSize: MainAxisSize.min, children: [
    Text('番茄小说'), Text('导入番茄小说资料'), Text('本地导出需要原生文件系统。在线来源尚未接入。'),
  ]));
}

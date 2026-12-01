import 'package:flutter/material.dart';

class OfflineTaskPanel extends StatelessWidget {
  const OfflineTaskPanel({super.key});
  @override
  Widget build(BuildContext context) => const Padding(
    padding: EdgeInsets.only(top: 20),
    child: Text('本地持久化导出队列需要原生文件系统，Web 暂不支持。'),
  );
}

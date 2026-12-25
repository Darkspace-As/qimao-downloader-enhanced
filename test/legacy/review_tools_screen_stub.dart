import 'package:flutter/material.dart';

class ReviewToolsScreen extends StatelessWidget {
  const ReviewToolsScreen({super.key});

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('独立评论工具')),
    body: const SafeArea(child: Padding(
      padding: EdgeInsets.all(24),
      child: Text('在线来源尚未确认，当前仅用户导入。\n评论文件工具需要本地文件访问，请在 iOS、Android 或桌面客户端使用。评论异常不会影响原小说导出。'),
    )),
  );
}

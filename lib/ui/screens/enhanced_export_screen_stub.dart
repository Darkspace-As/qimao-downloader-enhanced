import 'package:flutter/material.dart';
import '../widgets/book_page_bar.dart';

class EnhancedExportScreen extends StatelessWidget {
  const EnhancedExportScreen({super.key});
  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: const BookPageBar('高级离线导出'),
    body: const SafeArea(child: Padding(
      padding: EdgeInsets.all(24),
      child: Text('高级离线导出需要本地文件与设置存储，请在 iOS、Android 或桌面客户端使用。原有功能不受影响。'),
    )),
  );
}

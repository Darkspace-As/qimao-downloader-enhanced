import 'package:flutter/material.dart';
import '../widgets/book_page_bar.dart';

class LibraryScreen extends StatelessWidget {
  const LibraryScreen({super.key});
  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: const BookPageBar('我的书库'),
    body: const Center(child: Text('本地 SQLite 书库需要原生文件系统，Web 暂不支持。')),
  );
}

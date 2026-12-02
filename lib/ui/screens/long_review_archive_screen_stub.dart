import 'package:flutter/material.dart';
class LongReviewArchiveScreen extends StatelessWidget {
  const LongReviewArchiveScreen({super.key});
  @override
  Widget build(BuildContext context)=>Scaffold(appBar:AppBar(title:const Text('评论临时处理区')),
    body:const Center(child:Text('此功能需要原生本地文件与 SQLite；Web 不支持。')));
}

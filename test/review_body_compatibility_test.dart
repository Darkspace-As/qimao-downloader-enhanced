import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:swiftcat_downloader/ui/screens/review_tools_body.dart';
void main() {
  final chapters = [{'id':'c1','content':'甲\r\n\r\n乙'}];
  test('离线导出id与评论工具bookId均可导入', () {
    for (final field in ['id','bookId']) {
      final body = ReviewToolsBody.parse(jsonEncode({field:'book','chapters':chapters}));
      expect(body.bookId,'book');
      expect(body.chapters['c1'],['甲','','乙']);
    }
  });
  test('两个书籍ID冲突不能错挂评论', () {
    expect(() => ReviewToolsBody.parse(jsonEncode({'id':'a','bookId':'b','chapters':chapters})),throwsFormatException);
  });
  test('同值ID兼容', () {
    expect(ReviewToolsBody.parse(jsonEncode({'id':'a','bookId':'a','chapters':chapters})).bookId,'a');
  });
}

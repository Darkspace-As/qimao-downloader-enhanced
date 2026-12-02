import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:swiftcat_downloader/enhanced/download/review_diagnostics.dart';

void main() {
  test('response diagnostics capture types but never raw values or credentials', () async {
    await ReviewDiagnostics.clear();
    ReviewDiagnostics.responseShape('/test', {'data': {
      'list': [{'content': 'PRIVATE_BODY', 'nickname': 'PRIVATE_NAME'}],
      'next_id': 'PRIVATE_CURSOR', 'token': 'PRIVATE_TOKEN',
      'pagination': {'next_cursor': 'PRIVATE_CURSOR', 'has_more': true},
      'fold_data': {'page_info': {'secret': 'PRIVATE_FOLD'}, 'next_cursor': 'PRIVATE_FOLD_CURSOR'},
      'time_zone': {'comment_list': [], 'next_id': 123},
    }}, 123);
    final log = await ReviewDiagnostics.read();
    expect(log, isNot(contains('PRIVATE_')));
    final entry = jsonDecode(log) as Map<String, dynamic>;
    expect(entry['list'], 'list(1)');
    expect(entry['next_id'], 'string');
    expect(entry['time_zone.cursor'], 'number');
    expect(entry['pagination.pagination'], {'next_cursor': 'string', 'has_more': 'boolean'});
    expect(entry['pagination.fold_data'], {'next_cursor': 'string', 'page_info': 'object'});
    await ReviewDiagnostics.clear();
    expect(await ReviewDiagnostics.read(), isEmpty);
  });
  test('TXT export preserves UTF-8 JSON lines and does not clear the log', () async {
    await ReviewDiagnostics.clear();
    expect(await ReviewDiagnostics.exportText(), isNull);
    ReviewDiagnostics.record('test', {'label': '中文诊断'});
    final file = (await ReviewDiagnostics.exportText(now: DateTime.utc(2026, 12, 2)))!;
    expect(file.fileName, 'bookisle-diagnostics-2026-12-02T00-00-00-000Z.txt');
    final value = utf8.decode(file.bytes);
    expect(value, '${await ReviewDiagnostics.read()}\n');
    expect(jsonDecode(value)['label'], '中文诊断');
    await ReviewDiagnostics.clear();
  });
  test('diagnostic buffer keeps only the newest 400 events', () async {
    await ReviewDiagnostics.clear();
    for (var i = 0; i < 405; i++) {
      ReviewDiagnostics.record('test', {'index': i});
    }
    final lines = (await ReviewDiagnostics.read()).split('\n');
    expect(lines.length, ReviewDiagnostics.limit);
    expect(jsonDecode(lines.first)['index'], 5);
    expect(jsonDecode(lines.last)['index'], 404);
    await ReviewDiagnostics.clear();
  });
}

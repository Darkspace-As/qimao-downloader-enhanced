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
      'time_zone': {'comment_list': [], 'next_id': 123},
    }}, 123);
    final log = await ReviewDiagnostics.read();
    expect(log, isNot(contains('PRIVATE_')));
    final entry = jsonDecode(log) as Map<String, dynamic>;
    expect(entry['list'], 'list(1)');
    expect(entry['next_id'], 'string');
    expect(entry['time_zone.cursor'], 'number');
    expect(entry['pagination.pagination'], {'next_cursor': 'string', 'has_more': 'boolean'});
    await ReviewDiagnostics.clear();
    expect(await ReviewDiagnostics.read(), isEmpty);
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

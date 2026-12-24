import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:swiftcat_downloader/enhanced/download/review_diagnostics.dart';

void main() {
  test('prior diagnostic rows are scrubbed on reload before export', () async {
    final dir = await Directory.systemTemp.createTemp('maofan-log-');
    addTearDown(() => dir.delete(recursive: true));
    final log = File(p.join(dir.path, 'review-diagnostics-v1.jsonl'));
    await log.writeAsString('PRIVATE_MALFORMED\n${jsonEncode({
      'event': 'collect.end', 'bookId': 'PRIVATE_ID', 'rows': 4,
      'paginationCandidates': ['next_PRIVATE:string'],
    })}');
    ReviewDiagnostics.configureDirectory(dir.path);
    final text = utf8.decode((await ReviewDiagnostics.exportText())!.bytes);
    expect(text, isNot(contains('PRIVATE')));
    expect(jsonDecode(text)['rows'], 4);
    expect(await log.readAsString(), isNot(contains('PRIVATE')));
  });
}

import 'dart:io';
import 'package:path/path.dart' as p;

/// Only discard files belonging to this operation. Unknown siblings, links
/// or subdirectories keep the entire directory intact.
Future<bool> cleanReviewStage(Directory dir) async {
  final kind = RegExp(
    r'^\.rc17-(merge|online)-[A-Za-z0-9_-]+$',
  ).firstMatch(p.basename(dir.path));
  if (kind == null ||
      await FileSystemEntity.type(dir.path, followLinks: false) !=
          FileSystemEntityType.directory) {
    return false;
  }
  final allowed = kind[1] == 'merge'
      ? const {'book.epub'}
      : const {
          'round.jsonl',
          'round.sqlite',
          'round.sqlite-wal',
          'round.sqlite-shm',
          'round.sqlite-journal',
        };
  final files = <File>[];
  await for (final child in dir.list(followLinks: false)) {
    if (child is! File || !allowed.contains(p.basename(child.path))) {
      return false;
    }
    files.add(child);
  }
  for (final file in files) {
    if (await FileSystemEntity.type(file.path, followLinks: false) !=
        FileSystemEntityType.file) {
      return false;
    }
    await file.delete();
  }
  await dir.delete();
  return true;
}

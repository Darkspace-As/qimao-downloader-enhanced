import 'dart:io';
import 'package:path/path.dart' as p;

/// Reclaim only our own expired staging directories, never finished books or
/// unknown contents. A crash can leave a pending file in Documents.
Future<int> purgeFanqieExportStaging(Directory parent, {DateTime? now}) =>
    _purge(parent, RegExp(r'^\.fanqie-export-[A-Za-z0-9_-]+$'), const {
      'review-photos.tmp',
      'output.epub',
      'output.txt',
    }, now);

Future<int> purgeEpubStaging(Directory parent, {DateTime? now}) => _purge(
  parent,
  RegExp(r'^\.epub-write-[A-Za-z0-9_-]+$'),
  const {'book.epub','review-photos.tmp'},
  now,
);

Future<int> _purge(
  Directory parent,
  RegExp name,
  Set<String> files,
  DateTime? now,
) async {
  if (await FileSystemEntity.type(parent.path, followLinks: false) !=
      FileSystemEntityType.directory) {
    return 0;
  }
  final cutoff = (now ?? DateTime.now()).subtract(const Duration(hours: 24));
  var removed = 0;
  await for (final entry in parent.list(followLinks: false)) {
    if (entry is! Directory || !name.hasMatch(p.basename(entry.path))) continue;
    if (!(await entry.stat()).modified.isBefore(cutoff)) continue;
    final children = await entry
        .list(followLinks: false)
        .take(files.length + 1)
        .toList();
    if (children.any(
      (child) => child is! File || !files.contains(p.basename(child.path)),
    )) {
      continue;
    }
    var fresh = false;
    for (final child in children) {
      if (!(await child.stat()).modified.isBefore(cutoff)) fresh = true;
    }
    if (fresh ||
        await FileSystemEntity.type(entry.path, followLinks: false) !=
            FileSystemEntityType.directory) {
      continue;
    }
    // Never recursively remove a directory, even after it was inspected.
    for (final child in children) {
      if (await FileSystemEntity.type(child.path, followLinks: false) !=
          FileSystemEntityType.file) {
        continue;
      }
      await child.delete();
    }
    await entry.delete();
    removed++;
  }
  return removed;
}

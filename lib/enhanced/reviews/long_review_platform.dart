import 'dart:io';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:sqflite/sqflite.dart' as mobile;
import 'package:sqflite_common_ffi/sqflite_ffi.dart' as desktop;
import 'long_review_store.dart';

Future<LongReviewStore> openTemporaryReviewStore(String path) async {
  if (Platform.isLinux || Platform.isWindows) {
    desktop.sqfliteFfiInit();
    return LongReviewStore.open(desktop.databaseFactoryFfi,path);
  }
  return LongReviewStore.open(mobile.databaseFactory,path);
}

Future<LongReviewStore>? _store;
Future<LongReviewStore> openLongReviewStore() => _store ??= _open();
Future<LongReviewStore> _open() async {
  try {
    final root = await getApplicationSupportDirectory();
    await root.create(recursive:true);
    final path = p.join(root.path,'long-reviews-v1.sqlite');
    if (Platform.isLinux || Platform.isWindows) {
      desktop.sqfliteFfiInit();
      return await LongReviewStore.open(desktop.databaseFactoryFfi,path);
    }
    return await LongReviewStore.open(mobile.databaseFactory,path);
  } catch (_) { _store = null; rethrow; }
}

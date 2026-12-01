// SSLA v1.0 or later; non-commercial. Added 2026-12-01.
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:sqflite/sqflite.dart' as mobile;
import 'package:sqflite_common_ffi/sqflite_ffi.dart' as desktop;

import 'library_store.dart';

Future<LibraryStore> openLocalLibrary() async {
  final support = await getApplicationSupportDirectory();
  await support.create(recursive: true);
  final path = p.join(support.path, 'library-v1.sqlite');
  if (Platform.isWindows || Platform.isLinux) {
    desktop.sqfliteFfiInit();
    return LibraryStore.open(desktop.databaseFactoryFfi, path);
  }
  return LibraryStore.open(mobile.databaseFactory, path);
}

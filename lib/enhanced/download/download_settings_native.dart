import 'dart:convert';
import 'dart:io';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'download_epub.dart';

class DownloadSettings {
  static Future<File> _file(Directory? supportDirectory) async {
    final root = supportDirectory ?? await getApplicationSupportDirectory();
    await root.create(recursive: true);
    return File(p.join(root.path, 'download-epub-settings-v1.json'));
  }

  static Future<DownloadEpubOptions> load({Directory? supportDirectory}) async {
    final file = await _file(supportDirectory);
    if (!await file.exists()) return const DownloadEpubOptions();
    if (await file.length() > 400000) throw const FormatException('下载设置文件过大');
    final raw = jsonDecode(await file.readAsString()) as Map<String, dynamic>;
    return DownloadEpubOptions.fromJson(raw);
  }

  static Future<void> save(DownloadEpubOptions options, {Directory? supportDirectory}) async {
    options.validate();
    final file = await _file(supportDirectory);
    final temp = File('${file.path}.tmp');
    await temp.writeAsString(jsonEncode(options.toJson()), flush: true);
    await temp.rename(file.path);
  }
}

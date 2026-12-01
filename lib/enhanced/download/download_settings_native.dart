import 'dart:convert';
import 'dart:io';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'download_epub.dart';

class DownloadSettings {
  static Future<File> _reviewConsentFile(Directory? supportDirectory) async {
    final root = supportDirectory ?? await getApplicationSupportDirectory();
    await root.create(recursive: true);
    return File(p.join(root.path, 'review-consent-v1.json'));
  }
  static Future<bool> loadReviewConsent({Directory? supportDirectory}) async {
    final file = await _reviewConsentFile(supportDirectory);
    if (!await file.exists() || await file.length() > 128) return false;
    try {
      final raw = jsonDecode(await file.readAsString());
      return raw is Map && raw['version'] == 1 && raw['authorized'] == true;
    } catch (_) { return false; }
  }
  static Future<void> saveReviewConsent(bool value, {Directory? supportDirectory}) async {
    final file = await _reviewConsentFile(supportDirectory);
    final temp = File('${file.path}.tmp');
    await temp.writeAsString(jsonEncode({'version': 1, 'authorized': value}), flush: true);
    await temp.rename(file.path);
  }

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

  static Future<File> _metadataFile(String bookId, Directory? supportDirectory) async {
    final bytes = utf8.encode(bookId);
    if (bytes.isEmpty || bytes.length > 120) throw ArgumentError('书籍 ID 无效');
    final root = supportDirectory ?? await getApplicationSupportDirectory();
    final directory = await Directory(p.join(root.path, 'book-metadata-v1')).create(recursive: true);
    return File(p.join(directory.path, '${base64Url.encode(bytes)}.json'));
  }

  static Future<Map<String, String>> loadBookMetadata(String bookId, {Directory? supportDirectory}) async {
    final file = await _metadataFile(bookId, supportDirectory);
    if (!await file.exists()) return {};
    if (await file.length() > 4096) throw const FormatException('书籍资料过大');
    final raw = jsonDecode(await file.readAsString()) as Map<String, dynamic>;
    return _validatedMetadata(raw);
  }

  static Map<String, String> _validatedMetadata(Map<String, dynamic> raw) {
    final result = <String, String>{};
    for (final entry in {'category': 80, 'publishedDate': 40, 'publicationStatus': 40, 'titleTags': 2048}.entries) {
      final value = raw[entry.key];
      if (value == null) continue;
      if (value is! String || value.length > entry.value) throw ArgumentError('无效书籍资料');
      if (entry.key == 'titleTags') {
        const DownloadEpubOptions().withBookTags('validate', value);
      }
      if (value.trim().isNotEmpty) result[entry.key] = value.trim();
    }
    return result;
  }

  static Future<void> saveBookMetadata(String bookId, Map<String, String> metadata, {Directory? supportDirectory}) async {
    final file = await _metadataFile(bookId, supportDirectory);
    final temp = File('${file.path}.tmp');
    await temp.writeAsString(jsonEncode(_validatedMetadata(metadata)), flush: true);
    await temp.rename(file.path);
  }
}

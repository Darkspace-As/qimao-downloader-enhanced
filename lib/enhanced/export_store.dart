import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:crypto/crypto.dart';
import 'epub_configuration.dart';
import 'package:path/path.dart' as p;
import 'txt_exporter.dart';

/// Native-only storage adapter. Keep it out of Web imports.
/// The caller supplies an app-private directory, never an arbitrary backup path.
class ExportStore {
  final Directory directory;
  ExportStore(this.directory);
  Future<TxtConfiguration> loadTxt() async {
    final file = File(p.join(directory.path, 'txt-settings-v1.json'));
    if (!await file.exists()) return const TxtConfiguration();
    final value = jsonDecode(await file.readAsString());
    if (value is! Map<String, dynamic>) throw const FormatException('导出配置损坏');
    return TxtConfiguration.fromJson(value);
  }
  Future<void> saveTxt(TxtConfiguration config) async {
    config.validate();
    await directory.create(recursive: true);
    final staging = await directory.createTemp('settings-');
    try {
      final file = File(p.join(staging.path, 'settings.json'));
      await file.writeAsString(jsonEncode(config.toJson()), flush: true);
      // Same-volume rename is atomic on iOS/POSIX. Existing Windows targets
      // may reject replacement; propagate the error rather than delete settings.
      await file.rename(p.join(directory.path, 'txt-settings-v1.json'));
    } finally {
      await staging.delete(recursive: true);
    }
  }
  Future<Map<String, dynamic>?> _loadJson(String name) async {
    final file = File(p.join(directory.path, name));
    if (!await file.exists()) return null;
    final data = jsonDecode(await file.readAsString());
    if (data is! Map<String, dynamic>) throw const FormatException('设置文件损坏');
    return data;
  }
  Future<void> _saveBytes(String name, List<int> bytes) async {
    await directory.create(recursive: true);
    final staging = await directory.createTemp('pending-');
    try {
      final file = File(p.join(staging.path, 'data'));
      await file.writeAsBytes(bytes, flush: true);
      await file.rename(p.join(directory.path, name));
    } finally { await staging.delete(recursive: true); }
  }
  Future<EpubConfiguration> loadEpub() async {
    final value = await _loadJson('epub-settings-v1.json');
    if (value == null) return const EpubConfiguration();
    if (value['version'] != 1 || value['configuration'] is! Map<String, dynamic>) {
      throw const FormatException('EPUB设置版本不支持');
    }
    return EpubConfiguration.fromJson(value['configuration'] as Map<String, dynamic>);
  }
  Future<void> saveEpub(EpubConfiguration config) async {
    config.validate();
    await _saveBytes('epub-settings-v1.json', utf8.encode(jsonEncode({'version':1,'configuration':config.toJson()})));
  }
  Future<Map<String, dynamic>> loadPreferences() async {
    final value = await _loadJson('export-preferences-v1.json');
    if (value == null) return {};
    if (value['version'] != 1 || value['values'] is! Map<String, dynamic>) {
      throw const FormatException('导出偏好版本不支持');
    }
    return value['values'] as Map<String, dynamic>;
  }
  Future<void> savePreferences(Map<String, dynamic> values) => _saveBytes(
    'export-preferences-v1.json', utf8.encode(jsonEncode({'version':1,'values':values})));

  String _coverName(String id) => 'cover-${sha256.convert(utf8.encode(id))}.bin';
  void _validateCover(List<int> bytes) {
    if (bytes.length > 20 * 1024 * 1024) throw ArgumentError('封面不能超过20MB');
    final png = bytes.length >= 24 && bytes[0] == 137 && bytes[1] == 80 && bytes[2] == 78 && bytes[3] == 71 && bytes[4] == 13 && bytes[5] == 10 && bytes[6] == 26 && bytes[7] == 10;
    // Basic framing only; full decode is performed by optimizeCover in the UI.
    // Reject truncated SOI-only data, without pretending this validates pixels.
    final jpg = bytes.length >= 16 && bytes[0] == 255 && bytes[1] == 216 &&
      bytes[2] == 255 && bytes[bytes.length - 2] == 255 && bytes.last == 217;
    if (!png && !jpg) throw const FormatException('封面仅支持PNG/JPEG图片');
  }
  Future<void> saveCover(String bookId, List<int> bytes) async {
    if (bookId.trim().isEmpty) throw ArgumentError('书籍ID不能为空');
    _validateCover(bytes);
    await _saveBytes(_coverName(bookId), bytes);
  }
  Future<Uint8List?> _readCover(String name) async {
    final file = File(p.join(directory.path, name));
    if (!await file.exists()) return null;
    final bytes = await file.readAsBytes();
    _validateCover(bytes);
    return bytes;
  }
  Future<Uint8List?> loadCover(String bookId) => _readCover(_coverName(bookId));
  Future<void> setDefaultCover(List<int> bytes) async {
    _validateCover(bytes);
    await _saveBytes('default-cover.bin', bytes);
  }
  Future<Uint8List?> loadDefaultCover() => _readCover('default-cover.bin');
  Future<void> removeCover(String bookId) async {
    final file = File(p.join(directory.path, _coverName(bookId)));
    if (await file.exists()) await file.delete();
  }
  /// Each export uses a unique directory, so previous user files are untouched.
  Future<Directory> writeExport(Map<String, List<int>> files) async {
    if (files.isEmpty) throw ArgumentError('没有导出文件');
    final seen = <String>{};
    for (final name in files.keys) {
      if (name.isEmpty || name.trim() != name || name.endsWith('.') ||
          utf8.encode(name).length > 240 ||
          RegExp(r'[\x00-\x1f\x7f/\\:*?"<>|]').hasMatch(name) ||
          RegExp(r'^(CON|PRN|AUX|NUL|COM[1-9]|LPT[1-9])(?:\.|$)', caseSensitive: false).hasMatch(name) ||
          !seen.add(name.toLowerCase()) ||
          name != p.basename(name) || name.contains('\\') || name == '.' || name == '..') {
        throw ArgumentError('非法导出文件名');
      }
    }
    await directory.create(recursive: true);
    final target = await directory.createTemp('export-');
    try {
      for (final entry in files.entries) {
        await File(p.join(target.path, entry.key)).writeAsBytes(entry.value, flush: true);
      }
      return target;
    } catch (_) {
      await target.delete(recursive: true);
      rethrow;
    }
  }
}

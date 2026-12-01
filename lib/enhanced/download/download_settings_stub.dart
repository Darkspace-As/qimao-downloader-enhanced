import 'download_epub.dart';

class DownloadSettings {
  static DownloadEpubOptions _value = const DownloadEpubOptions();
  static Future<DownloadEpubOptions> load() async => _value;
  static Future<void> save(DownloadEpubOptions options) async {
    _value = DownloadEpubOptions.fromJson(options.toJson());
  }

  static final _metadata = <String, Map<String, String>>{};
  static Future<Map<String, String>> loadBookMetadata(String id) async => Map.of(_metadata[id] ?? {});
  static Future<void> saveBookMetadata(String id, Map<String, String> values) async {
    _metadata[id] = Map.fromEntries(values.entries.where((e) => e.value.trim().isNotEmpty));
  }
}

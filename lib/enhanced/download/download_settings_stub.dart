import 'download_epub.dart';

class DownloadSettings {
  static DownloadEpubOptions _value = const DownloadEpubOptions();
  static Future<DownloadEpubOptions> load() async => _value;
  static Future<void> save(DownloadEpubOptions options) async {
    _value = DownloadEpubOptions.fromJson(options.toJson());
  }
}

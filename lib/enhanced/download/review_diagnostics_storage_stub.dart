void configureDirectory(String path) {}
String _log = '';
Future<String> readLog() async => _log;
Future<void> writeLog(String value) async { _log = value; }

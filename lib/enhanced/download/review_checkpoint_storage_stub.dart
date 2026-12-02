final _memory = <String, String>{};
void configureDirectory(String path, {bool useFfi = false}) {}
bool get persistentPages => false;
Future<String?> readStoredPage(String scope, String id) async => null;
Future<int> storedPageCount(String scope) async => 0;
Future<bool> writeStoredPage(String scope, String id, String payload) async => throw UnsupportedError('persistent storage unavailable');
Future<bool> discardStoredPage(String scope, String id) async => false;
Future<String?> read(String key) async => _memory[key];
Future<void> write(String key, String value) async {
  _memory.remove(key);
  _memory[key] = value;
  while (_memory.length > 4) { _memory.remove(_memory.keys.first); }
}
Future<void> clearScopes(Iterable<String> scopes) async { for(final key in scopes) { _memory.remove(key); } }
Future<void> clearAll() async { _memory.clear(); }

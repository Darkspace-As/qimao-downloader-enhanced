final _memory = <String, String>{};
void configureDirectory(String path) {}
Future<String?> read(String key) async => _memory[key];
Future<void> write(String key, String value) async {
  _memory.remove(key);
  _memory[key] = value;
  while (_memory.length > 4) { _memory.remove(_memory.keys.first); }
}
Future<void> clearAll() async { _memory.clear(); }

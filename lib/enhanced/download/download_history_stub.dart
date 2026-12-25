class DownloadHistory {
  static Future<Map<String,dynamic>> readRecord(String id)async=>throw UnsupportedError('Web history unavailable');
  static Future<String> begin(Map<String, dynamic> record) async => '';
  static Future<void> update(String id, Map<String, dynamic> record) async {}
  static Future<List<Map<String, dynamic>>> list({bool includeOutput = false}) async => [];
  static Future<String?> existingPath(String id) async => null;
  static Future<String?> verifiedPath(String id) async => null;
  static Future<bool> recoverPreparedOutput(String id) async => false;
  static Future<void> removeRecord(String id) async => throw UnsupportedError('Web history unavailable');
  static Future<void> deleteOutput(String id) async => throw UnsupportedError('Web history unavailable');
  static Future<void> deleteOutputAndRecord(String id) async => throw UnsupportedError('Web history unavailable');
  static Future<String?> outputModified(String path) async => null;
  static Future<int?> outputBytes(String path) async => null;
}

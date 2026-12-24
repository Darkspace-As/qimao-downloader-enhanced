import 'dart:io';
import 'package:flutter/foundation.dart' show kIsWeb, defaultTargetPlatform, TargetPlatform;
import 'package:flutter/services.dart';
import '../enhanced/download/review_diagnostics.dart';

/// iOS uses a system-managed background file transfer, while local parsing
/// and EPUB generation still require a live Flutter process.
class IosBookTransfer {
  static const _channel = MethodChannel('lingmao/book_transfer');
  static bool get supported => !kIsWeb && defaultTargetPlatform == TargetPlatform.iOS;
  static void Function(int, int)? _progress;
  /// File URLs stay native. A cancellation is final, only an unavailable
  /// bridge should fall back to the existing bounded byte-based save dialog.
  static Future<bool?> exportCopy(String path) async {
    if (!supported) return null;
    try {
      return await _channel.invokeMethod<bool>('exportCopy', {'path': path});
    } on MissingPluginException {
      return null;
    }
  }

  static Future<void> begin() async {
    if (!supported) return;
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'progress' && call.arguments is Map) {
        final args = call.arguments as Map;
        if (args['received'] is int && args['total'] is int) {
          _progress?.call(args['received'] as int, args['total'] as int);
        }
      } else if (call.method == 'executionExpired') {
        ReviewDiagnostics.record('background.executionExpired', {});
      }
    });
    try { await _channel.invokeMethod<void>('begin'); } catch (_) {}
  }
  static Future<void> end() async {
    if (!supported) return;
    try { await _channel.invokeMethod<void>('end'); } catch (_) {}
    _channel.setMethodCallHandler(null);
  }
  static Future<void> download(String url, String path, void Function(int, int) progress) async {
    _progress = progress;
    try {
      ReviewDiagnostics.record('background.transferStart', {});
      final result = await _channel.invokeMethod<String>('download', {'url': url});
      if (result == null || result.isEmpty) throw StateError('后台文件传输未完成');
      final nativeFile = File(result);
      if (!await nativeFile.exists() || await nativeFile.length() == 0) throw StateError('后台文件不存在或为空');
      try {
        await nativeFile.copy(path);
        ReviewDiagnostics.record('background.transferComplete', {'bytes': await File(path).length()});
      } finally {
        // The bridge returns a file in its own unique workspace; remove only
        // that file and the now-empty directory, never recursively.
        try { await nativeFile.delete(); await nativeFile.parent.delete(); } catch (_) {}
      }
    } on PlatformException catch (error) {
      const codes = {'invalid', 'invalid_path', 'workspace_unavailable', 'transfer_failed', 'unavailable'};
      ReviewDiagnostics.record('background.transferFailed', {'kind': 'platform', 'code': codes.contains(error.code) ? error.code : 'other'});
      rethrow;
    } catch (error) {
      ReviewDiagnostics.record('background.transferFailed', {'kind': error.runtimeType.toString()});
      rethrow;
    } finally { _progress = null; }
  }
}

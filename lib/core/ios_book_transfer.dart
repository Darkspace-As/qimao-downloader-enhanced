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
      final result = await _channel.invokeMethod<String>('download', {'url': url, 'path': path});
      if (result == null || !await File(path).exists()) throw StateError('后台文件传输未完成');
      ReviewDiagnostics.record('background.transferComplete', {'bytes': await File(path).length()});
    } catch (_) {
      ReviewDiagnostics.record('background.transferFailed', {});
      rethrow;
    } finally { _progress = null; }
  }
}

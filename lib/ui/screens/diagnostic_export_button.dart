import 'dart:io' show File, FileSystemEntity, FileSystemEntityType, Platform;
import 'dart:typed_data';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import '../../enhanced/download/review_diagnostics.dart';

/// User-initiated export. No upload, no automatic sharing, no raw error strings.
class DiagnosticExportButton extends StatefulWidget {
  const DiagnosticExportButton({super.key, this.enabled = true});
  final bool enabled;
  @override
  State<DiagnosticExportButton> createState() => _DiagnosticExportButtonState();
}

class _DiagnosticExportButtonState extends State<DiagnosticExportButton> {
  bool _busy = false;
  void _notify(String text) {
    if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
  }
  Future<void> _export() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final data = await ReviewDiagnostics.exportText();
      if (!mounted) return;
      if (data == null) {
        _notify('暂无诊断日志可导出');
        return;
      }
      final bytes = Uint8List.fromList(data.bytes);
      final target = await FilePicker.platform.saveFile(
        dialogTitle: '保存诊断日志',
        fileName: data.fileName,
        type: FileType.custom,
        allowedExtensions: const ['txt'],
        bytes: bytes,
      );
      if (target == null) return;
      if (!kIsWeb && !Platform.isIOS && !Platform.isAndroid) {
        if (await FileSystemEntity.type(target, followLinks: false) != FileSystemEntityType.notFound) {
          _notify('目标文件已存在，请使用新文件名');
          return;
        }
        await File(target).writeAsBytes(bytes, flush: true);
      }
      _notify('诊断日志已导出为 TXT');
    } catch (_) {
      _notify('导出失败，请重试或使用复制全部日志');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }
  @override
  Widget build(BuildContext context) => OutlinedButton.icon(
    onPressed: _busy || !widget.enabled ? null : _export,
    icon: const Icon(Icons.download_outlined),
    label: Text(_busy ? '正在导出日志…' : '导出诊断日志（TXT）'),
  );
}

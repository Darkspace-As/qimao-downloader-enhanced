import 'package:archive/archive.dart';
import '../epub_zip.dart';

/// A two-pass view of a large publication. Retain only the resources needed
/// for random lookups. Chapter readers live for one iteration, including
/// when the review appendix precedes the chapters. Never expose a partial
/// archive as a complete one to an external consumer.
class EpubDocuments {
  EpubDocuments(
    this._input, {
    required this.maxExpanded,
    required this.maxDocument,
  }) {
    for (final header in _headers()) {
      final name = header.filename;
      if (!_names.add(name)) throw StateError('原 EPUB 资源重名');
      if (_chapter.hasMatch(name)) {
        chapters++;
      } else {
        resources.addFile(entry(header));
      }
    }
    if (_names.length != _directory.totalCentralDirectoryEntries ||
        _names.isEmpty) {
      throw StateError('原 EPUB 目录不完整');
    }
  }
  static T inspect<T>(
    EpubData data,
    int chapters,
    T Function(Archive, EpubDocuments?) visit, {
    required int maxExpanded,
    required int maxDocument,
  }) {
    if (chapters < 256) return data.inspect((archive) => visit(archive, null));
    final input = data.open();
    try {
      final stream = EpubDocuments(
        input,
        maxExpanded: maxExpanded,
        maxDocument: maxDocument,
      );
      return visit(stream.resources, stream);
    } finally {
      input.closeSync();
    }
  }

  final InputStream _input;
  final int maxExpanded, maxDocument;
  final resources = Archive();
  final _directory = ZipDirectory();
  final _names = EpubZipNames();
  static final _chapter = RegExp(r'^EPUB/text/chapter-\d+\.xhtml$');
  int chapters = 0;

  bool contains(String name) => _names.contains(name);

  Iterable<ZipFileHeader> _headers() sync* {
    var expanded = 0;
    for (final h in _directory.headers(_input, verify: true)) {
      expanded += h.uncompressedSize;
      if (expanded > maxExpanded ||
          (h.filename.endsWith('.xhtml') && h.uncompressedSize > maxDocument)) {
        throw StateError('原 EPUB 解压容量或评论章节超限');
      }
      yield h;
    }
  }

  static ArchiveFile entry(ZipFileHeader header) {
    final raw = header.file!;
    if (raw.filename != header.filename ||
        raw.uncompressedSize != header.uncompressedSize ||
        raw.crc32 != header.crc32) {
      throw StateError('ZIP 资源头不一致');
    }
    raw.verify = true;
    raw.throwOnError = true;
    return ArchiveFile.file(raw.filename, raw.uncompressedSize, raw);
  }

  Iterable<ArchiveFile> consume() sync* {
    for (final h in _headers()) {
      if (!_names.remove(h.filename)) throw StateError('核验期间目录改变');
      if (_chapter.hasMatch(h.filename) || h.filename == 'EPUB/reviews.xhtml') {
        yield entry(h);
      }
    }
    if (_names.isNotEmpty) throw StateError('未核验完整目录');
  }
}

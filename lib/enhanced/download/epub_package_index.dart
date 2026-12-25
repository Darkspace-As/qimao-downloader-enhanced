import 'dart:collection';
import 'dart:convert';
import 'package:xml/xml_events.dart';
import '../epub_zip.dart' show EpubZipNames;

class _Events implements Sink<List<XmlEvent>> {
  final batch = <XmlEvent>[];
  @override
  void add(List<XmlEvent> data) => batch.addAll(data);
  @override
  void close() {}
}

// Keep one annotator across chunks. Cut only after an ASCII '>' so a
// multibyte character or an XML entity cannot straddle two UTF-8 decodes.
// The decoder carries unfinished markup, including comments and CDATA.
Iterable<XmlEvent> _events(List<int> bytes) sync* {
  const block = 8192;
  final output = _Events();
  final parser = XmlEventDecoder(
    validateDocument: true,
    validateNesting: true,
    withParent: true,
  ).startChunkedConversion(output);
  var start = 0;
  while (start < bytes.length) {
    var end = (start + block).clamp(0, bytes.length);
    while (end < bytes.length && bytes[end - 1] != 62) {
      end++;
    }
    // A BOM is only a signature at byte zero. Keep embedded U+FEFF.
    final prefix =
        start != 0 &&
            end - start >= 3 &&
            bytes[start] == 239 &&
            bytes[start + 1] == 187 &&
            bytes[start + 2] == 191
        ? '\ufeff'
        : '';
    parser.add(prefix + const Utf8Decoder().convert(bytes, start, end));
    yield* output.batch;
    output.batch.clear();
    start = end;
  }
  parser.close();
  yield* output.batch;
}

// The built-in writer emits a contiguous prefix of chapter-N identifiers
// paired with text/chapter-N.xhtml. Two counters can represent its manifest
// and consumed spine without retaining thousands of strings. All other
// entries, including noncanonical aliases, stay in the exact lookup tables.
class _Manifest extends UnmodifiableMapBase<String, String> {
  static const xhtml = 'application/xhtml+xml';
  final other = <String, String>{};
  int chapters = 0;

  bool hasNumber(String value, String prefix, String suffix) {
    final n = EpubZipNames.chapterNumber(value, start: prefix, suffix: suffix);
    return n > 0 && n <= chapters;
  }

  @override
  String? operator [](Object? path) =>
      path is String && hasNumber(path, 'text/chapter-', '.xhtml')
      ? xhtml
      : other[path];

  @override
  bool containsKey(Object? key) => this[key] != null;

  @override
  Iterable<String> get keys sync* {
    yield* other.keys;
    for (var n = 1; n <= chapters; n++) {
      yield 'text/chapter-$n.xhtml';
    }
  }
}

/// A single OPF pass for the app's ordinary and incremental publications.
/// The temporary ID table is released before chapter verification starts.
class EpubPackageIndex {
  EpubPackageIndex._(
    this.media,
    this.identifier,
    this.description,
    this.chapterCount,
    this.reviewsAfterChapter,
  );

  final Map<String, String> media;
  final String identifier, description;
  final int chapterCount;
  final int? reviewsAfterChapter;

  static String? _attribute(XmlStartElementEvent element, String name) {
    for (final a in element.attributes) {
      if (a.name == name) return a.value;
    }
    return null;
  }

  static EpubPackageIndex parse(String xml) => _parse(
    parseEvents(
      xml,
      validateDocument: true,
      validateNesting: true,
      withParent: true,
    ),
  );
  static EpubPackageIndex fromBytes(List<int> xml) => _parse(_events(xml));

  static EpubPackageIndex _parse(Iterable<XmlEvent> events) {
    final media = _Manifest();
    // A consumed id remains reserved for duplicate detection. Release its
    // destination and avoid a second set of every spine id.
    final paths = <String, String?>{};
    var chapters = 0, manifests = 0, spines = 0;
    var foundId = false, foundDescription = false;
    int? reviewsAfter;
    final identifier = StringBuffer(), description = StringBuffer();
    StringBuffer? capture;
    for (final event in events) {
      if (event is XmlStartElementEvent) {
        final parent = event.parent?.localName;
        final name = event.localName;
        if (parent == null) {
          if (name != 'package' ||
              _attribute(event, 'unique-identifier') != 'book-id') {
            throw StateError('书籍身份标识无效');
          }
        } else if (parent == 'package' && name == 'manifest') {
          manifests++;
        } else if (parent == 'package' && name == 'spine') {
          spines++;
        } else if (parent == 'manifest' && name == 'item') {
          final id = _attribute(event, 'id');
          final path = _attribute(event, 'href');
          final mime = _attribute(event, 'media-type');
          if (id == null ||
              id.isEmpty ||
              path == null ||
              path.isEmpty ||
              mime == null ||
              mime.isEmpty ||
              paths.containsKey(id) ||
              media.hasNumber(id, 'chapter-', '') ||
              media.containsKey(path)) {
            throw StateError('清单资源缺失或重复');
          }
          if (media.chapters < 65535 &&
              mime == _Manifest.xhtml &&
              id == 'chapter-${media.chapters + 1}' &&
              path == 'text/$id.xhtml') {
            media.chapters++;
          } else {
            media.other[path] = mime == _Manifest.xhtml
                ? _Manifest.xhtml
                : mime;
            paths[id] = path;
          }
        } else if (parent == 'spine' && name == 'itemref') {
          final id = _attribute(event, 'idref');
          if (chapters < media.chapters && id == 'chapter-${chapters + 1}') {
            chapters++;
            continue;
          }
          final path = paths[id];
          if (id == null ||
              path == null ||
              media[path] != 'application/xhtml+xml') {
            throw StateError('书脊资源重复或不存在');
          }
          paths[id] = null;
          if (path.startsWith('text/chapter-')) {
            chapters++;
            if (path != 'text/chapter-$chapters.xhtml') {
              throw StateError('书脊章节顺序不一致');
            }
          }
          if (path == 'reviews.xhtml') reviewsAfter = chapters;
        } else if (parent == 'metadata' &&
            name == 'identifier' &&
            _attribute(event, 'id') == 'book-id') {
          if (foundId) throw StateError('书籍身份重复');
          foundId = true;
          if (!event.isSelfClosing) capture = identifier;
        } else if (parent == 'metadata' &&
            name == 'description' &&
            !foundDescription) {
          foundDescription = true;
          if (!event.isSelfClosing) capture = description;
        }
      } else if (capture != null) {
        if (event is XmlTextEvent) capture.write(event.value);
        if (event is XmlCDATAEvent) capture.write(event.value);
        if (event is XmlEndElementEvent &&
            event.parent?.parent?.localName == 'metadata') {
          capture = null;
        }
      }
    }
    if (manifests != 1 ||
        spines != 1 ||
        !foundId ||
        identifier.isEmpty ||
        media['nav.xhtml'] != 'application/xhtml+xml' ||
        media.chapters +
                media.other.keys
                    .where((k) => k.startsWith('text/chapter-'))
                    .length !=
            chapters ||
        media.containsKey('reviews.xhtml') != (reviewsAfter != null)) {
      throw StateError('书籍元数据、清单或书脊不完整');
    }
    return EpubPackageIndex._(
      media,
      identifier.toString(),
      description.toString(),
      chapters,
      reviewsAfter,
    );
  }

  void verifyContents(int count, bool reviews) {
    if (chapterCount != count || (reviewsAfterChapter != null) != reviews) {
      throw StateError('章节或书评与书脊不一致');
    }
  }

  void verifyNavigation(String xml) => _verifyNavigation(
    parseEvents(
      xml,
      validateDocument: true,
      validateNesting: true,
      withParent: true,
    ),
  );
  void verifyNavigationBytes(List<int> xml) => _verifyNavigation(_events(xml));

  void _verifyNavigation(Iterable<XmlEvent> events) {
    var chapters = 0, contents = 0;
    int? reviewsAfter;
    XmlStartElementEvent? toc;
    XmlStartElementEvent? previousItem;
    for (final event in events) {
      if (event is XmlEndElementEvent && identical(event.parent, toc)) {
        toc = null;
      }
      if (event is! XmlStartElementEvent) continue;
      if (event.localName == 'nav' && _attribute(event, 'epub:type') == 'toc') {
        contents++;
        if (!event.isSelfClosing) toc = event;
      }
      if (toc == null || event.localName != 'a') continue;
      final path = _attribute(event, 'href');
      if (path == null || media[path] != 'application/xhtml+xml') {
        throw StateError('目录链接与清单不一致');
      }
      if (path == 'reviews.xhtml') {
        if (reviewsAfter != null) throw StateError('目录重复列出书评');
        reviewsAfter = chapters;
      } else if (path.startsWith('text/chapter-')) {
        // A volume link and its first nested chapter share a destination.
        if (previousItem != null &&
            path == 'text/chapter-$chapters.xhtml' &&
            identical(event.parent?.parent?.parent, previousItem)) {
          previousItem = null;
          continue;
        }
        chapters++;
        if (path != 'text/chapter-$chapters.xhtml') {
          throw StateError('目录章节顺序不一致');
        }
        previousItem = event.parent;
      }
    }
    if (contents != 1 ||
        chapters != chapterCount ||
        reviewsAfter != reviewsAfterChapter) {
      throw StateError('目录与书脊不一致');
    }
  }
}

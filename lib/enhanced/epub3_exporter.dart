import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:xml/xml.dart';
import 'epub_configuration.dart';
import 'epub_zip.dart';
import 'epub_title_page.dart';
export 'epub_title_page.dart';
export 'epub_configuration.dart';

// Used exclusively by the ZIP writer and review renderer, which request
// content once per pass. Public buildArchive still returns eager entries.
class _ChapterEntry extends ArchiveFile {
  _ChapterEntry(String path, this.render) : super(path, 0, const []);
  final String Function() render;
  @override
  Uint8List get content => utf8.encode(render());
}

/// Only for app-generated indexes. Keep the insertion points at the time
/// of serialization, so adding reviews never reparses a book-sized tree.
/// The original entry is immutable and can still be used for rollback.
class EpubIndexEntry extends ArchiveFile {
  EpubIndexEntry._(String name, this._start, this._front, this._chapters, this._end)
      : super(name, 0, const []);

  final String _start, _front, _chapters, _end;

  @override
  Uint8List get content => utf8.encode('$_start$_front$_chapters$_end');

  ArchiveFile withReviews(Iterable<XmlElement> assets, XmlElement? reference,
      {required bool beforeChapters}) {
    final result = StringBuffer(_start);
    for (final asset in assets) {
      result.write(asset.toXmlString());
    }
    result.write(_front);
    if (reference != null && beforeChapters) result.write(reference);
    result.write(_chapters);
    if (reference != null && !beforeChapters) result.write(reference);
    result.write(_end);
    return ArchiveFile.string(name, result.toString());
  }
}

// A typed copy must not silently wrap invalid integers into a valid header.
Uint8List? _imageCopy(List<int>? bytes) {
  if (bytes == null || (bytes is! Uint8List && bytes.any((b) => b < 0 || b > 255))) return null;
  return Uint8List.fromList(bytes).asUnmodifiableView();
}

/// Local encoded PNG/JPEG bytes, never URLs, paths or base64 strings.
/// Dimensions are optional positive pixel dimensions supplied as a pair.
class EpubIllustration {
  final List<int>? _bytes;
  final EpubImageRef? storage;
  List<int> get bytes => _bytes ?? storage!.read();
  int get byteLength => _bytes?.length ?? storage!.length;
  final String alt;
  final int? width, height;
  EpubIllustration({required List<int> bytes, this.alt = '',
    this.width, this.height}) : _bytes = _imageCopy(bytes) ?? const [], storage = null;

  EpubIllustration.stored(EpubImageRef ref, {this.alt = '', this.width, this.height})
      : _bytes = null, storage = ref;
  // The decoder owns its fresh typed buffer. External callers supplying
  // mutable bytes still go through the copying constructor.
  EpubIllustration.fromBase64(String encoded, {this.alt = ''})
      : _bytes = base64Decode(encoded).asUnmodifiableView(),
        storage = null, width = null, height = null;
  EpubIllustration._shared(this._bytes, this.storage, this.alt, this.width, this.height);

  /// Repeated references can share immutable pixels but have different labels.
  EpubIllustration withMetadata(String label, int? w, int? h) =>
      alt == label && width == w && height == h
          ? this
          : EpubIllustration._shared(_bytes, storage, label, w, h);
}


/// Plain text only: content is never interpreted as HTML.
class EpubChapter {
  final String id;
  final String title;
  final String content;
  /// Consecutive chapters of the same nonblank volume form a nav group.
  final String? volume;
  final DateTime? updated;
  /// Appended after text in list order. Do not mutate the supplied list.
  final List<EpubIllustration> illustrations;

  const EpubChapter({
    required this.id,
    required this.title,
    required this.content,
    this.volume, this.updated, this.illustrations = const [],
  });
}

class EpubBook {
  final String identifier;
  final String title;
  final String author;
  final String language;

  /// Optional plain-text synopsis. Null or blank omits dc:description.
  final String? description;
  final String? copyright;
  final Map<String, String> infoFields;
  final EpubTitlePageOptions? titlePage;
  final Map<String, String> titlePageMetadata;
  final bool includeCoverPage, groupVolumes;
  final List<EpubChapter> chapters;

  /// Optional encoded image bytes, not a path or a data URI.
  final List<int>? coverBytes;

  EpubBook({
    required this.identifier,
    required this.title,
    required this.author,
    required List<EpubChapter> chapters,
    this.language = 'zh-CN',
    this.description,
    this.copyright,
    Map<String, String> infoFields = const {},
    this.titlePage, this.includeCoverPage = true, this.groupVolumes = true,
    Map<String, String> titlePageMetadata = const {},
    List<int>? coverBytes,
  }) : titlePageMetadata = Map.unmodifiable(titlePageMetadata),
       infoFields = Map.unmodifiable(infoFields),
       chapters = List.unmodifiable(chapters),
       coverBytes = _imageCopy(coverBytes);
}

/// In-memory EPUB 3 exporter. No Flutter, filesystem or network dependency.
/// Invalid required text/empty chapters/duplicate IDs throw ArgumentError.
/// Missing or unrecognized covers are omitted without failing the export.
class Epub3Exporter {
  static const _xhtml = 'http://www.w3.org/1999/xhtml';
  static const _epub = 'http://www.idpf.org/2007/ops';

  static const stylesheet = '''
@charset "UTF-8";
body { font-family: serif; font-size: 16px; line-height: 1.8; margin: 5%; text-align: start; overflow-wrap: anywhere; }
h1 { font-size: 1.5em; line-height: 1.4; text-align: center; margin: 1.5em 0; }
p { text-indent: 2em; margin: 0.5em 0; white-space: pre-wrap; orphans: 2; widows: 2; }
nav ol { padding-left: 1.5em; }
nav li { margin: 0.6em 0; }
a { text-decoration: none; }
.cover { text-align: center; }
.cover img { max-width: 100%; max-height: 95vh; width: auto; height: auto; object-fit: contain; }
.illustration { text-align: center; margin: 1em 0; }
.illustration img { max-width: 100%; height: auto; object-fit: contain; }
.chapter { break-before: page; page-break-before: always; }
.updated, .volume-title { text-indent: 0; }
''';

  /// [css] replaces the default stylesheet verbatim, including when empty.
  /// CSS syntax and external resource references are the caller's responsibility.
  /// Explicit CSS takes precedence over generated typography, not content flags.
  /// Omitting configuration retains [stylesheet]; otherwise appends config CSS.
  /// This method performs no filesystem or network access.
  Uint8List export(EpubBook book, {
    DateTime? modified,
    String? css,
    EpubConfiguration? configuration,
  }) {
    return memoryEpub(entries(book, modified: modified, css: css, configuration: configuration)).bytes;
  }

  /// Assemble the publication before ZIP compression. The review exporter
  /// modifies separate entries and keeps this archive available for rollback.
  Archive buildArchive(EpubBook book, {
    bool deferChapters = false,
    DateTime? modified,
    String? css,
    EpubConfiguration? configuration,
  }) {
    final result = Archive();
    for (final entry in entries(book, modified: modified, css: css,
        configuration: configuration, deferChapters: deferChapters, retainIndexes: true)) {
      result.addFile(entry);
    }
    return result;
  }

  /// Ordinary downloads can feed the writer directly. Only the front matter
  /// and serialized indexes survive the chapter loop.
  Iterable<ArchiveFile> entries(EpubBook book, {
    bool deferChapters = true,
    bool retainIndexes = false,
    DateTime? modified,
    String? css,
    EpubConfiguration? configuration,
  }) sync* {
    final time = (modified ?? DateTime.now()).toUtc();
    final seconds = time.millisecondsSinceEpoch ~/ 1000;
    for (final entry in _entries(book, time, css, configuration, deferChapters, retainIndexes)) {
      entry.lastModTime = seconds;
      yield entry;
    }
  }

  Iterable<ArchiveFile> _entries(EpubBook book, DateTime time, String? css,
      EpubConfiguration? configuration, bool deferChapters, bool retainIndexes) sync* {
    final config = configuration ?? const EpubConfiguration();
    config.validate();
    _required(book.identifier, 'identifier');
    _required(book.title, 'title');
    _required(book.author, 'author');
    _required(book.language, 'language');
    if (book.description != null) {
      _validateXml(book.description!, 'description');
    }
    if (book.copyright != null) _validateXml(book.copyright!, 'copyright');
    if (book.chapters.isEmpty) {
      throw ArgumentError('At least one non-empty chapter is required.');
    }
    final ids = <String>{};
    for (final chapter in book.chapters) {
      _required(chapter.id, 'chapter.id');
      _required(chapter.title, 'chapter.title');
      _required(chapter.content, 'chapter.content');
      if (chapter.volume != null) _validateXml(chapter.volume!, 'volume');
      if (config.showIllustrations) {
        for (final image in chapter.illustrations) {
          _validateXml(image.alt, 'illustration.alt');
          if (image.storage == null && epubImageExtension(image.bytes) == null) {
            throw ArgumentError('Illustrations require local PNG/JPEG bytes');
          }
          if ((image.width == null) != (image.height == null) ||
              (image.width != null && (image.width! <= 0 || image.height! <= 0))) {
            throw ArgumentError('Illustration dimensions must be positive pairs');
          }
        }
      }
      if (!ids.add(chapter.id.trim())) {
        throw ArgumentError('Duplicate chapter ID: ${chapter.id}');
      }
    }

    final timestamp = '${time.toIso8601String().split('.').first}Z';
    final cover = book.coverBytes;
    final extension = epubImageExtension(cover);
    final archive = Archive();
    // archive 4.0.7: noCompress sets compression = CompressionType.none.
    // Setting compressionLevel to 0 alone would still use ZIP method DEFLATE.
    final mime = utf8.encode('application/epub+zip');
    archive.addFile(ArchiveFile.noCompress('mimetype', mime.length, mime));
    void addText(String path, String value) {
      archive.addFile(ArchiveFile.string(path, value));
    }

    addText('META-INF/container.xml', _document(_element('container', {
      'xmlns': 'urn:oasis:names:tc:opendocument:xmlns:container',
      'version': '1.0',
    }, [
      _element('rootfiles', {}, [
        _element('rootfile', {
          'full-path': 'EPUB/package.opf',
          'media-type': 'application/oebps-package+xml',
        }),
      ]),
    ])));
    addText('EPUB/styles/book.css', css ??
        (configuration == null ? stylesheet : '$stylesheet\n${config.toCss()}'));

    // Retain serialized entries instead of three complete XML trees.
    final manifest = StringBuffer()
      ..write(_item('nav', 'nav.xhtml', 'application/xhtml+xml', 'nav'))
      ..write(_item('css', 'styles/book.css', 'text/css'));
    final spine = StringBuffer();
    final links = StringBuffer();
    final titlePage = book.titlePage;
    final titleEnabled = titlePage != null && titlePage.enabled;
    final imagePath = extension == null ? null : 'images/cover.$extension';
    if (titleEnabled) {
      titlePage.validate();
      manifest.write(_item('title-page', 'title-page.xhtml', 'application/xhtml+xml'));
      manifest.write(_item('title-page-css', 'styles/title-page.css', 'text/css'));
      spine.write(_element('itemref', {'idref': 'title-page', if(titlePage.fixedLayout)'properties': 'rendition:layout-pre-paginated rendition:spread-none'}));
      if (titlePage.showInContents) {
        links.write(_element('li', {}, [_element('a', {'href': 'title-page.xhtml'}, [XmlText('扉页')])]));
      }
      addText('EPUB/styles/title-page.css', titlePage.fixedLayout
        ? _titlePageCss(titlePage.layout, titlePage.style) : _flowTitlePageCss(titlePage.layout,titlePage.style));
      addText('EPUB/title-page.xhtml', _buildTitlePage(book, titlePage, imagePath));
    }
    if (imagePath != null && (book.includeCoverPage || (titleEnabled && titlePage.showCover))) {
      archive.addFile(ArchiveFile.bytes('EPUB/$imagePath', cover!));
      manifest.write(_item('cover-image', imagePath,
          extension == 'png' ? 'image/png' : 'image/jpeg', 'cover-image'));
      if (book.includeCoverPage) {
      manifest.write(_item('cover-page', 'cover.xhtml', 'application/xhtml+xml'));
      spine.write(_element('itemref', {'idref': 'cover-page'}));
      addText('EPUB/cover.xhtml', _page(book, book.title, [
        _element('section', {'class': 'cover', 'epub:type': 'cover'}, [
          _element('img', {'src': imagePath, 'alt': book.title}),
        ]),
      ]));
      }
    }

    void addFrontMatter(String id, String title, String value) {
      manifest.write(_item(id, '$id.xhtml', 'application/xhtml+xml'));
      spine.write(_element('itemref', {'idref': id}));
      addText('EPUB/$id.xhtml', _page(book, title, [
        _element('h1', {}, [XmlText(title)]),
        _element('p', {}, [XmlText(value)]),
      ]));
    }
    if (book.infoFields.isNotEmpty) {
      if (extension != null && book.includeCoverPage) {
        links.write(_element('li', {}, [_element('a', {'href': 'cover.xhtml'}, [XmlText('封面')])]));
      }
      for (final field in book.infoFields.entries) {
        _validateXml(field.key, 'info key');
        _validateXml(field.value, 'info value');
      }
      manifest.write(_item('book-info', 'info.xhtml', 'application/xhtml+xml'));
      spine.write(_element('itemref', {'idref': 'book-info'}));
      addText('EPUB/info.xhtml', _page(book, '书籍信息', [
        _element('h1', {}, [XmlText('书籍信息')]),
        for (final field in book.infoFields.entries)
          _element('p', {'class': 'no-indent'}, [XmlText('${field.key}：${field.value}')]),
        if (config.showDescription && book.description != null && book.description!.trim().isNotEmpty) ...[
          _element('h2', {}, [XmlText('简介')]),
          for (final paragraph in book.description!.split('\n'))
            _element('p', {'class': 'no-indent'}, [XmlText(paragraph)]),
        ],
      ]));
      links.write(_element('li', {}, [_element('a', {'href': 'info.xhtml'}, [XmlText('书籍信息')])]));
    } else if (config.showDescription && book.description != null && book.description!.trim().isNotEmpty) {
      addFrontMatter('description', '简介', book.description!);
    }
    if (config.showCopyright && book.copyright != null && book.copyright!.trim().isNotEmpty) {
      addFrontMatter('copyright', '版权', book.copyright!);
    }
    yield* archive.files;
    final spineFront = spine.toString(), linksFront = links.toString();
    spine.clear();
    links.clear();
    // Stream each index in complete XML fragments. A review archive keeps
    // compact edit points across passes instead of retaining all chunks.
    final manifestParts = <Uint8List>[], spineParts = <Uint8List>[], navParts = <Uint8List>[];
    void flush(StringBuffer text, List<Uint8List> parts) {
      if (text.length < 4096) return;
      parts.add(utf8.encode(text.toString()));
      text.clear();
    }
    ArchiveFile index(String name, String start, String front, StringBuffer chapters,
        String end, List<Uint8List> parts, {bool package = false}) {
      if (retainIndexes) {
        final file = EpubIndexEntry._(name, package ? '$start$manifest' : start, front,
            chapters.toString(), end);
        return deferChapters ? file : ArchiveFile.bytes(name, file.content);
      }
      final bytes = BytesBuilder(copy: false)..add(utf8.encode(start));
      if (package) {
        for (final part in manifestParts) {
          bytes.add(part);
        }
        bytes.add(utf8.encode(manifest.toString()));
      }
      bytes.add(utf8.encode(front));
      for (final part in parts) {
        bytes.add(part);
      }
      bytes.add(utf8.encode(chapters.toString()));
      bytes.add(utf8.encode(end));
      return ArchiveFile.bytes(name, bytes.takeBytes());
    }
    String? previousVolume;
    var volumeOpen = false;
    for (var i = 0; i < book.chapters.length; i++) {
      final chapter = book.chapters[i];
      // Do not use caller IDs as XML IDs or paths (may contain Chinese, /, &).
      final id = 'chapter-${i + 1}';
      final href = 'text/$id.xhtml';
      // id and href are generated only from the integer chapter position.
      manifest.write('<item id="$id" href="$href" media-type="application/xhtml+xml"/>');
      spine.write('<itemref idref="$id"/>');
      final volume = chapter.volume?.trim();
      final group = volume == null || volume.isEmpty ? null : volume;
      final title = config.formatTitle(chapter.title, i + 1, group);
      _required(title, 'formatted chapter title');
      final newVolume = group != null && group != previousVolume;
      if (volumeOpen && group != previousVolume) {
        links.write('</ol></li>');
        volumeOpen = false;
      }
      if (book.groupVolumes && newVolume) {
        links.write('<li><a href="$href">${defaultEntityMapping.encodeText(group)}</a><ol>');
        volumeOpen = true;
      }
      links.write('<li><a href="$href">${defaultEntityMapping.encodeText(title)}</a></li>');
      previousVolume = group;
      final images = <XmlNode>[];
      if (config.showIllustrations) {
        for (var j = 0; j < chapter.illustrations.length; j++) {
          final image = chapter.illustrations[j];
          final ref = deferChapters ? image.storage : null;
          final ext = ref == null ? epubImageExtension(image.bytes)! : ref.png ? 'png' : 'jpg';
          final imageId = 'illustration-${i + 1}-${j + 1}';
          final path = 'images/$imageId.$ext';
          yield ref == null
              ? ArchiveFile.bytes('EPUB/$path', image.bytes)
              : StoredPhotoEntry('EPUB/$path', ref);
          manifest.write(_item(imageId, path,
              ext == 'png' ? 'image/png' : 'image/jpeg'));
          images.add(_element('figure', {'class': 'illustration'}, [
            _element('img', {
              'src': '../$path', 'alt': image.alt,
              if (image.width != null) 'width': '${image.width}',
              if (image.height != null) 'height': '${image.height}',
              'style': 'max-width:100%;height:auto;object-fit:contain',
            }),
          ]));
        }
      }
      String renderChapter() {
        final page = _startPage(book, title, '../styles/book.css')
          ..write('<section class="chapter">');
        if (config.showVolumeTitle && newVolume) {
          page.write('<h2 class="volume-title">${defaultEntityMapping.encodeText(group)}</h2>');
        }
        page.write('<h1>${defaultEntityMapping.encodeText(title)}</h1>');
        if (config.showUpdated && chapter.updated != null) {
          page.write('<p class="updated">更新时间：${chapter.updated!.toUtc().toIso8601String()}</p>');
        }
        // Preserve empty paragraphs and consume CRLF as a single separator.
        final text = chapter.content;
        var start = 0;
        var escape = false;
        void paragraph(int end) {
          final line = text.substring(start, end);
          page
            ..write('<p>')
            ..write(escape ? defaultEntityMapping.encodeText(line) : line)
            ..write('</p>');
          escape = false;
        }
        for (var j = 0; j < text.length; j++) {
          final c = text.codeUnitAt(j);
          if (c != 10 && c != 13) {
            // Feed markup delimiters (including ]]>), C0 and C1 controls to
            // the same XML encoder. Ordinary prose needs no second scan.
            if (c == 38 || c == 60 || c == 62 || c < 32 ||
                (c >= 127 && c <= 159)) {
              escape = true;
            }
            continue;
          }
          paragraph(j);
          if (c == 13 && j + 1 < text.length && text.codeUnitAt(j + 1) == 10) {
            j++;
          }
          start = j + 1;
        }
        paragraph(text.length);
        for (final image in images) {
          page.write(image.toXmlString());
        }
        return (page..write('</section></body></html>')).toString();
      }
      if (!retainIndexes) {
        flush(manifest, manifestParts);
        flush(spine, spineParts);
        flush(links, navParts);
      }
      if (deferChapters) {
        yield _ChapterEntry('EPUB/$href', renderChapter);
      } else {
        yield ArchiveFile.string('EPUB/$href', renderChapter());
      }
    }
    if (volumeOpen) links.write('</ol></li>');
    final nav = _startPage(book, '目录', 'styles/book.css')
      ..write('<nav epub:type="toc" id="toc"><h1>目录</h1><ol>');
    yield index('EPUB/nav.xhtml', nav.toString(), linksFront,
        links, '</ol></nav></body></html>', navParts);
    final metadata =
      _element('metadata', {'xmlns:dc': 'http://purl.org/dc/elements/1.1/'}, [
        _element('dc:identifier', {'id': 'book-id'}, [XmlText(book.identifier)]),
        _element('dc:title', {}, [XmlText(book.title)]),
        _element('dc:creator', {}, [XmlText(book.author)]),
        _element('dc:language', {}, [XmlText(book.language)]),
        if (config.showDescription && book.description != null && book.description!.trim().isNotEmpty)
          _element('dc:description', {}, [XmlText(book.description!)]),
        if (config.showCopyright && book.copyright != null && book.copyright!.trim().isNotEmpty)
          _element('dc:rights', {}, [XmlText(book.copyright!)]),
        _element('meta', {'property': 'dcterms:modified'}, [XmlText(timestamp)]),
      ]);
    yield index('EPUB/package.opf',
        '$_declaration<package xmlns="http://www.idpf.org/2007/opf" '
        'version="3.0" unique-identifier="book-id">$metadata<manifest>',
        '</manifest><spine>$spineFront', spine, '</spine></package>', spineParts, package: true);
  }


  static String _buildTitlePage(EpubBook book, EpubTitlePageOptions options, String? imagePath) {
    String render(String text) => options.render(text, title: book.title, author: book.author);
    final layout = options.layout;
    XmlElement paragraph(String text, String css) {
      _validateXml(text, 'title page');
      return _element('p', {'class': css}, [XmlText(options.fixedLayout ? layout.fit(text, css) : text)]);
    }
    final fields = book.titlePageMetadata.entries.where((e) => e.value.trim().isNotEmpty).toList();
    return _page(book, '扉页', [
      _element('section', {'class': 'title-page ${options.style.name}', 'epub:type': 'titlepage'}, [
        if (options.showPlatform && options.platform.trim().isNotEmpty)
          _element('div', {'class': 'platform'}, [paragraph(render(options.platform), 'platform-label')]),
        if (options.showCover && imagePath != null)
          _element('div', {'class': 'title-cover'}, [_element('img', {'src': imagePath, 'alt': book.title})]),
        _element('h1', {}, [XmlText(options.fixedLayout ? layout.fit(book.title, 'title') : book.title)]),
        paragraph(book.author, 'author'),
        if(options.showMetadata && fields.isNotEmpty && !options.fixedLayout)
          _element('div',{'class':'metadata'},[
            for(final field in fields)_element('div',{'class':'meta-cell'},[
              paragraph(field.value,'meta-value'),paragraph(field.key,'meta-label'),
            ]),
          ]),
        if (options.showMetadata && fields.isNotEmpty && options.fixedLayout)
          _element('div', {'class': 'metadata'}, [
            _element('div', {'class': 'meta-row'}, [
              for (final field in fields) _element('div', {'class': 'meta-cell'}, [paragraph(field.value, 'meta-value')]),
            ]),
            _element('div', {'class': 'meta-row'}, [
              for (final field in fields) _element('div', {'class': 'meta-cell'}, [paragraph(field.key, 'meta-label')]),
            ]),
          ]),
        if (options.showMessage && (options.message.trim().isNotEmpty || options.signature.trim().isNotEmpty))
          _element('div', {'class': 'message'}, [
            if (options.message.trim().isNotEmpty) paragraph(render(options.message), 'message-text'),
            if (options.signature.trim().isNotEmpty) paragraph(render(options.signature), 'signature'),
          ]),
        if (options.showFooter && (options.footer1.trim().isNotEmpty || options.footer2.trim().isNotEmpty))
          _element('div', {'class': 'footer'}, [
            if (options.footer1.trim().isNotEmpty) paragraph(render(options.footer1), 'footer-line'),
            if (options.footer2.trim().isNotEmpty) paragraph(render(options.footer2), 'footer-line'),
          ]),
      ]),
    ], cssHref: 'styles/title-page.css', fixedViewport: options.fixedLayout);
  }

  // An EPUB with even one fixed item is read-only in the BookCraft editor.
  // Flow mode keeps full text, scalable type and normal document order.
  static String _flowTitlePageCss(TitlePageLayout l,TitlePageStyle style) {
    String em(String key)=>(l[key]/18).toStringAsFixed(3);
    return """
body { margin: 0; padding: 0; font-family: sans-serif; line-height: 1.55; }
.title-page { text-align: center; margin: 1em auto; padding: 0 6%; max-width: 34em; overflow-wrap: break-word; }
.title-page p { text-indent: 0; margin: 0.25em 0; }
.platform-label { font-size: ${em('platformSize')}em; font-weight: 600; }
.title-cover { margin: 1em auto; }
.title-cover img { display: block; margin: auto; width: 10em; max-width: 65%; height: auto; }
.title-page h1 { font-size: ${em('titleSize')}em; font-weight: ${l.cssWeight('title')}; margin: 0.5em 0; }
.author { font-size: ${em('authorSize')}em; font-weight: ${l.cssWeight('author')}; }
.metadata { margin: 1em auto; }
.meta-cell { display: inline-block; max-width: 100%; padding: 0.25em 0.6em; break-inside: avoid; }
.meta-value { font-size: ${em('valueSize')}em; font-weight: ${l.cssWeight('meta-value')}; }
.meta-label { font-size: ${em('labelSize')}em; font-weight: ${l.cssWeight('meta-label')}; }
.message { margin: 1.5em auto; }
.message::before, .message::after { content: ""; display: block; margin: 0.8em auto; }
.message::before { width: ${l['topLineLength']}%; border-top: ${l['topLineWidth']}px ${l.lineStyle('top',style)} ${l.lineColor('top')}; }
.message::after { width: ${l['bottomLineLength']}%; border-top: ${l['bottomLineWidth']}px ${l.lineStyle('bottom',style)} ${l.lineColor('bottom')}; }
.message-text { text-align: left; font-size: ${em('messageSize')}em; font-weight: ${l.cssWeight('message-text')}; }
.signature { text-align: right; font-size: ${em('signatureSize')}em; font-weight: ${l.cssWeight('signature')}; }
.footer-line { text-align: ${l.footerAlignment}; font-size: ${em('footerSize')}em; font-weight: ${l.cssWeight('footer-line')}; }
""";
  }

  // Fixed mode is kept for existing projects and single-page typography.
  // Fixed pixel typography is isolated from the body stylesheet.
  static String _titlePageCss(TitlePageLayout l, TitlePageStyle template) => '''
html, body { width: 600px; height: 1300px; margin: 0; padding: 0; }
body { font-family: sans-serif; color: #292929; background: #ffffff; font-size: 18px; line-height: 1.25; }
.title-page { position: relative; width: 600px; height: 1300px; text-align: center; }
.title-page p { text-indent: 0; margin: 0; white-space: normal; overflow-wrap: break-word; overflow: hidden; }
.platform { position: absolute; top: ${l.platformTop}px; left: 60px; width: 480px; }
.platform-label { color: #8d5149; font-size: ${l['platformSize']}px; font-weight: 600; max-height: 2.5em; }
.title-cover { position: absolute; top: ${l.coverTop}px; left: 203px; width: 194px; height: 260px; }
.title-cover img { width: 100%; height: 100%; object-fit: contain; }
.title-page h1 { position: absolute; top: ${l.titleTop}px; left: 48px; width: 504px; font-size: ${l['titleSize']}px; font-weight: ${l.cssWeight('title')}; line-height: 1.25; margin: 0; overflow-wrap: break-word; overflow: hidden; max-height: 80px; }
.author { position: absolute; top: ${l.authorTop}px; left: 48px; width: 504px; font-size: ${l['authorSize']}px; font-weight: ${l.cssWeight('author')}; max-height: 2.5em; }
.metadata { position: absolute; top: ${l.metadataTop}px; left: 36px; width: 528px; display: table; table-layout: fixed; }
.meta-row { display: table-row; }
.meta-cell { display: table-cell; vertical-align: middle; padding: 0 7px; }
.meta-value { font-size: ${l['valueSize']}px; font-weight: ${l.cssWeight('meta-value')}; line-height: 1.25; max-height: 2.5em; }
.meta-label { color: #555; font-size: ${l['labelSize']}px; font-weight: ${l.cssWeight('meta-label')}; margin-top: 7px !important; max-height: 2.5em; }
.message { position: absolute; top: ${l.messageTop}px; left: 75px; width: 450px; box-sizing: border-box; max-height: ${l['messageHeight']}px; overflow: hidden; padding: 14px 0; }
.message-text { text-align: left; font-size: ${l['messageSize']}px; font-weight: ${l.cssWeight('message-text')}; max-height: ${l.messageLines * 1.25}em; }
.signature { text-align: right; font-size: ${l['signatureSize']}px; font-weight: ${l.cssWeight('signature')}; max-height: 2.5em; margin-top: 12px !important; }
.footer { position: absolute; top: ${l.footerTop}px; left: 48px; width: 504px; font-size: ${l['footerSize']}px; line-height: 1.25; }
.footer-line { text-align: ${l.footerAlignment}; font-weight: ${l.cssWeight('footer-line')}; margin-bottom: 6px !important; max-height: 2.5em; }
.message::before, .message::after { content: ""; display: block; position: absolute; left: 50%; transform: translateX(-50%); }
.message::before { top: 0; width: ${l['topLineLength']}%; border-top: ${l['topLineWidth']}px ${l.lineStyle('top', template)} ${l.lineColor('top')}; }
.message::after { bottom: 0; width: ${l['bottomLineLength']}%; border-top: ${l['bottomLineWidth']}px ${l.lineStyle('bottom', template)} ${l.lineColor('bottom')}; }
.minimal .platform-label { color: #555; }
''';

  static XmlElement _element(String name, Map<String, String> attributes,
      [List<XmlNode> children = const []]) => XmlElement(
        XmlName.fromString(name),
        attributes.entries.map((e) =>
            XmlAttribute(XmlName.fromString(e.key), e.value)).toList(),
        children,
      );

  static XmlElement _item(String id, String href, String media,
      [String? properties]) => _element('item', {
        'id': id, 'href': href, 'media-type': media,
        'properties': ?properties,
      });

  static const _declaration = '<?xml version="1.0" encoding="UTF-8"?>';

  static StringBuffer _startPage(EpubBook book, String title, String css) {
    final lang = defaultEntityMapping.encodeAttributeValueWithQuotes(
      book.language, XmlAttributeType.DOUBLE_QUOTE,
    );
    return StringBuffer('$_declaration<html xmlns="$_xhtml" xmlns:epub="$_epub" '
        'lang=$lang xml:lang=$lang><head><title>${defaultEntityMapping.encodeText(title)}</title>'
        '<link rel="stylesheet" type="text/css" href="$css"/></head><body>');
  }

  static String _document(XmlElement root) => XmlDocument([
    XmlProcessing('xml', 'version="1.0" encoding="UTF-8"'), root,
  ]).toXmlString();

  static String _page(EpubBook book, String title, List<XmlNode> body,
      {String cssHref = 'styles/book.css', bool fixedViewport = false}) => _document(_element('html', {
    'xmlns': _xhtml, 'xmlns:epub': _epub,
    'lang': book.language, 'xml:lang': book.language,
  }, [
    _element('head', {}, [
      _element('title', {}, [XmlText(title)]),
      if (fixedViewport) _element('meta', {'name': 'viewport', 'content': 'width=600,height=${EpubTitlePageOptions.canvasHeight}'}),
      _element('link', {'rel': 'stylesheet', 'type': 'text/css', 'href': cssHref}),
    ]),
    _element('body', {}, body),
  ]));

  static void _required(String value, String field) {
    if (value.trim().isEmpty) throw ArgumentError('$field must not be empty.');
    _validateXml(value, field);
  }

  static void _validateXml(String value, String field) {
    // XML 1.0 Char production, including supplementary Chinese/emoji.
    for (final rune in value.runes) {
      if (!(rune == 9 || rune == 10 || rune == 13 ||
          (rune >= 0x20 && rune <= 0xd7ff) ||
          (rune >= 0xe000 && rune <= 0xfffd) ||
          (rune >= 0x10000 && rune <= 0x10ffff))) {
        throw ArgumentError('$field contains an invalid XML 1.0 character.');
      }
    }
  }
}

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
    return encodeEpubZip(buildArchive(book, modified: modified, css: css, configuration: configuration, deferChapters: true));
  }

  /// Assemble the publication before ZIP compression. The review exporter
  /// modifies separate entries and keeps this archive available for rollback.
  Archive buildArchive(EpubBook book, {
    bool deferChapters = false,
    DateTime? modified,
    String? css,
    EpubConfiguration? configuration,
  }) {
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
          if (_coverExtension(image.bytes) == null) {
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

    final time = (modified ?? DateTime.now()).toUtc();
    final timestamp = '${time.toIso8601String().split('.').first}Z';
    final cover = book.coverBytes;
    final extension = _coverExtension(cover);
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

    final manifest = <XmlNode>[
      _item('nav', 'nav.xhtml', 'application/xhtml+xml', 'nav'),
      _item('css', 'styles/book.css', 'text/css'),
    ];
    final spine = <XmlNode>[];
    final links = <XmlNode>[];
    final titlePage = book.titlePage;
    final titleEnabled = titlePage != null && titlePage.enabled;
    final imagePath = extension == null ? null : 'images/cover.$extension';
    if (titleEnabled) {
      titlePage.validate();
      manifest.add(_item('title-page', 'title-page.xhtml', 'application/xhtml+xml'));
      manifest.add(_item('title-page-css', 'styles/title-page.css', 'text/css'));
      spine.add(_element('itemref', {'idref': 'title-page', 'properties': 'rendition:layout-pre-paginated rendition:spread-none'}));
      if (titlePage.showInContents) {
        links.add(_element('li', {}, [_element('a', {'href': 'title-page.xhtml'}, [XmlText('扉页')])]));
      }
      addText('EPUB/styles/title-page.css', _titlePageCss(titlePage.layout, titlePage.style));
      addText('EPUB/title-page.xhtml', _buildTitlePage(book, titlePage, imagePath));
    }
    if (imagePath != null && (book.includeCoverPage || (titleEnabled && titlePage.showCover))) {
      archive.addFile(ArchiveFile.bytes('EPUB/$imagePath', cover!));
      manifest.add(_item('cover-image', imagePath,
          extension == 'png' ? 'image/png' : 'image/jpeg', 'cover-image'));
      if (book.includeCoverPage) {
      manifest.add(_item('cover-page', 'cover.xhtml', 'application/xhtml+xml'));
      spine.add(_element('itemref', {'idref': 'cover-page'}));
      addText('EPUB/cover.xhtml', _page(book, book.title, [
        _element('section', {'class': 'cover', 'epub:type': 'cover'}, [
          _element('img', {'src': imagePath, 'alt': book.title}),
        ]),
      ]));
      }
    }

    void addFrontMatter(String id, String title, String value) {
      manifest.add(_item(id, '$id.xhtml', 'application/xhtml+xml'));
      spine.add(_element('itemref', {'idref': id}));
      addText('EPUB/$id.xhtml', _page(book, title, [
        _element('h1', {}, [XmlText(title)]),
        _element('p', {}, [XmlText(value)]),
      ]));
    }
    if (book.infoFields.isNotEmpty) {
      if (extension != null && book.includeCoverPage) {
        links.add(_element('li', {}, [_element('a', {'href': 'cover.xhtml'}, [XmlText('封面')])]));
      }
      for (final field in book.infoFields.entries) {
        _validateXml(field.key, 'info key');
        _validateXml(field.value, 'info value');
      }
      manifest.add(_item('book-info', 'info.xhtml', 'application/xhtml+xml'));
      spine.add(_element('itemref', {'idref': 'book-info'}));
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
      links.add(_element('li', {}, [_element('a', {'href': 'info.xhtml'}, [XmlText('书籍信息')])]));
    } else if (config.showDescription && book.description != null && book.description!.trim().isNotEmpty) {
      addFrontMatter('description', '简介', book.description!);
    }
    if (config.showCopyright && book.copyright != null && book.copyright!.trim().isNotEmpty) {
      addFrontMatter('copyright', '版权', book.copyright!);
    }
    String? previousVolume;
    XmlElement? volumeList;
    for (var i = 0; i < book.chapters.length; i++) {
      final chapter = book.chapters[i];
      // Do not use caller IDs as XML IDs or paths (may contain Chinese, /, &).
      final id = 'chapter-${i + 1}';
      final href = 'text/$id.xhtml';
      manifest.add(_item(id, href, 'application/xhtml+xml'));
      spine.add(_element('itemref', {'idref': id}));
      final volume = chapter.volume?.trim();
      final group = volume == null || volume.isEmpty ? null : volume;
      final title = config.formatTitle(chapter.title, i + 1, group);
      _required(title, 'formatted chapter title');
      final newVolume = group != null && group != previousVolume;
      if (book.groupVolumes && newVolume) {
        volumeList = _element('ol', {});
        links.add(_element('li', {}, [
          _element('a', {'href': href}, [XmlText(group)]), volumeList,
        ]));
      }
      final link = _element('li', {}, [
        _element('a', {'href': href}, [XmlText(title)]),
      ]);
      if (!book.groupVolumes || group == null) {
        links.add(link);
        volumeList = null;
      } else {
        volumeList!.children.add(link);
      }
      previousVolume = group;
      final images = <XmlNode>[];
      if (config.showIllustrations) {
        for (var j = 0; j < chapter.illustrations.length; j++) {
          final image = chapter.illustrations[j];
          final ext = _coverExtension(image.bytes)!;
          final imageId = 'illustration-${i + 1}-${j + 1}';
          final path = 'images/$imageId.$ext';
          archive.addFile(ArchiveFile.bytes('EPUB/$path', image.bytes));
          manifest.add(_item(imageId, path,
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
        final paragraphs = chapter.content.replaceAll('\r\n', '\n')
            .replaceAll('\r', '\n').split('\n');
        return _page(book, title, [
          _element('section', {'class': 'chapter'}, [
            if (config.showVolumeTitle && newVolume)
              _element('h2', {'class': 'volume-title'}, [XmlText(group)]),
            _element('h1', {}, [XmlText(title)]),
            if (config.showUpdated && chapter.updated != null)
              _element('p', {'class': 'updated'}, [
                XmlText('更新时间：${chapter.updated!.toUtc().toIso8601String()}'),
              ]),
            for (final paragraph in paragraphs)
              _element('p', {}, [XmlText(paragraph)]),
            ...images.map((node) => node.copy()),
          ]),
        ], cssHref: '../styles/book.css');
      }
      if (deferChapters) {
        archive.addFile(_ChapterEntry('EPUB/$href', renderChapter));
      } else {
        addText('EPUB/$href', renderChapter());
      }
    }
    addText('EPUB/nav.xhtml', _page(book, '目录', [
      _element('nav', {'epub:type': 'toc', 'id': 'toc'}, [
        _element('h1', {}, [XmlText('目录')]),
        _element('ol', {}, links),
      ]),
    ]));
    addText('EPUB/package.opf', _document(_element('package', {
      'xmlns': 'http://www.idpf.org/2007/opf',
      'version': '3.0',
      'unique-identifier': 'book-id',
    }, [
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
      ]),
      _element('manifest', {}, manifest),
      _element('spine', {}, spine),
    ])));
    // Use the supplied publication time for every ZIP entry as well as OPF.
    // archive 4.7 uses seconds since the Unix epoch.
    for (final file in archive.files) {
      file.lastModTime = time.millisecondsSinceEpoch ~/ 1000;
    }
    return archive;
  }


  static String _buildTitlePage(EpubBook book, EpubTitlePageOptions options, String? imagePath) {
    String render(String text) => options.render(text, title: book.title, author: book.author);
    final layout = options.layout;
    XmlElement paragraph(String text, String css) {
      _validateXml(text, 'title page');
      return _element('p', {'class': css}, [XmlText(layout.fit(text, css))]);
    }
    final fields = book.titlePageMetadata.entries.where((e) => e.value.trim().isNotEmpty).toList();
    return _page(book, '扉页', [
      _element('section', {'class': 'title-page ${options.style.name}', 'epub:type': 'titlepage'}, [
        if (options.showPlatform && options.platform.trim().isNotEmpty)
          _element('div', {'class': 'platform'}, [paragraph(render(options.platform), 'platform-label')]),
        if (options.showCover && imagePath != null)
          _element('div', {'class': 'title-cover'}, [_element('img', {'src': imagePath, 'alt': book.title})]),
        _element('h1', {}, [XmlText(layout.fit(book.title, 'title'))]),
        paragraph(book.author, 'author'),
        if (options.showMetadata && fields.isNotEmpty)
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
    ], cssHref: 'styles/title-page.css', fixedViewport: true);
  }

  // Only the title page is pre-paginated; ordinary chapters remain reflowable.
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

  /// Magic-byte sniffing only, not a complete image decoder or CRC validator.
  static String? _coverExtension(List<int>? bytes) {
    if (bytes == null || bytes.any((b) => b < 0 || b > 255)) return null;
    const png = [137, 80, 78, 71, 13, 10, 26, 10];
    if (bytes.length >= png.length &&
        List.generate(png.length, (i) => bytes[i] == png[i]).every((v) => v)) {
      return 'png';
    }
    if (bytes.length >= 3 && bytes[0] == 0xff &&
        bytes[1] == 0xd8 && bytes[2] == 0xff) {
      return 'jpg';
    }
    return null;
  }
}

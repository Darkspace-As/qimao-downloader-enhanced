import 'dart:convert';
import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:xml/xml.dart';
import 'package:swiftcat_downloader/enhanced/epub3_exporter.dart';

String text(Archive zip, String path) => utf8.decode(zip.findFile('EPUB/$path')!.content);
List<XmlElement> nodes(Archive zip, String path, String name) =>
    XmlDocument.parse(text(zip, path)).descendants.whereType<XmlElement>()
        .where((e) => e.name.local == name).toList();

void main() {
  final png = base64Decode('iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+aX1sAAAAASUVORK5CYII=');
  EpubBook book() => EpubBook(identifier: 'id', title: '书', author: '作者',
    description: '简介<&', copyright: '版权<&', chapters: [
      EpubChapter(id: 'a', title: '一<&', content: '正文', volume: '卷<&',
        updated: DateTime.utc(2026), illustrations: [
          EpubIllustration(bytes: png, alt: '<&', width: 100, height: 200),
          EpubIllustration(bytes: [255, 216, 255, 224], alt: 'JPEG'),
        ]),
      const EpubChapter(id: 'b', title: '二', content: '正文', volume: '卷<&'),
      const EpubChapter(id: 'c', title: '三', content: '正文'),
      const EpubChapter(id: 'd', title: '四', content: '正文', volume: '卷<&'),
    ]);
  Archive export({EpubConfiguration? config, String? css}) =>
      ZipDecoder().decodeBytes(Epub3Exporter().export(book(),
        configuration: config, css: css, modified: DateTime.utc(2026)), verify: true);

  test('standard compact loose and custom JSON round trip', () {
    for (final c in [const EpubConfiguration(), EpubConfiguration.standard,
      EpubConfiguration.compact, EpubConfiguration.loose,
      const EpubConfiguration(fontSize: 21, alignment: 'justify',
        titleTemplate: '{volume} {index}: {title}', showCopyright: false)]) {
      c.validate();
      final decoded = EpubConfiguration.fromJson(jsonDecode(jsonEncode(c.toJson())) as Map<String, dynamic>);
      expect(decoded.toJson(), c.toJson());
    }
    expect(EpubConfiguration.fromJson({}).toJson(), EpubConfiguration.standard.toJson());
  });

  test('strict types ranges enums templates and finite numbers', () {
    for (final json in <Map<String, dynamic>>[
      {'unknown': 1}, {'fontSize': '16'}, {'showUpdated': 1},
      {'showCopyright': null}, {'fontSize': 0}, {'lineHeight': double.nan},
      {'paragraphSpacing': -1}, {'textIndent': 11}, {'marginLeft': 41},
      {'alignment': 'evil;'}, {'titleTemplate': '{unknown}'},
      {'titleTemplate': '{title'}, {'titleTemplate': '\u0000'},
    ]) {
      expect(() => EpubConfiguration.fromJson(json), throwsArgumentError);
    }
    expect(() => export(config: const EpubConfiguration(fontSize: -1), css: ''), throwsArgumentError);
  });

  test('CSS fields paging and explicit CSS precedence', () {
    const c = EpubConfiguration(fontSize: 20, lineHeight: 2.2,
      paragraphSpacing: 1, textIndent: 3, marginTop: 1, marginRight: 2,
      marginBottom: 3, marginLeft: 4, alignment: 'justify',
      pageBreakBeforeChapter: false);
    final css = text(export(config: c), 'styles/book.css');
    for (final fragment in ['font-size: 20.0px', 'line-height: 2.2',
      'margin: 1.0% 2.0% 3.0% 4.0%', 'text-align: justify',
      'text-indent: 3.0em', 'page-break-before: auto']) {
      expect(css, contains(fragment));
    }
    expect(text(export(config: c, css: ''), 'styles/book.css'), '');
  });

  test('nested volume nav retains contiguous groups and chapter order', () {
    final zip = export(config: const EpubConfiguration(titleTemplate: '{index} {title}'));
    final lists = nodes(zip, 'nav.xhtml', 'ol');
    expect(lists.length, 3);
    expect(lists[1].findElements('li').length, 2);
    expect(lists[2].findElements('li').length, 1);
    expect(nodes(zip, 'text/chapter-1.xhtml', 'h1').single.innerText, '1 一<&');
    expect(nodes(zip, 'text/chapter-1.xhtml', 'h2').single.innerText, '卷<&');
    expect(nodes(zip, 'text/chapter-2.xhtml', 'h2'), isEmpty);
    expect(nodes(zip, 'text/chapter-1.xhtml', 'p')
        .singleWhere((e) => e.getAttribute('class') == 'updated').innerText,
        contains('2026-01-01')); 
  });

  test('images have MIME manifest local paths dimensions and proportional CSS', () {
    final zip = export();
    final images = nodes(zip, 'text/chapter-1.xhtml', 'img');
    expect(images.length, 2);
    expect(images.first.getAttribute('width'), '100');
    expect(images.first.getAttribute('height'), '200');
    expect(images.first.getAttribute('alt'), '<&');
    expect(images.first.getAttribute('style'), contains('height:auto'));
    final items = nodes(zip, 'package.opf', 'item');
    for (final img in images) {
      final path = Uri.parse('text/chapter-1.xhtml').resolve(img.getAttribute('src')!).path;
      expect(zip.findFile('EPUB/$path'), isNotNull);
      final item = items.singleWhere((e) => e.getAttribute('href') == path);
      expect(item.getAttribute('media-type'), path.endsWith('.png') ? 'image/png' : 'image/jpeg');
    }
    expect(zip.findFile('EPUB/cover.xhtml'), isNull);
    for (final file in zip.where((f) => RegExp(r'\.(xhtml|xml|opf)$').hasMatch(f.name))) {
      expect(() => XmlDocument.parse(utf8.decode(file.content)), returnsNormally);
    }
  });

  test('front matter metadata and all visibility switches', () {
    final enabled = export();
    expect(nodes(enabled, 'package.opf', 'rights').single.innerText, '版权<&');
    expect(enabled.findFile('EPUB/description.xhtml'), isNotNull);
    final zip = export(config: const EpubConfiguration(showIllustrations: false,
      showUpdated: false, showVolumeTitle: false, showDescription: false, showCopyright: false));
    expect(nodes(zip, 'package.opf', 'description'), isEmpty);
    expect(nodes(zip, 'package.opf', 'rights'), isEmpty);
    expect(zip.findFile('EPUB/description.xhtml'), isNull);
    expect(zip.findFile('EPUB/copyright.xhtml'), isNull);
    expect(zip.files.any((f) => f.name.contains('illustration')), isFalse);
    expect(nodes(zip, 'text/chapter-1.xhtml', 'h2'), isEmpty);
    expect(nodes(zip, 'text/chapter-1.xhtml', 'p').length, 1);
    expect(nodes(zip, 'nav.xhtml', 'ol').length, 3);
  });

  test('every preset resolves all manifest spine nav CSS and image links', () {
    for (final c in [EpubConfiguration.standard, EpubConfiguration.compact,
      EpubConfiguration.loose, const EpubConfiguration(showIllustrations: false,
        showDescription: false, showCopyright: false)]) {
      final zip = export(config: c);
      final items = nodes(zip, 'package.opf', 'item');
      final ids = items.map((e) => e.getAttribute('id')).toSet();
      expect(ids.length, items.length);
      for (final item in items) {
        expect(zip.findFile('EPUB/${item.getAttribute('href')}'), isNotNull);
      }
      for (final ref in nodes(zip, 'package.opf', 'itemref')) {
        expect(ids, contains(ref.getAttribute('idref')));
      }
      for (final file in zip.files.where((f) => f.name.endsWith('.xhtml'))) {
        final page = XmlDocument.parse(utf8.decode(file.content));
        for (final element in page.descendants.whereType<XmlElement>()) {
          for (final attribute in ['href', 'src']) {
            final value = element.getAttribute(attribute);
            if (value == null) continue;
            final uri = Uri.parse(file.name).resolve(value);
            expect(uri.hasScheme, isFalse);
            expect(uri.path.startsWith('EPUB/'), isTrue);
            expect(zip.findFile(uri.path), isNotNull,
                reason: '${file.name}: $attribute=$value');
          }
        }
      }
      expect(nodes(zip, 'package.opf', 'itemref')
        .map((e) => e.getAttribute('idref'))
        .where((id) => id!.startsWith('chapter-')).toList(),
        ['chapter-1', 'chapter-2', 'chapter-3', 'chapter-4']);
    }
  });

  test('templates substitute once and reject empty generated titles', () {
    const c = EpubConfiguration(titleTemplate: '{index} {title} {volume}');
    expect(c.formatTitle('{volume}<&', 1, '{title}'), '1 {volume}<& {title}');
    expect(() => export(config: const EpubConfiguration(titleTemplate: '{volume}')),
        throwsArgumentError); // The third chapter has no volume.
    expect(() => EpubConfiguration.fromJson({'fontSize': double.infinity}),
        throwsArgumentError);
  });

  test('custom CSS replaces typography but does not restore hidden content', () {
    final zip = export(css: 'p { color: navy; }', config:
        const EpubConfiguration(showIllustrations: false, showCopyright: false));
    expect(text(zip, 'styles/book.css'), 'p { color: navy; }');
    expect(nodes(zip, 'text/chapter-1.xhtml', 'img'), isEmpty);
    expect(nodes(zip, 'package.opf', 'rights'), isEmpty);
  });

  test('image bytes snapshot and invalid image validation', () {
    final source = [...png];
    final image = EpubIllustration(bytes: source);
    source.clear();
    expect(image.bytes, png);
    expect(() => image.bytes.clear(), throwsUnsupportedError);
    for (final invalid in [EpubIllustration(bytes: []),
      EpubIllustration(bytes: png, width: 1),
      EpubIllustration(bytes: png, width: 1, height: 0)]) {
      final b = EpubBook(identifier: 'id', title: '书', author: '人', chapters: [
        EpubChapter(id: 'a', title: '章', content: '文', illustrations: [invalid]),
      ]);
      expect(() => Epub3Exporter().export(b), throwsArgumentError);
      expect(() => Epub3Exporter().export(b, configuration:
        const EpubConfiguration(showIllustrations: false)), returnsNormally);
    }
  });
}

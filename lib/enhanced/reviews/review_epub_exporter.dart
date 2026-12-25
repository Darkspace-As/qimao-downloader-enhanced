import 'dart:convert';
import 'dart:typed_data';
import 'package:archive/archive.dart';
import 'package:crypto/crypto.dart';
import '../download/review_photo_binding.dart';
import 'package:xml/xml.dart';
import '../epub3_exporter.dart';
import '../epub_zip.dart';
import 'review.dart';

export '../epub3_exporter.dart';

/// disabled 不遍历评论；appendix 只附录；linked 双向链接；
/// groupedFootnotes 将可靠定位的段评分组为章末可见脚注。
enum ReviewEpubMode { disabled, appendix, linked, groupedFootnotes }

class ReviewEpubResult {
  final EpubData data;
  Uint8List get bytes => data.bytes;
  final List<String> warnings;
  ReviewEpubResult(Uint8List bytes, Iterable<String> warnings) : this.output(MemoryEpub(bytes), warnings);
  ReviewEpubResult.output(this.data, Iterable<String> warnings)
      : warnings = List.unmodifiable(warnings);
}

/// 正文生成错误仍抛出；评论阶段错误则事务回滚到原始 EPUB。
class ReviewEpubExporter {
  final Epub3Exporter engine;
  ReviewEpubExporter({Epub3Exporter? engine})
      : engine = engine ?? Epub3Exporter();

  ReviewEpubResult export(EpubBook book, {
    EpubWriter writer = memoryEpub,
    Iterable<Review> reviews = const [],
    ReviewEpubMode mode = ReviewEpubMode.disabled,
    DateTime? modified,
    String? css,
    EpubConfiguration? configuration,
    String? downloadMarker,
    String markerColor = '#9a9a9a', double markerScale = 1,
    List<int>? customMarkerBytes,
    Map<Review, List<EpubIllustration>> reviewImages = const {},
    Map<(String, int, String), int> paragraphSourceCounts = const {},
    bool preferSourceCount = false,
  }) {
    if (markerColor.length != 7 || !RegExp(r'^#[0-9a-fA-F]{6}').hasMatch(markerColor) || !markerScale.isFinite || markerScale < .6 || markerScale > 1.8) {
      throw ArgumentError('Invalid marker style');
    }
    final exportTime = (modified ?? DateTime.now()).toUtc();
    if (mode == ReviewEpubMode.disabled && engine.runtimeType == Epub3Exporter) {
      return ReviewEpubResult.output(writer(engine.entries(book,
          modified: exportTime, css: css, configuration: configuration)), const []);
    }
    // Preserve injected engines' export contract. The built-in engine can
    // defer compression until notes and assets have been incorporated.
    final external = engine.runtimeType == Epub3Exporter ? null
        : engine.export(book, modified: exportTime, css: css, configuration: configuration);
    // Rebuild the unmodified stream on rollback. A deferred Archive of all
    // chapters would retain every rendering closure until the last footnote.
    Iterable<ArchiveFile> publication({bool edit = false}) => engine.entries(book,
        retainIndexes: edit, modified: exportTime, css: css, configuration: configuration);
    EpubData original() => external == null ? writer(publication()) : MemoryEpub(external);
    if (mode == ReviewEpubMode.disabled) {
      return ReviewEpubResult.output(original(), const []);
    }
    final warnings = <String>[];
    try {
      // 不接受 bookId 缺失的记录，也不将其他书籍的评论带入附录。
      final selected = <Review>[];
      var inputIndex = 0;
      for (final review in reviews) {
        final index = inputIndex++;
        if (review.bookId != book.identifier) continue;
        if (!_validReview(review)) {
          warnings.add('评论[$index]含非法 XML 字符，已跳过。');
          continue;
        }
        selected.add(review);
      }
      if (selected.isEmpty) return ReviewEpubResult.output(original(), warnings);
      final source = external == null ? Archive() : ZipDecoder().decodeBytes(external);
      final replacements = <String, XmlDocument>{};
      XmlDocument read(String path) {
        return replacements.putIfAbsent(path, () {
          final file = source.findFile(path);
          if (file == null) throw StateError('Missing EPUB entry: $path');
          return XmlDocument.parse(utf8.decode(file.content));
        });
      }
      final assets = <String, ArchiveFile>{};
      final additions = <XmlElement>[];
      XmlElement? appendixRef, appendixLink;
      void register(XmlElement item) {
        if (external != null) {
          _first(read('EPUB/package.opf'), 'manifest').children.add(item);
        } else {
          additions.add(item);
        }
      }
      var imageBytes = 0;
      void addAsset(String name, String media, List<int> bytes, {EpubImageRef? ref}) {
        if (assets.containsKey(name)) return;
        assets[name] = ref == null ? ArchiveFile.bytes('EPUB/images/$name', bytes) :
            StoredPhotoEntry('EPUB/images/$name', ref);
        register(_el('item', {
          'id': 'review-asset-${assets.length}', 'href': 'images/$name', 'media-type': media,
        }));
      }
      final bookNotes = <XmlNode>[];
      final chapterIndices = {for (var i = 0; i < book.chapters.length; i++) book.chapters[i].id: i};
      // Reserve the original ordinal and image budget before grouping by chapter.
      // An interleaved supplement must never displace an earlier review's image.
      final batches = <int, List<int>>{};
      final photos = <int, List<(String, String, String)>>{};
      for (final (i, review) in selected.indexed) {
        final number = i + 1;
        final chapter = review.type == ReviewType.book ? -1 : chapterIndices[review.chapterId] ?? -1;
        (batches[chapter] ??= []).add(number);
        var imageNumber = 0;
        for (final image in reviewImages[review] ?? const <EpubIllustration>[]) {
          final ref = image.storage;
          final bytes = ref == null ? image.bytes : const <int>[];
          final extension = ref == null ? _imageExtension(bytes) : ref.png ? 'png' : 'jpg';
          if (extension == null || image.byteLength > 5 * 1024 * 1024 ||
              imageBytes + image.byteLength > 50 * 1024 * 1024 || imageNumber >= 20) {
            warnings.add('评论[$number]图片无效或超出大小限制，已跳过。');
            continue;
          }
          imageBytes += image.byteLength;
          final name = 'review-$number-${++imageNumber}.$extension';
          addAsset(name, extension == 'png' ? 'image/png' : 'image/jpeg', bytes, ref: ref);
          (photos[number] ??= []).add((name, image.alt.isEmpty ? '评论图片' : image.alt,
              ref?.digest ?? sha256.convert(bytes).toString()));
        }
      }

      ArchiveFile? rendered;
      var groupSerial = 0;
      // Only the active chapter needs a mutable XML tree and anchor index.
      // The -1 bucket holds book reviews and unmatched chapter references.
      void render(int chapterIndex, List<int> numbers, [ArchiveFile? chapter]) {
        final path = 'EPUB/text/chapter-${chapterIndex + 1}.xhtml';
        final imagePrefix = chapterIndex < 0 ? 'images/' : '../images/';
        final groups = <String, XmlElement>{};
        final groupReferences = <String, XmlElement>{};
        final groupSourceCounts = <String, Set<int>>{};
        late final XmlDocument doc;
        late final XmlElement section, appendix;
        late final List<XmlElement> ps;
        late final ReviewAnchorIndex anchorIndex;
        if (chapterIndex >= 0) {
          doc = XmlDocument.parse(utf8.decode(chapter!.content));
          section = doc.descendants.whereType<XmlElement>().firstWhere(
              (e) => e.name.local == 'section' &&
                  e.getAttribute('class') == 'chapter');
          ps = section.childElements.where((e) =>
              e.name.local == 'p' && e.getAttribute('class') == null).toList();
          anchorIndex = ReviewAnchorIndex(ps.map((p) => p.innerText));
          section.setAttribute('id', 'review-chapter-${chapterIndex + 1}');
          for (var p = 0; p < ps.length; p++) {
            ps[p].setAttribute('id', 'review-paragraph-${p + 1}');
          }
          appendix = _el('section', {'class': 'chapter-reviews'}, [
            _el('h2', {}, [XmlText('本章评论')]),
          ]);
          section.children.add(appendix);
        }

        for (final number in numbers) {
          final review = selected[number - 1];
          final noteId = 'review-note-$number';
          final refId = 'review-ref-$number';
          final note = _el('article', {'id': noteId, 'class': 'review',
            if (downloadMarker != null) 'data-maofan-review': base64Encode(utf8.encode(jsonEncode(review.toJson()))),
          }, [
            if (review.nickname != null || review.likes != null)
              _el('p', {'class': 'review-meta no-indent'}, [
                if (review.nickname != null)
                  _el('span', {'class': 'review-nickname'}, [XmlText('昵称：${review.nickname}')]),
                if (review.nickname != null && review.likes != null) XmlText('\u00a0\u00a0\u00a0'),
                if (review.likes != null)
                  _el('span', {'class': 'review-likes'}, [XmlText('点赞：${review.likes}')]),
              ]),
            if (review.body != null) _el('p', {}, [XmlText(review.body!)]),
            if (review.isRatingOnly)
              _el('p', {'class': 'no-indent'}, [XmlText('仅评分 · ${review.evaluationLabel}（无文字正文）')])
            else if (review.rating != null)
              _el('p', {}, [XmlText('评分：${review.rating}')]),
            if (review.time != null)
              _el('p', {}, [XmlText('时间：${review.time}')]),
          ]);
          for (final (name, alt, digest) in photos[number] ?? const <(String, String, String)>[]) {
            note.children.add(_el('p', {'class': 'no-indent review-image'}, [
              _el('img', {'src': '$imagePrefix$name', 'alt': alt,
                if (downloadMarker != null) ReviewPhotoBinding.digestKey: digest}),
            ]));
          }
          if (downloadMarker != null && photos.containsKey(number)) ReviewPhotoBinding.bind(note);
          if (review.type == ReviewType.book) {
            bookNotes.add(note);
            continue;
          }
          if (chapterIndex < 0) {
            note.children.add(_el('p', {'class': 'unlocated'},
                [XmlText('未定位：章节不存在或缺少章节 ID')]));
            bookNotes.add(note);
            warnings.add('评论[$number]未定位到章节，仅收入独立附录。');
            continue;
          }
          XmlElement? target;
          if (review.type == ReviewType.chapter) {
            target = section.childElements
                .firstWhere((e) => e.name.local == 'h1');
          } else {
            // 使用核心锚点算法，绝不以旧下标猜测重复文本。
            final match = review.anchor?.locate(anchorIndex);
            final index = match?.index;
            if ((match?.status == AnchorStatus.exact ||
                    match?.status == AnchorStatus.moved) &&
                index != null && index >= 0 && index < ps.length) {
              target = ps[index];
            } else {
              note.children.add(_el('p', {'class': 'unlocated'},
                  [XmlText('未定位：段落缺失、变化或存在歧义')]));
              warnings.add('评论[$number]段落未定位，仅收入章末附录。');
            }
          }
          if (mode == ReviewEpubMode.groupedFootnotes &&
              review.type == ReviewType.paragraph && target != null) {
            final key = target.getAttribute('id')!;
            var group = groups[key];
            if (group == null) {
              final groupId = 'review-group-${++groupSerial}';
              final groupRefId = '$groupId-ref';
              final headingId = '$groupId-heading';
              if (groups.isEmpty) {
                doc.rootElement.setAttribute('xmlns:epub', 'http://www.idpf.org/2007/ops');
                _first(doc, 'head').children.add(_el('style', {'type': 'text/css'}, [
                  XmlText(downloadMarker == null ? _groupedCss : '$_groupedCss\n$_downloadReviewCss\n.download-review-bubble { height: ${markerScale}em; }\n.download-review-count, .review-reference { color: $markerColor; }'),
                ]));
              }
              final ref = _el('a', {
                'id': groupRefId, 'href': '#$groupId',
                'class': 'review-reference', 'epub:type': 'noteref',
                'role': 'doc-noteref',
              });
              target.children.add(ref);
              groupReferences[key] = ref;
              group = _el('aside', {
                'id': groupId, 'class': 'review-footnote',
                'epub:type': 'footnote', 'role': 'doc-footnote',
                'aria-labelledby': headingId,
              }, [
                _el('h3', {'id': headingId}),
                _el('a', {'href': '#$groupRefId', 'class': 'review-backlink',
                  'aria-label': '返回本段段评入口'}, [XmlText('返回段评入口')]),
              ]);
              groups[key] = group;
              appendix.children.add(group);
            }
            final anchor = review.anchor;
            if (anchor != null && review.chapterId != null) {
              final reported = paragraphSourceCounts[(review.chapterId!, anchor.index, anchor.hash)];
              if (reported != null) {
                groupSourceCounts.putIfAbsent(key, () => <int>{}).add(reported);
              }
            }
            group.children.add(note);
            continue;
          }
          if (mode == ReviewEpubMode.linked && target != null) {
            target.children.add(_el('a', {'id': refId, 'href': '#$noteId',
              'class': 'review-reference'}, [XmlText(' [评论 $number]')]));
            note.children.add(_el('a', {'href': '#$refId',
              'class': 'review-backlink'}, [XmlText('返回正文')]));
          }
          appendix.children.add(note);
        }
        for (final entry in groups.entries) {
          final exported = entry.value.childElements
              .where((e) => e.name.local == 'article').length;
          final candidates = groupSourceCounts[entry.key];
          final reported = candidates?.length == 1 ? candidates!.single : null;
          final sourceCount = reported != null && reported >= exported ? reported : null;
          if (candidates != null && sourceCount == null) {
            const warning = '段评来源总数矛盾，入口改用实际写入数量';
            if (!warnings.contains(warning)) warnings.add(warning);
          }
          final count = preferSourceCount ? sourceCount ?? exported : exported;
          final ref = groupReferences[entry.key]!;
          if (downloadMarker == 'bubble') {
            final name = 'comment-marker-$count.svg';
            addAsset(name, 'image/svg+xml', utf8.encode(bubbleSvg(count, color: markerColor)));
            ref.children.add(_el('img', {'class': 'download-review-bubble',
              'src': '../images/$name', 'alt': '段评 $count 条'}));
          } else if (downloadMarker == 'topRight' || downloadMarker == 'bottomRight') {
            const name = 'comment-marker-empty.svg';
            addAsset(name, 'image/svg+xml', utf8.encode(bubbleSvg(0, showCount: false, color: markerColor)));
            ref.children.add(_el('img', {'class': 'download-review-bubble',
              'src': '../images/$name', 'alt': '段评'}));
            ref.children.add(_el(downloadMarker == 'topRight' ? 'sup' : 'sub',
              {'class': 'download-review-count'}, [XmlText('$count')]));
          } else if (downloadMarker == 'customImage') {
            final bytes = customMarkerBytes;
            if (bytes == null || _imageExtension(bytes) != 'png' || bytes.length > 256 * 1024) {
              throw ArgumentError('Invalid custom PNG marker');
            }
            const name = 'comment-marker-custom.png';
            addAsset(name, 'image/png', bytes);
            ref.children.add(_el('img', {'class': 'download-review-bubble',
              'src': '../images/$name', 'alt': '段评'}));
            ref.children.add(_el('sup', {'class': 'download-review-count'}, [XmlText('$count')]));
          } else if (downloadMarker == 'number') {
            ref.children.add(XmlText(' [$count]'));
          } else {
            ref.children.add(XmlText(' [段评 $count]'));
          }
          ref.setAttribute('aria-label', '查看本段已收录的 $exported 条段评');
          final heading = !preferSourceCount ? '本段评论（$exported 条）' : sourceCount == null
            ? '本段评论（已导出 $exported 条；来源总数未知）'
            : '本段评论（来源 $sourceCount 条；已导出 $exported 条）';
          entry.value.childElements.first.children.add(XmlText(heading));
        }
        if (chapterIndex >= 0) {
          rendered = ArchiveFile.string(path, doc.toXmlString());
        }
      }
      Iterable<ArchiveFile> entries() sync* {
        if (external != null) yield source.findFile('mimetype')!;
        final books = batches.remove(-1);
        if (books != null) render(-1, books);
        // Emit every chapter in catalog order. Defer the OPF and navigation
        // until the last marker, illustration and appendix are known.
        final chapterPath = RegExp(r'^EPUB/text/chapter-(\d+)\.xhtml$');
        final stream = external == null ? publication(edit: true) : source.files;
        for (final file in stream) {
          final match = chapterPath.firstMatch(file.name);
          if (match == null) {
            if (external == null) {
              if (file is EpubIndexEntry || file.name == 'EPUB/info.xhtml') {
                source.addFile(file);
              } else {
                yield file;
              }
            }
            continue;
          }
          final index = int.parse(match[1]!) - 1;
          final numbers = batches.remove(index);
          if (numbers == null) {
            yield file;
          } else {
            render(index, numbers, file);
            yield rendered!;
            rendered = null;
          }
        }
        if (batches.isNotEmpty) throw StateError('Missing EPUB chapter');
        if (bookNotes.isNotEmpty) {
          replacements['EPUB/reviews.xhtml'] = XmlDocument([
            XmlProcessing('xml', 'version="1.0" encoding="UTF-8"'),
            _el('html', {'xmlns': 'http://www.w3.org/1999/xhtml',
              'lang': book.language, 'xml:lang': book.language}, [
              _el('head', {}, [
                _el('title', {}, [XmlText(downloadMarker == null ? '书籍评论' : '书评')]),
                _el('link', {'rel': 'stylesheet', 'href': 'styles/book.css',
                  'type': 'text/css'}),
              ]),
              _el('body', {}, [_el('h1', {}, [XmlText(downloadMarker == null ? '书籍评论' : '书评')]), ...bookNotes]),
            ]),
          ]);
          register(_el('item', {
            'id': 'review-appendix', 'href': 'reviews.xhtml',
            'media-type': 'application/xhtml+xml',
          }));
          final item = _el('itemref', {'idref': 'review-appendix'});
          final link = _el('li', {}, [
            _el('a', {'href': 'reviews.xhtml'}, [XmlText(downloadMarker == null ? '书籍评论' : '书评')]),
          ]);
          if (external == null) {
            appendixRef = item;
            appendixLink = link;
          } else {
            // Custom engines retain their own XML structure.
            final spine = _first(read('EPUB/package.opf'), 'spine');
            final list = _first(read('EPUB/nav.xhtml'), 'ol');
            if (downloadMarker == null) {
              spine.children.add(item);
              list.children.add(link);
            } else {
              final chapterRef = spine.childElements.firstWhere((e) =>
                  e.getAttribute('idref')?.startsWith('chapter-') == true, orElse: () => spine.childElements.first);
              spine.children.insert(spine.children.indexOf(chapterRef), item);
              final firstChapter = list.childElements.firstWhere((e) =>
                  e.descendants.whereType<XmlElement>().any((a) => a.getAttribute('href')?.startsWith('text/chapter-') == true), orElse: () => list.childElements.first);
              list.children.insert(list.children.indexOf(firstChapter), link);
            }
          }
          if (downloadMarker != null) {
            if (source.findFile('EPUB/info.xhtml') != null) {
              final info = read('EPUB/info.xhtml');
              _first(info, 'body').children.add(_el('p', {'class': 'no-indent'}, [
                _el('a', {'href': 'reviews.xhtml'}, [XmlText('查看书评')]),
              ]));
              _first(replacements['EPUB/reviews.xhtml']!, 'body').children.add(_el('p', {'class': 'no-indent'}, [
                _el('a', {'href': 'info.xhtml'}, [XmlText('返回书籍信息')]),
              ]));
            }
          }
        }
        for (final file in source.files) {
          if (file.name == 'mimetype' || chapterPath.hasMatch(file.name)) continue;
          if (file is EpubIndexEntry) {
            final opf = file.name == 'EPUB/package.opf';
            yield file.withReviews(opf ? additions : const <XmlElement>[],
                opf ? appendixRef : appendixLink, beforeChapters: downloadMarker != null);
            continue;
          }
          final doc = replacements.remove(file.name);
          yield doc == null ? file : ArchiveFile.string(file.name, doc.toXmlString());
        }
        for (final entry in replacements.entries) {
          yield ArchiveFile.string(entry.key, entry.value.toXmlString());
        }
        yield* assets.values;
      }

      final data = writer(entries().map((file) {
        file.lastModTime = exportTime.millisecondsSinceEpoch ~/ 1000;
        return file;
      }));
      return ReviewEpubResult.output(data, warnings);
    } on EpubPhotoChanged {
      rethrow;
    } on EpubWriteFailure {
      rethrow;
    } catch (_) {
      warnings.add('评论导出失败，已返回未经修改的正文 EPUB。请检查评论资料和文件容量。');
      return ReviewEpubResult.output(original(), warnings);
    }
  }

  // 不隐藏章末内容：不支持脚注弹窗的阅读器仍可顺序阅读并返回。
  static const _groupedCss = '''
.review-footnote { color: inherit; background: transparent;
  border: 1px solid rgba(128, 128, 128, .3); border-radius: .3em;
  margin: 1em 0; padding: .6em; }
.review-footnote .review { margin: .6em 0; padding-top: .5em;
  border-top: 1px solid rgba(128, 128, 128, .25); }
.review-reference, .review-backlink { color: inherit; }
.download-review-bubble { height: 1em; width: auto; vertical-align: middle; border: 0; margin-left: .15em; }
.download-review-count { color: #9a9a9a; font-size: .75em; }
.review-image img { max-width: 100%; height: auto; }
.review p, .review-image { text-indent: 0; }
.review-meta { margin: .35em 0; text-indent: 0; }
.review-likes { white-space: nowrap; }
''';

  static const _downloadReviewCss = '''
.chapter-reviews { border-top: 1px solid; margin-top: 2em; }
.review-footnote { border: 0; padding: 0; margin: 1em 0; }
.review-footnote .review { border: 0; padding: 0; }
.review-footnote .review + .review { border-top: 1px solid rgba(128,128,128,.35); padding-top: .6em; }
.review-reference { text-decoration: none; white-space: nowrap; text-indent: 0; }
.review-backlink { text-indent: 0; }
''';

  static String? _imageExtension(List<int> bytes) {
    const png = [137, 80, 78, 71, 13, 10, 26, 10];
    if (bytes.length >= png.length &&
        List.generate(png.length, (i) => bytes[i] == png[i]).every((v) => v)) {
      return 'png';
    }
    if (bytes.length >= 4 && bytes[0] == 255 && bytes[1] == 216 && bytes[2] == 255 &&
        bytes[bytes.length - 2] == 255 && bytes.last == 217) {
      return 'jpg';
    }
    return null;
  }

  // Generated local SVG, no user markup or remote resources. Widen for large counts.
  static String bubbleSvg(int count, {bool showCount = true, String color = '#9a9a9a'}) {
    if (!RegExp(r'^#[0-9a-fA-F]{6}$').hasMatch(color) || color.length != 7) {
      throw ArgumentError('Invalid marker color');
    }
    final width = count < 10 ? 28 : count < 100 ? 34 : 44;
    return '<svg xmlns="http://www.w3.org/2000/svg" width="$width" height="24" '
        'viewBox="0 0 $width 24"><path d="M5 2 H${width - 5} Q${width - 2} 2 ${width - 2} 5 V15 '
        'Q${width - 2} 18 ${width - 5} 18 H12 L7 22 V18 H5 Q2 18 2 15 V5 Q2 2 5 2 Z" '
        'fill="none" stroke="$color" stroke-width="1.8" stroke-linejoin="round"/>'
        '<text x="${width / 2}" y="14" font-family="sans-serif" font-size="11" font-weight="bold" '
        'text-anchor="middle" fill="$color">${showCount ? count : ''}</text></svg>';
  }

  static XmlElement _first(XmlDocument doc, String name) =>
      doc.descendants.whereType<XmlElement>().firstWhere((e) => e.name.local == name);

  static XmlElement _el(String name, Map<String, String> attrs,
      [List<XmlNode> children = const []]) => XmlElement(XmlName.fromString(name),
          attrs.entries.map((e) => XmlAttribute(XmlName.fromString(e.key), e.value)).toList(), children);

  static bool _validReview(Review r) {
    final values = [r.id, r.source, r.bookId, r.chapterId, r.body,
      r.nickname, r.parentId, r.time?.toString(), r.anchor?.text,
      r.anchor?.previousText, r.anchor?.nextText];
    return values.whereType<String>().every((s) => s.runes.every((c) =>
        c == 9 || c == 10 || c == 13 ||
        (c >= 0x20 && c <= 0xd7ff) ||
        (c >= 0xe000 && c <= 0xfffd) ||
        (c >= 0x10000 && c <= 0x10ffff)));
  }
}

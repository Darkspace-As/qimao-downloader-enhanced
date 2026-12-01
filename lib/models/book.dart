// lib/models/book.dart

// --- 新增的辅助函数 ---
// 这个函数能安全地将任何动态类型的值转换为整数。
int _parseInt(dynamic value) {
  if (value == null) return 0;
  if (value is int) return value;
  if (value is String) {
    return int.tryParse(value) ?? 0;
  }
  // 如果是其他类型（如 double），可以先转为数字再取整
  if (value is num) {
    return value.toInt();
  }
  return 0;
}

class Book {
  final String bookId;
  final String title;
  final String author;
  final String intro;
  final int wordsNum;
  final String tags;
  final String imgUrl;
  final List<BookChapter> catalog;
  final String? category, publishedDate, publicationStatus;

  Book({
    required this.bookId,
    required this.title,
    required this.author,
    required this.intro,
    required this.wordsNum,
    required this.tags,
    required this.imgUrl,
    this.catalog = const [],
    this.category, this.publishedDate, this.publicationStatus,
  });

  factory Book.fromJson(Map<String, dynamic> json) {
    var bookData = json['data']['book'];
    List<dynamic> tagList = bookData['book_tag_list'] ?? [];

    return Book(
      // --- 这里是修改点 ---
      bookId: bookData['id']?.toString() ?? '', // 确保ID即使为null也不会崩溃
      title: bookData['title'] ?? '未知标题',
      author: bookData['author'] ?? '未知作者',
      intro: bookData['intro'] ?? '暂无简介',
      // --- 使用了安全的解析函数 ---
      wordsNum: _parseInt(bookData['words_num']),
      tags: tagList.map((tag) => tag['title']).join(', '),
      imgUrl: bookData['image_link'] ?? '',
      // Only interpret the existing known is_over flag when explicitly present.
      publicationStatus: switch (bookData['is_over']?.toString()) {
        '1' => '完结', '0' => '连载', _ => null,
      },
    );
  }

  Book copyWith({List<BookChapter>? catalog, String? category, String? publishedDate, String? publicationStatus}) {
    return Book(
      bookId: bookId,
      title: title,
      author: author,
      intro: intro,
      wordsNum: wordsNum,
      tags: tags,
      imgUrl: imgUrl,
      catalog: catalog ?? this.catalog,
      category: category ?? this.category, publishedDate: publishedDate ?? this.publishedDate,
      publicationStatus: publicationStatus ?? this.publicationStatus,
    );
  }
}

class BookChapter {
  final String id;
  final String title;
  final int sort;
  /// Optional volume label supplied by a verified catalog source.
  final String? volume;
  final String? contentMd5;

  BookChapter({required this.id, required this.title, required this.sort, this.volume, this.contentMd5});

  factory BookChapter.fromJson(Map<String, dynamic> json) {
    return BookChapter(
      // --- 这里是修改点 ---
      id: json['id']?.toString() ?? '',
      title: json['title'] ?? '未知章节',
      // --- 使用了安全的解析函数 ---
      sort: _parseInt(json['chapter_sort']),
      contentMd5: json['content_md5'] is String && RegExp(r'^[a-fA-F0-9]{32}
    );
  }
}

class SearchResultBook {
  final String id;
  final String title;
  final String author;
  final bool isOver;

  SearchResultBook({
    required this.id,
    required this.title,
    required this.author,
    required this.isOver,
  });

  factory SearchResultBook.fromSearchJson(Map<String, dynamic> json) {
    // Helper function to remove HTML tags
    String removeHtmlTags(String htmlText) {
      RegExp exp = RegExp(r"<[^>]*>", multiLine: true, caseSensitive: true);
      return htmlText.replaceAll(exp, '');
    }

    return SearchResultBook(
      id: json['id']?.toString() ?? '',
      title: removeHtmlTags(json['title'] ?? '无书名'),
      author: removeHtmlTags(json['author'] ?? '未知作者'),
      isOver: json['is_over'] == '1',
    );
  }
}
).hasMatch(json['content_md5'] as String)
        ? json['content_md5'] as String : null,
    );
  }
}

class SearchResultBook {
  final String id;
  final String title;
  final String author;
  final bool isOver;

  SearchResultBook({
    required this.id,
    required this.title,
    required this.author,
    required this.isOver,
  });

  factory SearchResultBook.fromSearchJson(Map<String, dynamic> json) {
    // Helper function to remove HTML tags
    String removeHtmlTags(String htmlText) {
      RegExp exp = RegExp(r"<[^>]*>", multiLine: true, caseSensitive: true);
      return htmlText.replaceAll(exp, '');
    }

    return SearchResultBook(
      id: json['id']?.toString() ?? '',
      title: removeHtmlTags(json['title'] ?? '无书名'),
      author: removeHtmlTags(json['author'] ?? '未知作者'),
      isOver: json['is_over'] == '1',
    );
  }
}

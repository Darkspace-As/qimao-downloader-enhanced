import '../../models/book.dart';

/// Range is 1-based and inclusive, in original catalog order.
Book selectDownloadChapters(Book book, int first, int last) {
  if (first < 1 || last < first || last > book.catalog.length) {
    throw RangeError('Invalid chapter range');
  }
  return book.copyWith(catalog: List.unmodifiable(book.catalog.sublist(first - 1, last)));
}

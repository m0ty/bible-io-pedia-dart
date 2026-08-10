import 'package:bible_io_references/bible_io_references.dart';

import 'model_support.dart';

/// Editorial review state for a book or chapter in an encyclopedia dataset.
enum CoverageStatus {
  covered,
  partiallyCovered,
  notCovered;

  static CoverageStatus fromJson(Object? value) {
    if (value is! String || value.trim().isEmpty) {
      throw const FormatException('coverage status must be a non-empty string');
    }
    for (final status in values) {
      if (status.name == value) return status;
    }
    throw FormatException(
      'unsupported coverage status "$value"; expected one of '
      '${values.map((status) => status.name).join(', ')}',
    );
  }

  String toJson() => name;
}

/// A chapter-specific override within a book coverage declaration.
final class ChapterCoverage {
  ChapterCoverage({required this.chapter, required this.status}) {
    RangeError.checkValueInInterval(
      chapter,
      1,
      maxReferenceChapterNumber,
      'chapter',
    );
  }

  factory ChapterCoverage.checked({
    required int chapter,
    required CoverageStatus status,
  }) {
    return ChapterCoverage(chapter: chapter, status: status);
  }

  factory ChapterCoverage.fromJson(Map<String, Object?> json) =>
      ChapterCoverage.checked(
        chapter: readRequiredInt(json, 'chapter'),
        status: CoverageStatus.fromJson(json['status']),
      );

  final int chapter;
  final CoverageStatus status;

  Map<String, Object?> toJson() => {
    'chapter': chapter,
    'status': status.toJson(),
  };

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is ChapterCoverage &&
          chapter == other.chapter &&
          status == other.status;

  @override
  int get hashCode => Object.hash(chapter, status);
}

/// Editorial coverage for one Bible book, with optional chapter overrides.
final class BookCoverage {
  factory BookCoverage({
    required BibleBookEnum book,
    required CoverageStatus status,
    Iterable<ChapterCoverage> chapters = const [],
  }) {
    final copiedChapters = immutableList(chapters);
    final chaptersByNumber = <int, CoverageStatus>{};
    for (final chapter in copiedChapters) {
      if (chaptersByNumber.containsKey(chapter.chapter)) {
        throw ArgumentError.value(
          chapter.chapter,
          'chapters',
          'contains a duplicate chapter override',
        );
      }
      chaptersByNumber[chapter.chapter] = chapter.status;
    }
    return BookCoverage._(
      book: book,
      status: status,
      chapters: copiedChapters,
      chaptersByNumber: Map.unmodifiable(chaptersByNumber),
    );
  }

  const BookCoverage._({
    required this.book,
    required this.status,
    required this.chapters,
    required Map<int, CoverageStatus> chaptersByNumber,
  }) : _chaptersByNumber = chaptersByNumber;

  factory BookCoverage.fromJson(Map<String, Object?> json) {
    final bookValue = readRequiredString(json, 'book');
    final BibleBookEnum book;
    try {
      book = BibleBookEnum.fromStr(bookValue);
    } on ParseBibleBookError {
      throw FormatException('unknown Bible book abbreviation "$bookValue"');
    }
    return BookCoverage(
      book: book,
      status: CoverageStatus.fromJson(json['status']),
      chapters: readObjectList(json, 'chapters', ChapterCoverage.fromJson),
    );
  }

  final BibleBookEnum book;
  final CoverageStatus status;
  final List<ChapterCoverage> chapters;
  final Map<int, CoverageStatus> _chaptersByNumber;

  CoverageStatus statusForChapter(int chapter) {
    RangeError.checkValueInInterval(
      chapter,
      1,
      maxReferenceChapterNumber,
      'chapter',
    );
    return _chaptersByNumber[chapter] ?? status;
  }

  Map<String, Object?> toJson() => {
    'book': book.abbreviation,
    'status': status.toJson(),
    'chapters': [for (final chapter in chapters) chapter.toJson()],
  };

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is BookCoverage &&
          book == other.book &&
          status == other.status &&
          listValuesEqual(chapters, other.chapters);

  @override
  int get hashCode => Object.hash(book, status, Object.hashAll(chapters));
}

/// Explicit editorial coverage metadata for an encyclopedia bundle.
///
/// Coverage is deliberately not inferred from citations: an empty result in a
/// covered chapter means something different from an empty result in a chapter
/// that has not yet been reviewed.
final class EditorialCoverage {
  factory EditorialCoverage({
    CoverageStatus defaultStatus = CoverageStatus.notCovered,
    Iterable<BookCoverage> books = const [],
  }) {
    final copiedBooks = immutableList(books);
    final booksById = <BibleBookEnum, BookCoverage>{};
    for (final book in copiedBooks) {
      if (booksById.containsKey(book.book)) {
        throw ArgumentError.value(
          book.book.abbreviation,
          'books',
          'contains a duplicate book coverage declaration',
        );
      }
      booksById[book.book] = book;
    }
    return EditorialCoverage._(
      defaultStatus: defaultStatus,
      books: copiedBooks,
      booksById: Map.unmodifiable(booksById),
    );
  }

  const EditorialCoverage._({
    required this.defaultStatus,
    required this.books,
    required Map<BibleBookEnum, BookCoverage> booksById,
  }) : _booksById = booksById;

  factory EditorialCoverage.fromJson(Map<String, Object?> json) =>
      EditorialCoverage(
        defaultStatus: CoverageStatus.fromJson(json['defaultStatus']),
        books: readObjectList(json, 'books', BookCoverage.fromJson),
      );

  factory EditorialCoverage.gospels() => EditorialCoverage(
    books: [
      for (final book in const [
        BibleBookEnum.matthew,
        BibleBookEnum.mark,
        BibleBookEnum.luke,
        BibleBookEnum.john,
      ])
        BookCoverage(book: book, status: CoverageStatus.covered),
    ],
  );

  final CoverageStatus defaultStatus;
  final List<BookCoverage> books;
  final Map<BibleBookEnum, BookCoverage> _booksById;

  CoverageStatus statusFor(BibleBookEnum book, int chapter) {
    RangeError.checkValueInInterval(
      chapter,
      1,
      maxReferenceChapterNumber,
      'chapter',
    );
    return _booksById[book]?.statusForChapter(chapter) ?? defaultStatus;
  }

  /// Summarizes explicit editorial coverage across every part of [passage].
  ///
  /// Mixed statuses and any explicitly partial status produce
  /// [CoverageStatus.partiallyCovered]. This deliberately inspects coverage
  /// declarations rather than citations, so an empty query remains useful to
  /// a reader.
  CoverageStatus summaryFor(Passage passage) {
    final statuses = <CoverageStatus>{};
    _collectPassageStatuses(passage, statuses);
    if (statuses.length == 1) return statuses.single;
    return CoverageStatus.partiallyCovered;
  }

  void _collectPassageStatuses(Passage passage, Set<CoverageStatus> statuses) {
    switch (passage) {
      case BookPassage(:final book):
        _collectBookRangeStatuses(book, null, null, statuses);
      case ChapterPassage(:final book, :final startChapter, :final endChapter):
        for (
          var chapter = startChapter;
          chapter <= (endChapter ?? startChapter);
          chapter++
        ) {
          statuses.add(statusFor(book, chapter));
        }
      case VersePassage(:final selections):
        for (final selection in selections) {
          switch (selection) {
            case VerseRef(:final book, :final chapter):
              statuses.add(statusFor(book, chapter));
            case VerseRangeRef(:final start, :final end):
              _collectReferenceRangeStatuses(start, end, statuses);
          }
        }
      case PassageSequence(:final passages):
        for (final nested in passages) {
          _collectPassageStatuses(nested, statuses);
        }
    }
  }

  void _collectReferenceRangeStatuses(
    VerseRef start,
    VerseRef end,
    Set<CoverageStatus> statuses,
  ) {
    for (var index = start.book.index; index <= end.book.index; index++) {
      final book = BibleBookEnum.values[index];
      _collectBookRangeStatuses(
        book,
        book == start.book ? start.chapter : null,
        book == end.book ? end.chapter : null,
        statuses,
      );
    }
  }

  void _collectBookRangeStatuses(
    BibleBookEnum book,
    int? startChapter,
    int? endChapter,
    Set<CoverageStatus> statuses,
  ) {
    if (startChapter != null && endChapter != null) {
      for (var chapter = startChapter; chapter <= endChapter; chapter++) {
        statuses.add(statusFor(book, chapter));
      }
      return;
    }
    final declaration = _booksById[book];
    final baseline = declaration?.status ?? defaultStatus;
    statuses.add(baseline);
    if (declaration == null) return;
    for (final override in declaration.chapters) {
      if ((startChapter == null || override.chapter >= startChapter) &&
          (endChapter == null || override.chapter <= endChapter)) {
        statuses.add(override.status);
      }
    }
  }

  Map<String, Object?> toJson() => {
    'defaultStatus': defaultStatus.toJson(),
    'books': [for (final book in books) book.toJson()],
  };

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is EditorialCoverage &&
          defaultStatus == other.defaultStatus &&
          listValuesEqual(books, other.books);

  @override
  int get hashCode => Object.hash(defaultStatus, Object.hashAll(books));
}

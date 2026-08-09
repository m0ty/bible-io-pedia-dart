import 'package:bible_io_references/bible_io_references.dart';

import 'bible_citation.dart';

/// Reusable navigation and overlap operations for [Passage] values.
extension PassageTraversal on Passage {
  /// Books touched by this passage, without duplicates.
  ///
  /// Sequence members retain source order. A range that crosses books includes
  /// both endpoints and every book between them in canonical enum order.
  List<BibleBookEnum> get books {
    final result = <BibleBookEnum>{};
    for (final interval in _intervals(this)) {
      for (
        var index = interval.start.book.index;
        index <= interval.end.book.index;
        index++
      ) {
        result.add(BibleBookEnum.values[index]);
      }
    }
    return List<BibleBookEnum>.unmodifiable(result);
  }

  /// The earliest concrete navigation location in source order.
  ///
  /// Whole-book and chapter passages anchor at verse one because [VerseRef] is
  /// the most precise location type provided by `bible_io_references`.
  VerseRef get firstReference => _intervals(this).first.start;

  /// Returns a navigation anchor inside [book], or `null` when it is absent.
  ///
  /// For the first book of a verse range this is the range's exact start. For
  /// later books in a cross-book range, it is the start of that book.
  VerseRef? anchorWithin(BibleBookEnum book) {
    for (final interval in _intervals(this)) {
      if (book.index < interval.start.book.index ||
          book.index > interval.end.book.index) {
        continue;
      }
      if (book == interval.start.book) return interval.start;
      return VerseRef(book: book, chapter: 1, verse: 1);
    }
    return null;
  }

  /// Whether this passage contains any part of [chapter] in [book].
  bool overlapsChapter({required BibleBookEnum book, required int chapter}) {
    RangeError.checkValueInInterval(
      chapter,
      1,
      maxReferenceChapterNumber,
      'chapter',
    );
    return overlapsPassage(ChapterPassage(book, chapter));
  }

  /// Whether this passage contains [verse].
  bool overlapsVerse(VerseRef verse) => overlapsPassage(VersePassage([verse]));

  /// Whether this passage and [other] share any book, chapter, or verse.
  bool overlapsPassage(Passage other) {
    final otherIntervals = _intervals(other);
    for (final interval in _intervals(this)) {
      for (final otherInterval in otherIntervals) {
        if (interval.overlaps(otherInterval)) return true;
      }
    }
    return false;
  }
}

/// Convenience access to [PassageTraversal] from a citation.
extension BibleCitationTraversal on BibleCitation {
  List<BibleBookEnum> get books => passage.books;

  VerseRef get firstReference => passage.firstReference;

  VerseRef? anchorWithin(BibleBookEnum book) => passage.anchorWithin(book);

  bool overlapsChapter({required BibleBookEnum book, required int chapter}) =>
      passage.overlapsChapter(book: book, chapter: chapter);

  bool overlapsVerse(VerseRef verse) => passage.overlapsVerse(verse);

  bool overlapsPassage(Passage other) => passage.overlapsPassage(other);
}

List<_PassageInterval> _intervals(Passage passage) => switch (passage) {
  BookPassage(:final book) => [
    _PassageInterval(
      start: VerseRef(book: book, chapter: 1, verse: 1),
      end: VerseRef(
        book: book,
        chapter: maxReferenceChapterNumber,
        verse: maxReferenceVerseNumber,
      ),
    ),
  ],
  ChapterPassage(:final book, :final startChapter, :final endChapter) => [
    _PassageInterval(
      start: VerseRef(book: book, chapter: startChapter, verse: 1),
      end: VerseRef(
        book: book,
        chapter: endChapter ?? startChapter,
        verse: maxReferenceVerseNumber,
      ),
    ),
  ],
  VersePassage(:final selections) => [
    for (final selection in selections)
      switch (selection) {
        VerseRef() => _PassageInterval(start: selection, end: selection),
        VerseRangeRef(:final start, :final end) => _PassageInterval(
          start: start,
          end: end,
        ),
      },
  ],
  PassageSequence(:final passages) => [
    for (final nestedPassage in passages) ..._intervals(nestedPassage),
  ],
};

final class _PassageInterval {
  const _PassageInterval({required this.start, required this.end});

  final VerseRef start;
  final VerseRef end;

  bool overlaps(_PassageInterval other) =>
      start.compareTo(other.end) <= 0 && end.compareTo(other.start) >= 0;
}

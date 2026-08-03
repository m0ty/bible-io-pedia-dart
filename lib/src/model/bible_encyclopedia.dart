import 'package:bible_io_references/bible_io_references.dart';

import 'chapter_entry_match.dart';
import 'encyclopedia_entry.dart';
import 'entry_type.dart';
import 'model_support.dart';

/// An immutable, searchable collection of encyclopedia entries.
final class BibleEncyclopedia {
  factory BibleEncyclopedia(Iterable<EncyclopediaEntry> entries) {
    final copiedEntries = immutableList(entries);
    final entriesById = <String, EncyclopediaEntry>{};

    for (final entry in copiedEntries) {
      final previous = entriesById[entry.id];
      if (previous != null) {
        throw ArgumentError.value(
          entry.id,
          'entries',
          'contains duplicate entry ID',
        );
      }
      entriesById[entry.id] = entry;
    }

    return BibleEncyclopedia._(
      copiedEntries,
      Map<String, EncyclopediaEntry>.unmodifiable(entriesById),
    );
  }

  const BibleEncyclopedia._(this.entries, this._entriesById);

  final List<EncyclopediaEntry> entries;
  final Map<String, EncyclopediaEntry> _entriesById;

  int get length => entries.length;
  bool get isEmpty => entries.isEmpty;
  bool get isNotEmpty => entries.isNotEmpty;

  /// Returns the entry with exactly matching [id], or `null` if none exists.
  EncyclopediaEntry? entryById(String id) => _entriesById[id];

  /// Alias for [entryById].
  EncyclopediaEntry? findById(String id) => entryById(id);

  /// Shorthand for [entryById].
  EncyclopediaEntry? operator [](String id) => entryById(id);

  /// Returns entries of [type] in their original manifest order.
  List<EncyclopediaEntry> entriesOfType(EntryType type) =>
      List<EncyclopediaEntry>.unmodifiable(
        entries.where((entry) => entry.type == type),
      );

  /// Alias for [entriesOfType].
  List<EncyclopediaEntry> filterByType(EntryType type) => entriesOfType(type);

  /// Returns entries whose citations overlap [chapter] in [book].
  ///
  /// Each entry appears at most once and remains in its original manifest
  /// order. Its [ChapterEntryMatch.matchingCitations] contains every matching
  /// citation in source order. When [type] is provided, entries of other types
  /// are excluded.
  List<ChapterEntryMatch> entriesForChapter({
    required BibleBookEnum book,
    required int chapter,
    EntryType? type,
  }) {
    RangeError.checkValueInInterval(
      chapter,
      1,
      maxReferenceChapterNumber,
      'chapter',
    );

    final matches = <ChapterEntryMatch>[];
    for (final entry in entries) {
      if (type != null && entry.type != type) continue;

      final matchingCitations = entry.bibleReferences.where(
        (citation) => _passageOverlapsChapter(
          citation.passage,
          targetBook: book,
          targetChapter: chapter,
        ),
      );
      if (matchingCitations.isEmpty) continue;

      matches.add(
        ChapterEntryMatch(entry: entry, matchingCitations: matchingCitations),
      );
    }

    return List<ChapterEntryMatch>.unmodifiable(matches);
  }

  /// Searches IDs, titles, aliases, tags, and descriptions case-insensitively.
  ///
  /// An empty or whitespace-only query returns every entry.
  List<EncyclopediaEntry> search(String query) {
    final needle = query.trim().toLowerCase();
    if (needle.isEmpty) return entries;

    return List<EncyclopediaEntry>.unmodifiable(
      entries.where((entry) {
        final searchableValues = <String>[
          entry.id,
          entry.title,
          entry.descriptionMarkdown,
          ...entry.aliases,
          ...entry.tags,
        ];
        return searchableValues.any(
          (value) => value.toLowerCase().contains(needle),
        );
      }),
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is BibleEncyclopedia && listValuesEqual(entries, other.entries);

  @override
  int get hashCode => Object.hashAll(entries);
}

bool _passageOverlapsChapter(
  Passage passage, {
  required BibleBookEnum targetBook,
  required int targetChapter,
}) => switch (passage) {
  BookPassage(:final book) => book == targetBook,
  ChapterPassage(:final book, :final startChapter, :final endChapter) =>
    book == targetBook &&
        targetChapter >= startChapter &&
        targetChapter <= (endChapter ?? startChapter),
  VersePassage(:final selections) => selections.any(
    (reference) => _referenceOverlapsChapter(
      reference,
      targetBook: targetBook,
      targetChapter: targetChapter,
    ),
  ),
  PassageSequence(:final passages) => passages.any(
    (nestedPassage) => _passageOverlapsChapter(
      nestedPassage,
      targetBook: targetBook,
      targetChapter: targetChapter,
    ),
  ),
};

bool _referenceOverlapsChapter(
  Reference reference, {
  required BibleBookEnum targetBook,
  required int targetChapter,
}) => switch (reference) {
  VerseRef(:final book, :final chapter) =>
    book == targetBook && chapter == targetChapter,
  VerseRangeRef(:final start, :final end) =>
    _compareChapters(targetBook, targetChapter, start.book, start.chapter) >=
            0 &&
        _compareChapters(targetBook, targetChapter, end.book, end.chapter) <= 0,
};

int _compareChapters(
  BibleBookEnum leftBook,
  int leftChapter,
  BibleBookEnum rightBook,
  int rightChapter,
) {
  final bookComparison = leftBook.index.compareTo(rightBook.index);
  return bookComparison != 0
      ? bookComparison
      : leftChapter.compareTo(rightChapter);
}

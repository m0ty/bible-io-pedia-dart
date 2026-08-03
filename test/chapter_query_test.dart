import 'package:bible_io_references/bible_io_references.dart';
import 'package:bible_pedia_dart/bible_pedia.dart';
import 'package:test/test.dart';

void main() {
  group('BibleEncyclopedia.entriesForChapter', () {
    test('matches whole-book and chapter passages', () {
      final wholeBook = _citation(
        'John',
        const BookPassage(BibleBookEnum.john),
      );
      final oneChapter = _citation(
        'John 3',
        ChapterPassage(BibleBookEnum.john, 3),
      );
      final chapterRange = _citation(
        'John 2-4',
        ChapterPassage(BibleBookEnum.john, 2, 4),
      );
      final entry = _entry(
        id: 'concept-light',
        citations: [wholeBook, oneChapter, chapterRange],
      );
      final encyclopedia = BibleEncyclopedia([entry]);

      expect(
        encyclopedia
            .entriesForChapter(book: BibleBookEnum.john, chapter: 3)
            .single
            .matchingCitations,
        [wholeBook, oneChapter, chapterRange],
      );
      expect(
        encyclopedia
            .entriesForChapter(book: BibleBookEnum.john, chapter: 4)
            .single
            .matchingCitations,
        [wholeBook, chapterRange],
      );
      expect(
        encyclopedia
            .entriesForChapter(book: BibleBookEnum.john, chapter: 5)
            .single
            .matchingCitations,
        [wholeBook],
      );
      expect(
        encyclopedia.entriesForChapter(book: BibleBookEnum.luke, chapter: 3),
        isEmpty,
      );
    });

    test('matches verse references and same-book chapter-spanning ranges', () {
      final singleVerse = _citation(
        'John 3:16',
        VersePassage([
          const VerseRef(book: BibleBookEnum.john, chapter: 3, verse: 16),
        ]),
      );
      final sameChapterRange = _citation(
        'John 3:17-20',
        VersePassage([
          VerseRangeRef.checked(
            start: const VerseRef(
              book: BibleBookEnum.john,
              chapter: 3,
              verse: 17,
            ),
            end: const VerseRef(
              book: BibleBookEnum.john,
              chapter: 3,
              verse: 20,
            ),
          ),
        ]),
      );
      final crossChapterRange = _citation(
        'John 2:25-4:2',
        VersePassage([
          VerseRangeRef.checked(
            start: const VerseRef(
              book: BibleBookEnum.john,
              chapter: 2,
              verse: 25,
            ),
            end: const VerseRef(book: BibleBookEnum.john, chapter: 4, verse: 2),
          ),
        ]),
      );
      final encyclopedia = BibleEncyclopedia([
        _entry(
          id: 'person-nicodemus',
          citations: [singleVerse, sameChapterRange, crossChapterRange],
        ),
      ]);

      expect(
        encyclopedia
            .entriesForChapter(book: BibleBookEnum.john, chapter: 2)
            .single
            .matchingCitations,
        [crossChapterRange],
      );
      expect(
        encyclopedia
            .entriesForChapter(book: BibleBookEnum.john, chapter: 3)
            .single
            .matchingCitations,
        [singleVerse, sameChapterRange, crossChapterRange],
      );
      expect(
        encyclopedia
            .entriesForChapter(book: BibleBookEnum.john, chapter: 4)
            .single
            .matchingCitations,
        [crossChapterRange],
      );
      expect(
        encyclopedia.entriesForChapter(book: BibleBookEnum.john, chapter: 5),
        isEmpty,
      );
    });

    test(
      'matches both endpoints and intermediate books of cross-book ranges',
      () {
        final crossBookRange = _citation(
          'Malachi 4:6-Mark 1:2',
          VersePassage([
            VerseRangeRef.checked(
              start: const VerseRef(
                book: BibleBookEnum.malachi,
                chapter: 4,
                verse: 6,
              ),
              end: const VerseRef(
                book: BibleBookEnum.mark,
                chapter: 1,
                verse: 2,
              ),
            ),
          ]),
        );
        final encyclopedia = BibleEncyclopedia([
          _entry(id: 'event-transition', citations: [crossBookRange]),
        ]);

        for (final (book, chapter) in [
          (BibleBookEnum.malachi, 4),
          (BibleBookEnum.matthew, 1),
          (BibleBookEnum.matthew, 28),
          (BibleBookEnum.mark, 1),
        ]) {
          expect(
            encyclopedia.entriesForChapter(book: book, chapter: chapter),
            hasLength(1),
            reason: '${book.fullName} $chapter',
          );
        }

        for (final (book, chapter) in [
          (BibleBookEnum.malachi, 3),
          (BibleBookEnum.mark, 2),
          (BibleBookEnum.luke, 1),
        ]) {
          expect(
            encyclopedia.entriesForChapter(book: book, chapter: chapter),
            isEmpty,
            reason: '${book.fullName} $chapter',
          );
        }
      },
    );

    test('recurses through passage sequences and returns a citation once', () {
      final sequence = _citation(
        'John 3; John 3:16; Luke 2',
        PassageSequence([
          ChapterPassage(BibleBookEnum.john, 3),
          PassageSequence([
            VersePassage([
              const VerseRef(book: BibleBookEnum.john, chapter: 3, verse: 16),
            ]),
            ChapterPassage(BibleBookEnum.luke, 2),
          ]),
        ]),
      );
      final encyclopedia = BibleEncyclopedia([
        _entry(id: 'concept-sequence', citations: [sequence]),
      ]);

      expect(
        encyclopedia
            .entriesForChapter(book: BibleBookEnum.john, chapter: 3)
            .single
            .matchingCitations,
        [sequence],
      );
      expect(
        encyclopedia
            .entriesForChapter(book: BibleBookEnum.luke, chapter: 2)
            .single
            .matchingCitations,
        [sequence],
      );
    });

    test(
      'deduplicates entries, preserves order, and supports type filtering',
      () {
        final firstCitation = BibleCitation.parse('John 3:16');
        final secondCitation = BibleCitation.parse('John 3:18-20');
        final ignoredCitation = BibleCitation.parse('John 4:1');
        final first = _entry(
          id: 'person-first',
          type: EntryType.person,
          citations: [firstCitation, ignoredCitation, secondCitation],
        );
        final second = _entry(
          id: 'location-second',
          type: EntryType.location,
          citations: [BibleCitation.parse('John 3:1')],
        );
        final encyclopedia = BibleEncyclopedia([first, second]);

        final matches = encyclopedia.entriesForChapter(
          book: BibleBookEnum.john,
          chapter: 3,
        );

        expect(matches.map((match) => match.entry), [first, second]);
        expect(matches.first.matchingCitations, [
          firstCitation,
          secondCitation,
        ]);
        expect(
          encyclopedia
              .entriesForChapter(
                book: BibleBookEnum.john,
                chapter: 3,
                type: EntryType.location,
              )
              .map((match) => match.entry),
          [second],
        );
      },
    );

    test('returns immutable result and citation lists', () {
      final match = BibleEncyclopedia([
        _entry(
          id: 'concept-light',
          citations: [BibleCitation.parse('John 3:16')],
        ),
      ]).entriesForChapter(book: BibleBookEnum.john, chapter: 3);

      expect(match, hasLength(1));
      expect(match.clear, throwsUnsupportedError);
      expect(match.single.matchingCitations.clear, throwsUnsupportedError);
    });

    test('rejects chapter numbers outside broad reference limits', () {
      final encyclopedia = BibleEncyclopedia(const []);

      for (final chapter in [0, maxReferenceChapterNumber + 1]) {
        expect(
          () => encyclopedia.entriesForChapter(
            book: BibleBookEnum.john,
            chapter: chapter,
          ),
          throwsRangeError,
        );
      }
    });
  });

  group('ChapterEntryMatch', () {
    test('defensively copies citations and has value equality', () {
      final entry = _entry(
        id: 'concept-light',
        citations: [BibleCitation.parse('John 3:16')],
      );
      final citations = <BibleCitation>[entry.bibleReferences.single];
      final match = ChapterEntryMatch(
        entry: entry,
        matchingCitations: citations,
      );
      citations.clear();
      final equalMatch = ChapterEntryMatch(
        entry: entry,
        matchingCitations: entry.bibleReferences,
      );

      expect(match.matchingCitations, entry.bibleReferences);
      expect(match, equalMatch);
      expect(match.hashCode, equalMatch.hashCode);
      expect(
        () => ChapterEntryMatch(entry: entry, matchingCitations: const []),
        throwsArgumentError,
      );
    });
  });
}

BibleCitation _citation(String sourceText, Passage passage) =>
    BibleCitation(sourceText: sourceText, passage: passage);

EncyclopediaEntry _entry({
  required String id,
  EntryType type = EntryType.concept,
  required Iterable<BibleCitation> citations,
}) => EncyclopediaEntry(
  id: id,
  title: id,
  type: type,
  descriptionMarkdown: '',
  bibleReferences: citations,
  sourcePath: '$id.md',
);

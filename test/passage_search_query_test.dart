import 'package:bible_io_references/bible_io_references.dart';
import 'package:bible_pedia_dart/bible_pedia.dart';
import 'package:test/test.dart';

void main() {
  group('passage traversal', () {
    test('finds books and book-local navigation anchors recursively', () {
      final passage = PassageSequence([
        VersePassage([
          VerseRangeRef.checked(
            start: const VerseRef(
              book: BibleBookEnum.malachi,
              chapter: 4,
              verse: 6,
            ),
            end: const VerseRef(book: BibleBookEnum.mark, chapter: 1, verse: 2),
          ),
        ]),
        PassageSequence([
          VersePassage([
            const VerseRef(book: BibleBookEnum.john, chapter: 3, verse: 16),
          ]),
        ]),
      ]);

      expect(passage.books, [
        BibleBookEnum.malachi,
        BibleBookEnum.matthew,
        BibleBookEnum.mark,
        BibleBookEnum.john,
      ]);
      expect(
        passage.firstReference,
        const VerseRef(book: BibleBookEnum.malachi, chapter: 4, verse: 6),
      );
      expect(
        passage.anchorWithin(BibleBookEnum.matthew),
        const VerseRef(book: BibleBookEnum.matthew, chapter: 1, verse: 1),
      );
      expect(
        passage.anchorWithin(BibleBookEnum.john),
        const VerseRef(book: BibleBookEnum.john, chapter: 3, verse: 16),
      );
      expect(passage.anchorWithin(BibleBookEnum.genesis), isNull);
      expect(() => passage.books.clear(), throwsUnsupportedError);
    });

    test('compares book, chapter, verse, and sequence passages', () {
      final passage = Passage.parse('John 2-4; Acts 1:1-3');

      expect(
        passage.overlapsChapter(book: BibleBookEnum.john, chapter: 3),
        isTrue,
      );
      expect(
        passage.overlapsChapter(book: BibleBookEnum.john, chapter: 5),
        isFalse,
      );
      expect(
        passage.overlapsVerse(
          const VerseRef(book: BibleBookEnum.acts, chapter: 1, verse: 2),
        ),
        isTrue,
      );
      expect(
        passage.overlapsPassage(ChapterPassage(BibleBookEnum.acts, 2)),
        isFalse,
      );
      expect(
        () => passage.overlapsChapter(book: BibleBookEnum.john, chapter: 0),
        throwsRangeError,
      );
    });

    test('exposes the same helpers on citations', () {
      final citation = BibleCitation.parse('John 3:16-18');

      expect(citation.books, [BibleBookEnum.john]);
      expect(citation.firstReference.verse, 16);
      expect(
        citation.overlapsVerse(
          const VerseRef(book: BibleBookEnum.john, chapter: 3, verse: 17),
        ),
        isTrue,
      );
    });
  });

  group('passage entry queries', () {
    test('returns each entry once with source-ordered matching citations', () {
      final spanning = BibleCitation.parse('John 2:25-4:2');
      final exact = BibleCitation.parse('John 3:16');
      final ignored = BibleCitation.parse('Luke 2');
      final first = _entry(
        id: 'concept/first',
        references: [spanning, ignored, exact],
      );
      final second = _entry(
        id: 'person/second',
        type: EntryType.person,
        references: [BibleCitation.parse('John 3')],
      );
      final encyclopedia = BibleEncyclopedia([first, second]);

      final matches = encyclopedia.entriesForPassage(
        Passage.parse('John 3:16-17'),
      );
      expect(matches.map((match) => match.entry), [first, second]);
      expect(matches.first.matchingCitations, [spanning, exact]);
      expect(matches.clear, throwsUnsupportedError);
      expect(matches.first.matchingCitations.clear, throwsUnsupportedError);
      expect(
        encyclopedia
            .entriesForPassage(Passage.parse('John 3'), type: EntryType.person)
            .map((match) => match.entry),
        [second],
      );
    });

    test('queries an exact verse and validates its numbers', () {
      final entry = _entry(
        id: 'concept/range',
        references: [BibleCitation.parse('John 4:1-2')],
      );
      final encyclopedia = BibleEncyclopedia([entry]);

      expect(
        encyclopedia.entriesForVerse(
          book: BibleBookEnum.john,
          chapter: 4,
          verse: 2,
        ),
        hasLength(1),
      );
      expect(
        encyclopedia.entriesForVerse(
          book: BibleBookEnum.john,
          chapter: 4,
          verse: 3,
        ),
        isEmpty,
      );
      expect(
        () => encyclopedia.entriesForVerse(
          book: BibleBookEnum.john,
          chapter: 0,
          verse: 1,
        ),
        throwsArgumentError,
      );
    });
  });

  group('structured search', () {
    test('ranks exact titles before aliases and prefixes', () {
      final alias = _entry(
        id: 'concept/illumination',
        title: 'Illumination',
        aliases: const ['Light'],
      );
      final prefix = _entry(
        id: 'person/light-bearer',
        title: 'Light bearer',
        type: EntryType.person,
      );
      final exact = _entry(id: 'concept/light', title: 'Light');
      final encyclopedia = BibleEncyclopedia([alias, prefix, exact]);

      final hits = encyclopedia.searchHits(EncyclopediaQuery(text: 'LIGHT'));

      expect(hits.map((hit) => hit.entry), [exact, alias, prefix]);
      expect(hits.map((hit) => hit.matchedField), [
        SearchMatchedField.title,
        SearchMatchedField.alias,
        SearchMatchedField.title,
      ]);
      expect(hits.first.score, greaterThan(hits[1].score));
      expect(encyclopedia.search('light'), [alias, prefix, exact]);
    });

    test('searches visible Markdown text but not link destinations', () {
      final entry = _entry(
        id: 'concept/links',
        description:
            'See [Visible label](entry://person/hidden-target), '
            '[Reference label][secret-reference], and '
            '[Nested destination](https://example.test/a_(secret-tail)), '
            'plus ![Portrait](<images/a)b.png>).\n\n'
            '[secret-reference]: entry://person/other-hidden',
      );
      final encyclopedia = BibleEncyclopedia([entry]);

      final visible = encyclopedia.query(
        EncyclopediaQuery(text: 'visible label'),
      );
      expect(visible, hasLength(1));
      expect(visible.single.matchedField, SearchMatchedField.description);
      expect(visible.single.snippet, contains('Visible label'));
      expect(visible.single.snippet, isNot(contains('entry://')));
      expect(
        encyclopedia.searchHits(EncyclopediaQuery(text: 'hidden-target')),
        isEmpty,
      );
      expect(
        encyclopedia.searchHits(EncyclopediaQuery(text: 'secret-reference')),
        isEmpty,
      );
      expect(
        encyclopedia.searchHits(EncyclopediaQuery(text: 'secret-tail')),
        isEmpty,
      );
      expect(
        encyclopedia.searchHits(EncyclopediaQuery(text: 'b.png')),
        isEmpty,
      );
      expect(
        encyclopedia.searchHits(EncyclopediaQuery(text: 'reference label')),
        hasLength(1),
      );
    });

    test('normalizes source whitespace for exact title ranking', () {
      final entry = _entry(
        id: 'person/thomas-apostle',
        title: 'Thomas  - Apostle',
      );
      final hit = BibleEncyclopedia([
        entry,
      ]).searchHits(EncyclopediaQuery(text: 'Thomas - Apostle'));

      expect(hit, hasLength(1));
      expect(hit.single.matchedField, SearchMatchedField.title);
      expect(hit.single.score, 1000);
    });

    test('combines category and tag filters and applies a limit', () {
      final first = _entry(
        id: 'person/first',
        title: 'First',
        type: EntryType.person,
        categoryId: 'apostle',
        tags: const ['Gospel'],
      );
      final second = _entry(
        id: 'person/second',
        title: 'Second',
        type: EntryType.person,
        categoryId: 'witness',
        tags: const ['GOSPEL'],
      );
      final excluded = _entry(
        id: 'concept/third',
        title: 'Third',
        categoryId: 'apostle',
        tags: const ['gospel'],
      );
      final encyclopedia = BibleEncyclopedia([first, second, excluded]);

      final hits = encyclopedia.searchHits(
        EncyclopediaQuery(
          types: const [EntryType.person],
          categories: const ['apostle'],
          tags: const ['gospel'],
          limit: 1,
        ),
      );

      expect(hits.map((hit) => hit.entry), [first]);
      expect(hits.single.matchedField, isNull);
      expect(hits.single.score, 0);
      expect(() => hits.clear(), throwsUnsupportedError);
      expect(encyclopedia.typeCounts[EntryType.person], 2);
      expect(encyclopedia.typeCounts[EntryType.other], 0);
      expect(encyclopedia.categoryCounts['apostle'], 2);
      expect(encyclopedia.tagCounts['gospel'], 3);
      expect(() => encyclopedia.tagCounts.clear(), throwsUnsupportedError);
      expect(() => EncyclopediaQuery(limit: 0), throwsRangeError);
      expect(
        () => EncyclopediaQuery(categoryIds: const ['Invalid ID']),
        throwsArgumentError,
      );
    });
  });
}

EncyclopediaEntry _entry({
  required String id,
  String? title,
  EntryType type = EntryType.concept,
  String? categoryId,
  String description = '',
  Iterable<String> aliases = const [],
  Iterable<String> tags = const [],
  Iterable<BibleCitation> references = const [],
}) => EncyclopediaEntry(
  id: id,
  title: title ?? id,
  type: type,
  categoryId: categoryId,
  descriptionMarkdown: description,
  aliases: aliases,
  tags: tags,
  bibleReferences: references,
  sourcePath: '$id.md',
);

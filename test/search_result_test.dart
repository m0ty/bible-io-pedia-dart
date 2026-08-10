import 'package:bible_io_references/bible_io_references.dart';
import 'package:bible_pedia_dart/bible_pedia.dart';
import 'package:test/test.dart';

void main() {
  group('UI-grade search results', () {
    test('paginates filtered matches with total count and filtered facets', () {
      final peter = _entry(
        id: 'person/peter',
        title: 'Peter',
        type: EntryType.person,
        categoryId: 'people',
        tags: const ['Apostle'],
      );
      final paul = _entry(
        id: 'person/paul',
        title: 'Paul',
        type: EntryType.person,
        categoryId: 'people',
        tags: const ['APOSTLE', 'Gospel'],
      );
      final jerusalem = _entry(
        id: 'location/jerusalem',
        title: 'Jerusalem',
        type: EntryType.location,
        categoryId: 'places',
        tags: const ['City'],
      );
      final encyclopedia = BibleEncyclopedia([peter, jerusalem, paul]);
      final query = EncyclopediaQuery(
        filter: EntryFilter(types: const [EntryType.person]),
        limit: 1,
        sort: SearchSort.titleAscending,
      );

      final first = encyclopedia.searchResult(query);

      expect(first.hits.single.entry, same(paul));
      expect(first.totalCount, 2);
      expect(first.offset, 0);
      expect(first.sort, SearchSort.titleAscending);
      expect(first.nextCursor, isNotNull);
      expect(first.typeFacets[EntryType.person], 2);
      expect(first.typeFacets[EntryType.location], 0);
      expect(first.categoryFacets, {'people': 2});
      expect(first.tagFacets, {'apostle': 2, 'gospel': 1});
      expect(first.facets.tags, first.tagFacets);
      final equalFacets = SearchFacets(
        types: first.facets.types,
        categories: first.facets.categories,
        tags: first.facets.tags,
      );
      expect(equalFacets, first.facets);
      expect(equalFacets.hashCode, first.facets.hashCode);
      expect(() => first.hits.clear(), throwsUnsupportedError);
      expect(() => first.tagFacets.clear(), throwsUnsupportedError);

      final second = encyclopedia.searchResult(
        EncyclopediaQuery(
          filter: query.filter,
          limit: 1,
          cursor: first.nextCursor,
          sort: query.sort,
        ),
      );
      expect(second.hits.single.entry, same(peter));
      expect(second.totalCount, 2);
      expect(second.offset, 1);
      expect(second.nextCursor, isNull);

      final beyondEnd = encyclopedia.searchResult(
        EncyclopediaQuery(offset: 99, limit: 10),
      );
      expect(beyondEnd.hits, isEmpty);
      expect(beyondEnd.totalCount, 3);
      expect(beyondEnd.offset, 99);
      expect(beyondEnd.nextCursor, isNull);
    });

    test('supports any/all tag semantics with canonical Unicode tags', () {
      final both = _entry(
        id: 'person/both',
        tags: const ['Teacher', 'Caf\u00e9'],
      );
      final one = _entry(id: 'person/one', tags: const ['Teacher']);
      final encyclopedia = BibleEncyclopedia([both, one]);

      expect(
        encyclopedia
            .searchResult(
              EncyclopediaQuery(
                tags: const ['teacher', 'cafe\u0301'],
                tagMatch: TagMatch.any,
              ),
            )
            .hits
            .map((hit) => hit.entry),
        [both, one],
      );
      expect(
        encyclopedia
            .searchResult(
              EncyclopediaQuery(
                tags: const ['teacher', 'cafe\u0301'],
                tagMatch: TagMatch.all,
              ),
            )
            .hits
            .map((hit) => hit.entry),
        [both],
      );
    });

    test(
      'matches canonically equivalent Unicode and maps highlight offsets',
      () {
        final entry = _entry(id: 'concept/cafe', title: 'Caf\u00e9');

        final hit = BibleEncyclopedia([
          entry,
        ]).searchResult(EncyclopediaQuery(text: 'Cafe\u0301')).hits.single;

        expect(hit.matchedField, SearchMatchedField.title);
        expect(hit.snippet, 'Caf\u00e9');
        expect(hit.highlightRanges, [
          const SearchHighlightRange(start: 0, end: 4),
        ]);
        expect(
          hit.snippet.substring(
            hit.highlights.single.start,
            hit.highlights.single.end,
          ),
          'Caf\u00e9',
        );
      },
    );

    test('matches non-contiguous tokens and exposes every visible range', () {
      final titleMatch = _entry(id: 'person/paul', title: 'Apostle Paul');
      final crossFieldMatch = _entry(
        id: 'person/other-paul',
        title: 'Paul',
        tags: const ['apostle'],
      );
      final encyclopedia = BibleEncyclopedia([crossFieldMatch, titleMatch]);

      final result = encyclopedia.searchResult(
        EncyclopediaQuery(text: 'Paul apostle'),
      );

      expect(result.hits.map((hit) => hit.entry), [
        titleMatch,
        crossFieldMatch,
      ]);
      final hit = result.hits.first;
      expect(hit.matchedField, SearchMatchedField.title);
      expect(
        hit.highlightRanges.map(
          (range) => hit.snippet.substring(range.start, range.end),
        ),
        ['Apostle', 'Paul'],
      );
    });

    test('chooses stronger title tokens over a description phrase', () {
      final entry = _entry(
        id: 'person/paul-apostle',
        title: 'Paul the Apostle',
        description: 'Paul Apostle',
      );

      final hit = BibleEncyclopedia([
        entry,
      ]).searchResult(EncyclopediaQuery(text: 'Paul Apostle')).hits.single;

      expect(hit.matchedField, SearchMatchedField.title);
      expect(hit.snippet, 'Paul the Apostle');
      expect(hit.score, greaterThan(300));
      expect(
        hit.highlightRanges.map(
          (range) => hit.snippet.substring(range.start, range.end),
        ),
        ['Paul', 'Apostle'],
      );
    });

    test('retains the original highlight-free SearchHit constructor', () {
      final entry = _entry(id: 'concept/legacy-hit');

      final hit = SearchHit(
        entry: entry,
        score: 1,
        matchedField: SearchMatchedField.title,
        snippet: entry.title,
      );

      expect(hit.highlightRanges, isEmpty);
    });

    test('combines structured Bible-reference and facet constraints', () {
      final person = _entry(
        id: 'person/nicodemus',
        type: EntryType.person,
        categoryId: 'witnesses',
        references: [BibleCitation.parse('John 3:1-21')],
      );
      final concept = _entry(
        id: 'concept/new-birth',
        categoryId: 'themes',
        references: [BibleCitation.parse('John 3:3')],
      );
      final ignored = _entry(
        id: 'person/paul',
        type: EntryType.person,
        categoryId: 'witnesses',
        references: [BibleCitation.parse('Acts 9')],
      );
      final encyclopedia = BibleEncyclopedia([ignored, concept, person]);

      final result = encyclopedia.searchResult(
        EncyclopediaQuery(
          bibleReference: Passage.parse('John 3:16'),
          filter: EntryFilter(types: const [EntryType.person]),
        ),
      );

      expect(result.hits.single.entry, same(person));
      expect(result.totalCount, 1);
      expect(result.categoryFacets, {'witnesses': 1});
    });
  });

  group('shared EntryFilter', () {
    test('applies to chapter, passage, and verse queries', () {
      final included = _entry(
        id: 'person/included',
        type: EntryType.person,
        categoryId: 'witnesses',
        tags: const ['gospel', 'teacher'],
        references: [BibleCitation.parse('John 3:16')],
      );
      final wrongTag = _entry(
        id: 'person/wrong-tag',
        type: EntryType.person,
        categoryId: 'witnesses',
        tags: const ['gospel'],
        references: [BibleCitation.parse('John 3:16')],
      );
      final wrongType = _entry(
        id: 'concept/wrong-type',
        categoryId: 'witnesses',
        tags: const ['gospel', 'teacher'],
        references: [BibleCitation.parse('John 3:16')],
      );
      final encyclopedia = BibleEncyclopedia([wrongTag, wrongType, included]);
      final filter = EntryFilter(
        types: const [EntryType.person],
        categories: const ['witnesses'],
        tags: const ['gospel', 'teacher'],
        tagMatch: TagMatch.all,
      );

      expect(
        encyclopedia
            .entriesForChapter(
              book: BibleBookEnum.john,
              chapter: 3,
              filter: filter,
            )
            .map((match) => match.entry),
        [included],
      );
      expect(
        encyclopedia
            .entriesForPassage(Passage.parse('John 3'), filter: filter)
            .map((match) => match.entry),
        [included],
      );
      expect(
        encyclopedia
            .entriesForVerse(
              book: BibleBookEnum.john,
              chapter: 3,
              verse: 16,
              filter: filter,
            )
            .map((match) => match.entry),
        [included],
      );
    });
  });

  group('query validation', () {
    test('rejects ambiguous filters, pagination, references, and cursors', () {
      expect(
        () => EncyclopediaQuery(
          filter: EntryFilter(),
          types: const [EntryType.person],
        ),
        throwsArgumentError,
      );
      expect(
        () => EncyclopediaQuery(offset: 1, cursor: encodeSearchCursor(2)),
        throwsArgumentError,
      );
      expect(
        () => EncyclopediaQuery(cursor: 'not-a-cursor'),
        throwsFormatException,
      );
      expect(
        () => EncyclopediaQuery(
          bibleReference: Passage.parse('John 3'),
          passage: Passage.parse('Acts 1'),
        ),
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
  Iterable<String> tags = const [],
  Iterable<BibleCitation> references = const [],
}) => EncyclopediaEntry(
  id: id,
  title: title ?? id,
  type: type,
  categoryId: categoryId,
  descriptionMarkdown: description,
  tags: tags,
  bibleReferences: references,
  sourcePath: '$id.md',
);

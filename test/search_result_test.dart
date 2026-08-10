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
        () => EncyclopediaQuery(offset: 1, cursor: 'opaque'),
        throwsArgumentError,
      );
      expect(
        () => EncyclopediaQuery(cursor: 'not-a-cursor'),
        throwsA(
          isA<InvalidSearchCursorException>()
              .having(
                (error) => error.code,
                'code',
                BiblePediaErrorCode.invalidSearchCursor,
              )
              .having((error) => error.isRetryable, 'isRetryable', isFalse),
        ),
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

  group('bound pagination cursors', () {
    final firstIdentity = DatasetIdentity(
      datasetId: 'test-pedia',
      languageCode: 'en',
      contentVersion: 'one',
    );
    final entries = [
      _entry(
        id: 'person/paul',
        title: 'Caf\u00e9 Paul',
        tags: const ['apostle', 'teacher'],
      ),
      _entry(
        id: 'person/peter',
        title: 'Cafe\u0301 Peter',
        tags: const ['apostle', 'teacher'],
      ),
      _entry(id: 'person/john', tags: const ['disciple']),
    ];

    test('continues only the same normalized query and dataset release', () {
      final encyclopedia = BibleEncyclopedia(entries, identity: firstIdentity);
      final query = EncyclopediaQuery(
        text: '  CAFE\u0301  ',
        filter: EntryFilter(
          tags: const ['APOSTLE', 'Teacher'],
          tagMatch: TagMatch.all,
        ),
        limit: 1,
        sort: SearchSort.titleAscending,
      );
      final first = encyclopedia.searchResult(query);
      final cursor = first.nextCursor!;

      final continuation = EncyclopediaQuery(
        text: 'Caf\u00e9',
        filter: EntryFilter(
          tags: const ['teacher', 'apostle'],
          tagMatch: TagMatch.all,
        ),
        limit: 2,
        cursor: cursor,
        sort: SearchSort.titleAscending,
      );
      expect(encyclopedia.searchResult(continuation).offset, 1);

      final otherRelease = BibleEncyclopedia(
        entries,
        identity: DatasetIdentity(
          datasetId: 'test-pedia',
          languageCode: 'en',
          contentVersion: 'two',
        ),
      );
      expect(
        () => otherRelease.searchResult(continuation),
        throwsA(isA<InvalidSearchCursorException>()),
      );
    });

    test('rejects changed text, filters, references, and sorting', () {
      final encyclopedia = BibleEncyclopedia(entries, identity: firstIdentity);
      final query = EncyclopediaQuery(limit: 1);
      final cursor = encyclopedia.searchResult(query).nextCursor!;

      for (final changed in [
        EncyclopediaQuery(text: 'Paul', cursor: cursor),
        EncyclopediaQuery(
          filter: EntryFilter(tags: const ['apostle']),
          cursor: cursor,
        ),
        EncyclopediaQuery(
          bibleReference: Passage.parse('John 3'),
          cursor: cursor,
        ),
        EncyclopediaQuery(cursor: cursor, sort: SearchSort.titleAscending),
      ]) {
        expect(
          () => encyclopedia.searchResult(changed),
          throwsA(isA<InvalidSearchCursorException>()),
          reason: changed.toString(),
        );
      }
    });

    test('rejects modified cursor bytes before executing search', () {
      final encyclopedia = BibleEncyclopedia(entries, identity: firstIdentity);
      final cursor = encyclopedia
          .searchResult(EncyclopediaQuery(limit: 1))
          .nextCursor!;
      final tampered = '${cursor.substring(0, cursor.length - 1)}A';

      expect(
        () => EncyclopediaQuery(cursor: tampered),
        throwsA(isA<InvalidSearchCursorException>()),
      );
    });

    test('rejects oversized untrusted cursor input before decoding', () {
      expect(
        () => EncyclopediaQuery(
          cursor:
              'bible-pedia:v2:'
              '${List.filled(16 * 1024, 'A').join()}.digest',
        ),
        throwsA(isA<InvalidSearchCursorException>()),
      );
    });
  });

  group('query copying', () {
    test('copies and explicitly clears nullable query fields', () {
      final original = EncyclopediaQuery(
        text: 'Paul',
        filter: EntryFilter(tags: const ['apostle']),
        bibleReference: Passage.parse('Acts 9'),
        limit: 25,
        offset: 10,
      );

      final changed = original.copyWith(
        text: 'Peter',
        filter: original.filter.copyWith(tags: const []),
        clearBibleReference: true,
        clearLimit: true,
        sort: SearchSort.titleAscending,
      );

      expect(changed.text, 'Peter');
      expect(changed.filter.tags, isEmpty);
      expect(changed.bibleReference, isNull);
      expect(changed.limit, isNull);
      expect(changed.offset, 10);
      expect(changed.sort, SearchSort.titleAscending);
      expect(
        () => original.copyWith(
          bibleReference: Passage.parse('John 3'),
          clearBibleReference: true,
        ),
        throwsArgumentError,
      );
    });

    test('new cursor and offset automatically replace each other', () {
      final encyclopedia = BibleEncyclopedia(
        [_entry(id: 'one'), _entry(id: 'two')],
        identity: DatasetIdentity(
          datasetId: 'copy-test',
          languageCode: 'en',
          contentVersion: 'one',
        ),
      );
      final query = EncyclopediaQuery(limit: 1);
      final cursor = encyclopedia.searchResult(query).nextCursor!;

      final continuation = query.copyWith(cursor: cursor);
      expect(continuation.offset, 0);
      expect(continuation.cursor, cursor);
      expect(encyclopedia.searchResult(continuation).offset, 1);

      final restarted = continuation.copyWith(offset: 0);
      expect(restarted.cursor, isNull);
      expect(restarted.offset, 0);
    });

    test(
      'EntryFilter copyWith preserves, replaces, and clears constraints',
      () {
        final original = EntryFilter(
          types: const [EntryType.person],
          categories: const ['people'],
          tags: const ['Teacher'],
        );
        final changed = original.copyWith(
          categoryIds: const [],
          tags: const ['Apostle'],
          tagMatch: TagMatch.all,
        );

        expect(changed.types, original.types);
        expect(changed.categories, isEmpty);
        expect(changed.tags, {'apostle'});
        expect(changed.tagMatch, TagMatch.all);
        expect(
          () => original.copyWith(categories: const [], categoryIds: const []),
          throwsArgumentError,
        );
      },
    );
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

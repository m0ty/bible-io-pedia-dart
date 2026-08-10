import 'package:bible_io_references/bible_io_references.dart';
import 'package:bible_pedia_dart/bible_pedia.dart';
import 'package:test/test.dart';

void main() {
  group('EditorialCoverage', () {
    test('uses book defaults and chapter overrides without inference', () {
      final coverage = EditorialCoverage(
        books: [
          BookCoverage(
            book: BibleBookEnum.john,
            status: CoverageStatus.covered,
            chapters: [
              ChapterCoverage(
                chapter: 4,
                status: CoverageStatus.partiallyCovered,
              ),
            ],
          ),
        ],
      );

      expect(coverage.statusFor(BibleBookEnum.john, 3), CoverageStatus.covered);
      expect(
        coverage.statusFor(BibleBookEnum.john, 4),
        CoverageStatus.partiallyCovered,
      );
      expect(
        coverage.statusFor(BibleBookEnum.genesis, 1),
        CoverageStatus.notCovered,
      );
      expect(EditorialCoverage.fromJson(coverage.toJson()), coverage);
    });

    test('rejects duplicate book and chapter declarations', () {
      expect(
        () => EditorialCoverage(
          books: [
            BookCoverage(
              book: BibleBookEnum.john,
              status: CoverageStatus.covered,
            ),
            BookCoverage(
              book: BibleBookEnum.john,
              status: CoverageStatus.notCovered,
            ),
          ],
        ),
        throwsArgumentError,
      );
      expect(
        () => BookCoverage(
          book: BibleBookEnum.john,
          status: CoverageStatus.covered,
          chapters: [
            ChapterCoverage(chapter: 1, status: CoverageStatus.covered),
            ChapterCoverage(chapter: 1, status: CoverageStatus.notCovered),
          ],
        ),
        throwsArgumentError,
      );
    });
  });

  group('BibleEncyclopediaBundle metadata', () {
    test('round-trips provenance, rights, categories, and coverage', () {
      final bundle = BibleEncyclopediaBundle(
        datasetId: 'bible-pedia-en',
        languageCode: 'en',
        contentVersion: '2026.08.09',
        entries: [_johnEntry()],
        coverage: EditorialCoverage.gospels(),
        categories: [
          CategoryDescriptor(
            id: 'person',
            label: 'People',
            singularLabel: 'Person',
            entryType: EntryType.person,
          ),
        ],
        provenance: BundleProvenance(
          generatorName: 'bible_pedia_dart',
          generatorVersion: '0.2.0',
          generatorRevision: 'abc123',
          sourceRevision: 'def456',
        ),
        rights: ContentRights(
          license: 'AGPL-3.0-only',
          attribution: 'Bible Pedia contributors',
        ),
      );

      final restored = BibleEncyclopediaBundle.fromJson(bundle.toJson());

      expect(restored, bundle);
      expect(restored.categoryById('person')?.label, 'People');
      expect(restored.categoryById('person')?.singularLabel, 'Person');
      expect(
        restored.coverageStatus(BibleBookEnum.matthew, 1),
        CoverageStatus.covered,
      );
      expect(
        restored.coverageStatus(BibleBookEnum.genesis, 1),
        CoverageStatus.notCovered,
      );
      final results = restored.chapterEntries(
        book: BibleBookEnum.john,
        chapter: 3,
      );
      expect(results.matches, hasLength(1));
      expect(results.coverage, CoverageStatus.covered);
    });

    test('old schema-1 bundles receive conservative metadata defaults', () {
      final json = <String, Object?>{
        'schemaVersion': 1,
        'languageCode': 'en',
        'contentVersion': '1.0.0',
        'entries': <Object?>[],
      };

      final bundle = BibleEncyclopediaBundle.fromJson(json);

      expect(bundle.datasetId, BibleEncyclopediaBundle.defaultDatasetId);
      expect(bundle.rights.license, 'NOASSERTION');
      expect(bundle.provenance.generatorVersion, 'unspecified');
      expect(
        bundle.coverageStatus(BibleBookEnum.john, 3),
        CoverageStatus.notCovered,
      );
      expect(bundle.categories, hasLength(EntryType.values.length));
    });
  });
}

EncyclopediaEntry _johnEntry() => EncyclopediaEntry(
  id: 'person/john',
  title: 'John',
  type: EntryType.person,
  descriptionMarkdown: 'A witness.',
  bibleReferences: [BibleCitation.parse('John 3:1')],
  sourcePath: 'Persons/John.md',
);

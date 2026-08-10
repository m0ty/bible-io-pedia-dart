import 'dart:convert';

import 'package:bible_io_references/bible_io_references.dart';
import 'package:bible_pedia_dart/bible_pedia.dart';
import 'package:test/test.dart';

void main() {
  group('passage coverage results', () {
    late BiblePediaDataset dataset;

    setUp(() {
      dataset = BibleEncyclopediaBundle(
        languageCode: 'en',
        contentVersion: 'test',
        entries: [
          EncyclopediaEntry(
            id: 'concept/witness',
            title: 'Witness',
            type: EntryType.concept,
            descriptionMarkdown: '',
            bibleReferences: [BibleCitation.parse('John 3:16')],
            sourcePath: 'Concepts/Witness.md',
          ),
        ],
        coverage: EditorialCoverage(
          books: [
            BookCoverage(
              book: BibleBookEnum.john,
              status: CoverageStatus.covered,
              chapters: [
                ChapterCoverage(
                  chapter: 4,
                  status: CoverageStatus.partiallyCovered,
                ),
                ChapterCoverage(chapter: 5, status: CoverageStatus.notCovered),
              ],
            ),
          ],
        ),
      );
    });

    test('distinguishes reviewed and unreviewed empty verse results', () {
      final reviewed = dataset.entriesForVerse(
        book: BibleBookEnum.john,
        chapter: 3,
        verse: 17,
      );
      final unreviewed = dataset.entriesForVerse(
        book: BibleBookEnum.john,
        chapter: 5,
        verse: 1,
      );

      expect(reviewed.matches, isEmpty);
      expect(reviewed.coverageSummary, CoverageStatus.covered);
      expect(unreviewed.matches, isEmpty);
      expect(unreviewed.coverageSummary, CoverageStatus.notCovered);
    });

    test('summarizes mixed passage coverage and preserves matches', () {
      final result = dataset.entriesForPassage(Passage.parse('John 3-5'));

      expect(result.matches.single.entry.id, 'concept/witness');
      expect(result.coverageSummary, CoverageStatus.partiallyCovered);
      expect(result.matches.clear, throwsUnsupportedError);
    });

    test('uses the exact chapter status for a bounded verse range', () {
      final result = dataset.entriesForPassage(Passage.parse('John 5:1-2'));

      expect(result.matches, isEmpty);
      expect(result.coverageSummary, CoverageStatus.notCovered);
    });

    test('ignores chapter overrides outside a bounded verse range', () {
      final result = dataset.entriesForPassage(Passage.parse('John 3:1-2'));

      expect(result.coverageSummary, CoverageStatus.covered);
    });

    test('validates exact verse coordinates through the dataset API', () {
      expect(
        () => dataset.entriesForVerse(
          book: BibleBookEnum.john,
          chapter: 0,
          verse: 1,
        ),
        throwsArgumentError,
      );
      expect(
        () => dataset.entriesForVerse(
          book: BibleBookEnum.john,
          chapter: 3,
          verse: 0,
        ),
        throwsArgumentError,
      );
    });
  });

  group('BiblePediaArtifact', () {
    test('verifies platform-neutral payload bytes and requires declaration', () {
      final manifest = BiblePediaManifest(
        datasetId: 'bible-pedia',
        languageCode: 'en',
        contentVersion: 'test',
        coverage: EditorialCoverage(),
        provenance: BundleProvenance.unspecified(),
        rights: ContentRights.unspecified(),
        files: [
          BiblePediaManifestFile(
            path: 'encyclopedia.bundle.json',
            sha256:
                'ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad',
            byteLength: 3,
          ),
        ],
      );

      expect(
        () => manifest.verifyPayload(
          'encyclopedia.bundle.json',
          utf8.encode('abc'),
        ),
        returnsNormally,
      );
      expect(
        () => manifest.verifyPayload(
          'encyclopedia.bundle.json',
          utf8.encode('abd'),
        ),
        throwsFormatException,
      );
      expect(
        () => manifest.verifyPayload('missing.json', const []),
        throwsFormatException,
      );
    });

    test('rejects unsupported decoded manifest schemas', () {
      expect(
        () => BiblePediaManifest.fromJson({
          'schemaVersion': 2,
          'datasetId': 'bible-pedia',
          'languageCode': 'en',
          'contentVersion': 'test',
          'coverage': EditorialCoverage().toJson(),
          'provenance': BundleProvenance.unspecified().toJson(),
          'rights': ContentRights.unspecified().toJson(),
          'files': <Object?>[],
        }),
        throwsFormatException,
      );
    });

    test('resolves declared local resources against a caller-owned root', () {
      final dataset = BibleEncyclopediaBundle(
        languageCode: 'en',
        contentVersion: 'test',
        entries: [
          EncyclopediaEntry(
            id: 'person/paul',
            title: 'Paul',
            type: EntryType.person,
            descriptionMarkdown: '',
            images: [
              EncyclopediaImage(
                source: 'images/people/paul.png',
                altText: 'Paul',
              ),
            ],
            sourcePath: 'People/Paul.md',
          ),
        ],
      );
      final manifest = BiblePediaManifest.forDataset(
        dataset,
        files: [
          BiblePediaManifestFile(
            path: 'images/people/paul.png',
            sha256: '0' * 64,
            byteLength: 42,
          ),
        ],
      );
      final artifact = BiblePediaArtifact(
        dataset: dataset,
        manifest: manifest,
        resourceRoot: BiblePediaResourceRoot.asset('translations/en/pedia'),
      );

      final source = dataset.entries.single.images.single.imageSource;
      final resource = artifact.resolveLocalImage(source as LocalImageSource);
      expect(
        resource.uri.toString(),
        'asset:/translations/en/pedia/images/people/paul.png',
      );
      expect(resource.file.sha256, '0' * 64);
    });

    test('rejects missing resources, mismatched metadata, and traversal', () {
      final dataset = BibleEncyclopediaBundle(
        languageCode: 'en',
        contentVersion: 'test',
        entries: const [],
      );
      final mismatched = BiblePediaManifest(
        datasetId: dataset.datasetId,
        languageCode: 'he',
        contentVersion: dataset.contentVersion,
        coverage: dataset.coverage,
        provenance: dataset.provenance,
        rights: dataset.rights,
      );

      expect(
        () => BiblePediaArtifact(
          dataset: dataset,
          manifest: mismatched,
          resourceRoot: BiblePediaResourceRoot.asset('pedia/en'),
        ),
        throwsArgumentError,
      );
      expect(
        () => BiblePediaResourceRoot.parse('asset:/pedia/%2e%2e/escape'),
        throwsArgumentError,
      );
      expect(
        () => BiblePediaManifestFile(path: '../escape.png'),
        throwsArgumentError,
      );
    });

    test('rejects disagreement between entry and manifest image hashes', () {
      final dataset = BibleEncyclopediaBundle(
        languageCode: 'en',
        contentVersion: 'test',
        entries: [
          EncyclopediaEntry(
            id: 'person/paul',
            title: 'Paul',
            type: EntryType.person,
            descriptionMarkdown: '',
            images: [
              EncyclopediaImage(
                source: 'images/paul.png',
                altText: 'Paul',
                sha256: '0' * 64,
              ),
            ],
            sourcePath: 'People/Paul.md',
          ),
        ],
      );
      final manifest = BiblePediaManifest.forDataset(
        dataset,
        files: [
          BiblePediaManifestFile(
            path: 'images/paul.png',
            sha256: '1' * 64,
            byteLength: 1,
          ),
        ],
      );

      expect(
        () => BiblePediaArtifact(
          dataset: dataset,
          manifest: manifest,
          resourceRoot: BiblePediaResourceRoot.asset('pedia/en'),
        ),
        throwsArgumentError,
      );
    });
  });
}

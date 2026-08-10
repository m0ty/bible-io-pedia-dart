import 'dart:convert';
import 'dart:io';

import 'package:bible_io_references/bible_io_references.dart';
import 'package:bible_pedia_dart/bible_pedia_io.dart';
import 'package:path/path.dart' as p;
import 'package:test/test.dart';

void main() {
  test('checked-in bundle matches the per-entry repository', () async {
    final dataDirectory = Directory(p.join(Directory.current.path, 'data'));
    final bundleBytes = await File(
      p.join(dataDirectory.path, 'encyclopedia.bundle.json'),
    ).readAsBytes();
    final bundle = BibleEncyclopediaBundle.fromUtf8Bytes(bundleBytes);
    final rawBundle = jsonDecode(utf8.decode(bundleBytes)) as Map;
    final rawBundleEntries = rawBundle['entries'] as List;
    final rawManifest =
        jsonDecode(
              await File(
                p.join(dataDirectory.path, 'manifest.json'),
              ).readAsString(),
            )
            as Map;
    final rawManifestEntries = rawManifest['entries'] as List;
    final repositoryArtifact = await JsonEncyclopediaRepository.fromDirectory(
      dataDirectory,
    ).load();
    final repository = repositoryArtifact.dataset;

    expect(bundle.languageCode, 'en');
    expect(bundle.contentVersion, '1.0.0');
    expect(bundle.categoryById('person')?.label, 'People');
    expect(bundle.categoryById('person')?.singularLabel, 'Person');
    expect(
      bundle.provenance.generatorRevision,
      'a29da7b7a7e834ed9a293805dbc21d6a1a87fd96',
    );
    expect(
      bundle.provenance.sourceRevision,
      'sha256-tree:'
      '4b33075f9cf67fdec1995434e93f660431cc8aa618d07f89ac14328b39df6cec',
    );
    expect(bundle.length, repository.length);
    expect(
      rawBundleEntries.every(
        (value) =>
            (value as Map).containsKey('legacyIds') &&
            value.containsKey('categoryId') &&
            (value['bibleReferences'] as List).every(
              (citation) => (citation as Map).containsKey('role'),
            ),
      ),
      isTrue,
    );
    expect(
      rawManifestEntries.every(
        (value) =>
            (value as Map).containsKey('legacyIds') &&
            value.containsKey('categoryId'),
      ),
      isTrue,
    );
    expect(
      bundle.entries.map((entry) => entry.id),
      orderedEquals(repository.entries.map((entry) => entry.id)),
    );
    expect(
      bundle.entries.map((entry) => entry.id),
      orderedEquals(bundle.entries.map((entry) => entry.id).toList()..sort()),
    );
    for (final entry in bundle.entries) {
      expect(repository.entryById(entry.id), entry, reason: entry.id);
    }

    final john3 = bundle.entriesForChapter(
      book: BibleBookEnum.john,
      chapter: 3,
    );
    expect(john3, isNotEmpty);
    expect(
      bundle.entriesForChapter(book: BibleBookEnum.genesis, chapter: 1),
      isEmpty,
    );
  });
}

import 'dart:convert';
import 'dart:io';

import 'package:bible_pedia_dart/bible_pedia_io.dart';
import 'package:path/path.dart' as p;
import 'package:test/test.dart';

void main() {
  group('authoring metadata', () {
    test('image metadata round-trips and validates typed values', () {
      final image = EncyclopediaImage(
        source: 'https://example.org/paul.jpg',
        altText: 'Paul',
        caption: 'Paul writing an epistle',
        credit: 'Example Museum',
        license: 'CC-BY-4.0',
        mimeType: 'IMAGE/JPEG',
        aspectRatio: 1.5,
        sha256: _digest('A'),
      );

      expect(EncyclopediaImage.fromJson(image.toJson()), image);
      expect(image.mimeType, 'image/jpeg');
      expect(image.sha256, _digest('a'));
      expect(
        () =>
            EncyclopediaImage(source: 'image.png', altText: '', aspectRatio: 0),
        throwsArgumentError,
      );
      expect(
        () => EncyclopediaImage(
          source: 'image.png',
          altText: '',
          mimeType: 'text/plain',
        ),
        throwsArgumentError,
      );
    });

    test('imports structured citations and rich image frontmatter', () async {
      final root = await Directory.systemTemp.createTemp(
        'bible-pedia-authoring-',
      );
      addTearDown(() => root.delete(recursive: true));
      final vault = Directory(p.join(root.path, 'vault'));
      final output = Directory(p.join(root.path, 'data'));
      final concepts = Directory(p.join(vault.path, 'Concepts'));
      await concepts.create(recursive: true);
      await File(p.join(concepts.path, 'Grace.md')).writeAsString('''
---
id: concept/grace
keyPassages:
  - John 1:5
citations:
  - {passage: "John 1:1", role: definition}
  - {passage: "John 1:2", role: background}
references:
  - {passage: "John 1:3", role: key}
  - John 1:4
images:
  - source: https://example.org/grace.jpg
    altText: Grace illustration
    caption: An illustration of grace
    credit: Example Archive
    license: CC-BY-4.0
    mimeType: IMAGE/JPEG
    aspectRatio: "16:9"
    sha256: ${_digest('A')}
---
Grace.
''');

      final report = await ObsidianVaultImporter(
        categories: [
          CategoryDescriptor(
            id: 'concept',
            label: 'מושגים',
            entryType: EntryType.concept,
          ),
        ],
      ).importVault(vaultDirectory: vault, outputDirectory: output);
      final entry = report.entries.single;

      expect(entry.bibleReferences.map((citation) => citation.role), [
        CitationRole.keyPassage,
        CitationRole.definition,
        CitationRole.background,
        CitationRole.keyPassage,
        CitationRole.mention,
      ]);
      final image = entry.images.single;
      expect(image.altText, 'Grace illustration');
      expect(image.caption, 'An illustration of grace');
      expect(image.credit, 'Example Archive');
      expect(image.license, 'CC-BY-4.0');
      expect(image.mimeType, 'image/jpeg');
      expect(image.aspectRatio, closeTo(16 / 9, 0.000001));
      expect(image.sha256, _digest('a'));

      final bundle = BibleEncyclopediaBundle.fromJsonString(
        await File(
          p.join(output.path, 'encyclopedia.bundle.json'),
        ).readAsString(),
      );
      expect(bundle.entries.single.images.single, image);
      expect(bundle.categoryById('concept')?.label, 'מושגים');
    });

    test(
      'imports relationship targets and canonicalizes direct legacy IDs',
      () async {
        final root = await Directory.systemTemp.createTemp(
          'bible-pedia-relationships-',
        );
        addTearDown(() => root.delete(recursive: true));
        final vault = Directory(p.join(root.path, 'vault'));
        final output = Directory(p.join(root.path, 'data'));
        final people = Directory(p.join(vault.path, 'Persons'));
        await people.create(recursive: true);
        await File(p.join(people.path, 'Terah.md')).writeAsString('''
---
id: person/terah
legacyIds:
  - Person_Terah
---
Terah.
''');
        await File(p.join(people.path, 'Abraham.md')).writeAsString('''
---
id: person/abraham
relationships:
  - target: Terah
    label: "Father: Terah"
    kind: parent
  - entryId: Person_Terah
    label: Ancestor record
    kind: ancestor
---
Abraham knew [[Terah|Father: Terah]].
''');

        final report = await const ObsidianVaultImporter().importVault(
          vaultDirectory: vault,
          outputDirectory: output,
        );
        final abraham = report.entries.singleWhere(
          (entry) => entry.id == 'person/abraham',
        );

        expect(abraham.relatedEntries, hasLength(2));
        expect(abraham.relatedEntries[0].target, 'Terah');
        expect(abraham.relatedEntries[0].label, 'Father: Terah');
        expect(abraham.relatedEntries[0].entryId, 'person/terah');
        expect(abraham.relatedEntries[0].kind, 'parent');
        expect(abraham.relatedEntries[1].target, 'Terah');
        expect(abraham.relatedEntries[1].label, 'Ancestor record');
        expect(abraham.relatedEntries[1].entryId, 'person/terah');
        expect(abraham.relatedEntries[1].kind, 'ancestor');
        expect(
          abraham.descriptionMarkdown,
          contains('[Father: Terah](entry://person/terah)'),
        );

        final restored = BibleEncyclopediaBundle.fromJsonString(
          await File(
            p.join(output.path, 'encyclopedia.bundle.json'),
          ).readAsString(),
        );
        expect(
          restored['person/abraham']!.relatedEntries,
          abraham.relatedEntries,
        );
      },
    );

    test('rejects a structured relationship without a target or ID', () async {
      final root = await Directory.systemTemp.createTemp(
        'bible-pedia-relationship-error-',
      );
      addTearDown(() => root.delete(recursive: true));
      final vault = Directory(p.join(root.path, 'vault'));
      final people = Directory(p.join(vault.path, 'Persons'));
      await people.create(recursive: true);
      await File(p.join(people.path, 'Abraham.md')).writeAsString('''
---
id: person/abraham
relationships:
  - {label: Missing target}
---
Abraham.
''');

      await expectLater(
        const ObsidianVaultImporter().importVault(
          vaultDirectory: vault,
          outputDirectory: Directory(p.join(root.path, 'data')),
        ),
        throwsA(
          isA<FormatException>().having(
            (error) => error.message,
            'message',
            allOf(contains('relationships[0]'), contains('target or entryId')),
          ),
        ),
      );
    });

    test(
      'rejects a structured relationship with both a target and an ID',
      () async {
        final root = await Directory.systemTemp.createTemp(
          'bible-pedia-relationship-conflict-',
        );
        addTearDown(() => root.delete(recursive: true));
        final vault = Directory(p.join(root.path, 'vault'));
        final people = Directory(p.join(vault.path, 'Persons'));
        await people.create(recursive: true);
        await File(p.join(people.path, 'Abraham.md')).writeAsString('''
---
id: person/abraham
relationships:
  - target: Isaac
    entryId: person/terah
---
Abraham.
''');

        await expectLater(
          const ObsidianVaultImporter().importVault(
            vaultDirectory: vault,
            outputDirectory: Directory(p.join(root.path, 'data')),
          ),
          throwsA(
            isA<FormatException>().having(
              (error) => error.message,
              'message',
              allOf(
                contains('relationships[0]'),
                contains('exactly one of target or entryId'),
              ),
            ),
          ),
        );
      },
    );

    test('library release mode requires reproducible revisions', () async {
      final root = await Directory.systemTemp.createTemp(
        'bible-pedia-release-',
      );
      addTearDown(() => root.delete(recursive: true));
      final vault = Directory(p.join(root.path, 'vault'));
      await vault.create();

      await expectLater(
        const ObsidianVaultImporter(releaseMode: true).importVault(
          vaultDirectory: vault,
          outputDirectory: Directory(p.join(root.path, 'missing-metadata')),
        ),
        throwsA(
          isA<ArgumentError>().having(
            (error) => error.message,
            'message',
            contains('contentVersion, sourceRevision, generatorRevision'),
          ),
        ),
      );

      final report =
          await ObsidianVaultImporter(
            releaseMode: true,
            contentVersion: '2026.08.10',
            provenance: BundleProvenance(
              generatorName: 'test',
              generatorVersion: '1',
              generatorRevision: 'generator-abc',
              sourceRevision: 'source-def',
            ),
          ).importVault(
            vaultDirectory: vault,
            outputDirectory: Directory(p.join(root.path, 'complete-metadata')),
          );
      expect(report.entryCount, 0);
    });
  });

  group('authoring CLI', () {
    test('loads localized categories in release mode', () async {
      final root = await Directory.systemTemp.createTemp(
        'bible-pedia-categories-',
      );
      addTearDown(() => root.delete(recursive: true));
      final vault = Directory(p.join(root.path, 'vault'));
      final output = Directory(p.join(root.path, 'data'));
      final categories = File(p.join(root.path, 'categories.json'));
      await vault.create();
      await categories.writeAsString(
        jsonEncode([
          {
            'id': 'person',
            'label': 'אנשים',
            'entryType': 'person',
            'description': 'דמויות מן המקרא',
          },
        ]),
      );

      final result = await _runCli([
        'import',
        '--vault',
        vault.path,
        '--output',
        output.path,
        '--categories-file',
        categories.path,
        '--release',
        '--content-version',
        '2026.08.10',
        '--source-revision',
        'source-abc',
        '--generator-revision',
        'generator-def',
      ]);

      expect(result.exitCode, 0, reason: result.stderr);
      final bundle = BibleEncyclopediaBundle.fromJsonString(
        await File(
          p.join(output.path, 'encyclopedia.bundle.json'),
        ).readAsString(),
      );
      expect(bundle.categories.single.label, 'אנשים');
      expect(bundle.categories.single.description, 'דמויות מן המקרא');
    });

    test('release mode rejects implicit or missing revisions', () async {
      final root = await Directory.systemTemp.createTemp(
        'bible-pedia-release-cli-',
      );
      addTearDown(() => root.delete(recursive: true));
      final vault = Directory(p.join(root.path, 'vault'));
      await vault.create();

      final result = await _runCli([
        'import',
        '--vault',
        vault.path,
        '--release',
      ]);

      expect(result.exitCode, 64);
      expect(result.stderr, contains('--content-version'));
      expect(result.stderr, contains('--source-revision'));
      expect(result.stderr, contains('--generator-revision'));
    });

    test(
      'reports duplicate category IDs with file and index context',
      () async {
        final root = await Directory.systemTemp.createTemp(
          'bible-pedia-duplicate-categories-',
        );
        addTearDown(() => root.delete(recursive: true));
        final vault = Directory(p.join(root.path, 'vault'));
        final categories = File(p.join(root.path, 'categories.json'));
        await vault.create();
        await categories.writeAsString(
          jsonEncode([
            {'id': 'person', 'label': 'People', 'entryType': 'person'},
            {'id': 'person', 'label': 'Persons', 'entryType': 'person'},
          ]),
        );

        final result = await _runCli([
          'import',
          '--vault',
          vault.path,
          '--categories-file',
          categories.path,
        ]);

        expect(result.exitCode, 65);
        expect(result.stderr, contains(categories.path));
        expect(result.stderr, contains('duplicate category ID "person"'));
        expect(result.stderr, contains('index 1'));
      },
    );
  });
}

Future<ProcessResult> _runCli(List<String> arguments) => Process.run(
  Platform.resolvedExecutable,
  ['run', 'bin/bible_pedia_dart.dart', ...arguments],
  workingDirectory: Directory.current.path,
);

String _digest(String character) => List.filled(64, character).join();

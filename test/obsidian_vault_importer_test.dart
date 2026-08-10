import 'dart:io';

import 'package:bible_pedia_dart/bible_pedia_io.dart';
import 'package:crypto/crypto.dart';
import 'package:test/test.dart';

void main() {
  group('ObsidianVaultImporter', () {
    late Directory temporaryDirectory;
    late Directory vaultDirectory;
    late Directory outputDirectory;

    setUp(() async {
      temporaryDirectory = await Directory.systemTemp.createTemp(
        'bible_pedia_importer_test_',
      );
      vaultDirectory = Directory(
        '${temporaryDirectory.path}${Platform.pathSeparator}vault',
      );
      outputDirectory = Directory(
        '${temporaryDirectory.path}${Platform.pathSeparator}data',
      );
      await vaultDirectory.create();
    });

    tearDown(() async {
      if (await temporaryDirectory.exists()) {
        await temporaryDirectory.delete(recursive: true);
      }
    });

    test('creates portable entry JSON, links, citations, and images', () async {
      final people = Directory(
        '${vaultDirectory.path}${Platform.pathSeparator}Persons',
      );
      final attachments = Directory(
        '${vaultDirectory.path}${Platform.pathSeparator}attachments',
      );
      await people.create();
      await attachments.create();
      await File(
        '${attachments.path}${Platform.pathSeparator}100% faith.png',
      ).writeAsBytes([0x89, 0x50, 0x4e, 0x47]);
      await File(
        '${people.path}${Platform.pathSeparator}Isaac.md',
      ).writeAsString('Mentioned in:\nGenesis 21:3\n');
      await File(
        '${people.path}${Platform.pathSeparator}Abraham.md',
      ).writeAsString('''
---
tags:
  - patriarch
images:
  - attachments/100% faith.png
---
aka Abram aka Avram

Father of [[Isaac]].

![[attachments/100% faith.png|Portrait]]

Mentioned in:
Genesis 12:1-3
Genesis 12:1-3
''');

      final report =
          await const ObsidianVaultImporter(
            contentLanguageCode: 'EN-us',
            contentVersion: '2026.08.02-test',
          ).importVault(
            vaultDirectory: vaultDirectory,
            outputDirectory: outputDirectory,
          );

      expect(report.entryCount, 2);
      expect(report.referenceCount, 2);
      expect(report.discoveredImageCount, 1);
      expect(report.copiedImageCount, 1);
      expect(
        report.warnings.map((warning) => warning.message),
        contains('Ignored duplicate Bible reference "Genesis 12:1-3".'),
      );

      final artifact = await JsonEncyclopediaRepository.fromDirectory(
        outputDirectory,
      ).load();
      final encyclopedia = artifact.dataset;
      final bundleFile = File(
        '${outputDirectory.path}${Platform.pathSeparator}'
        'encyclopedia.bundle.json',
      );
      final bundle = BibleEncyclopediaBundle.fromUtf8Bytes(
        await bundleFile.readAsBytes(),
      );
      expect(bundle.languageCode, 'en-us');
      expect(bundle.contentVersion, '2026.08.02-test');
      expect(bundle.encyclopedia, encyclopedia.encyclopedia);
      final abraham = encyclopedia['person/abraham'];
      expect(abraham, isNotNull);
      expect(abraham!.aliases, ['Abram', 'Avram']);
      expect(abraham.tags, ['patriarch']);
      expect(
        abraham.descriptionMarkdown,
        'Father of [Isaac](entry://person/isaac).\n\n'
        '![Portrait](<images/person/abraham/100% faith.png>)',
      );
      expect(abraham.bibleReferences.single.sourceText, 'Genesis 12:1-3');
      expect(
        abraham.bibleReferences.single.passage.toString(),
        'Genesis 12:1-3',
      );
      expect(abraham.relatedEntries.single.entryId, 'person/isaac');
      expect(
        abraham.images.single.source,
        'images/person/abraham/100% faith.png',
      );
      expect(abraham.images.single.altText, 'Portrait');
      expect(
        abraham.images.single.sha256,
        sha256.convert([0x89, 0x50, 0x4e, 0x47]).toString(),
      );
      expect(
        await File(
          '${outputDirectory.path}${Platform.pathSeparator}'
          'images${Platform.pathSeparator}person${Platform.pathSeparator}'
          'abraham${Platform.pathSeparator}100% faith.png',
        ).exists(),
        isTrue,
      );
    });

    test('sanitizes every ID segment and DEL in destinations', () async {
      final concepts = Directory(
        '${vaultDirectory.path}${Platform.pathSeparator}Concepts',
      );
      await concepts.create();
      const sourceImageName = 'portrait\u007f.png';
      await File(
        '${vaultDirectory.path}${Platform.pathSeparator}$sourceImageName',
      ).writeAsBytes([1, 2, 3]);
      await File(
        '${concepts.path}${Platform.pathSeparator}Portable.md',
      ).writeAsString('''
---
id: con/lpt1
---
![Portrait]($sourceImageName)
''');

      final report = await const ObsidianVaultImporter().importVault(
        vaultDirectory: vaultDirectory,
        outputDirectory: outputDirectory,
      );

      final entry = report.entries.single;
      expect(entry.id, 'con/lpt1');
      expect(entry.images.single.source, 'images/_con/_lpt1/portrait-.png');
      expect(
        await File(
          '${outputDirectory.path}${Platform.pathSeparator}entries'
          '${Platform.pathSeparator}_con${Platform.pathSeparator}_lpt1.json',
        ).exists(),
        isTrue,
      );
      expect(
        await File(
          '${outputDirectory.path}${Platform.pathSeparator}images'
          '${Platform.pathSeparator}_con${Platform.pathSeparator}_lpt1'
          '${Platform.pathSeparator}portrait-.png',
        ).exists(),
        isTrue,
      );

      final restoredArtifact = await JsonEncyclopediaRepository.fromDirectory(
        outputDirectory,
      ).load();
      final restored = restoredArtifact.dataset;
      expect(restored['con/lpt1'], entry);
    });

    test('decodes local image paths before classifying extensions', () async {
      final concepts = Directory(
        '${vaultDirectory.path}${Platform.pathSeparator}Concepts',
      );
      await concepts.create();
      await File(
        '${vaultDirectory.path}${Platform.pathSeparator}portrait.png',
      ).writeAsBytes([1, 2, 3]);
      await File(
        '${concepts.path}${Platform.pathSeparator}Encoded.md',
      ).writeAsString('''
---
id: concept/encoded
---
![Portrait](portrait%2Epng?cache=1#hero)
''');

      final report = await const ObsidianVaultImporter().importVault(
        vaultDirectory: vaultDirectory,
        outputDirectory: outputDirectory,
      );

      final entry = report.entries.single;
      expect(entry.images.single.source, 'images/concept/encoded/portrait.png');
      expect(
        entry.descriptionMarkdown,
        '![Portrait](images/concept/encoded/portrait.png)',
      );
      expect(
        await File(
          '${outputDirectory.path}${Platform.pathSeparator}images'
          '${Platform.pathSeparator}concept${Platform.pathSeparator}encoded'
          '${Platform.pathSeparator}portrait.png',
        ).exists(),
        isTrue,
      );
    });

    test('preserves decoded filename whitespace until sanitization', () async {
      final concepts = Directory(
        '${vaultDirectory.path}${Platform.pathSeparator}Concepts',
      );
      await concepts.create();
      await File(
        '${vaultDirectory.path}${Platform.pathSeparator}'
        'trailing.png.\u00a0',
      ).writeAsBytes([1, 2, 3]);
      await File(
        '${concepts.path}${Platform.pathSeparator}EncodedWhitespace.md',
      ).writeAsString('''
---
id: concept/encoded-whitespace
---
![Trailing](trailing.png.%C2%A0)
''');

      final report = await const ObsidianVaultImporter().importVault(
        vaultDirectory: vaultDirectory,
        outputDirectory: outputDirectory,
      );

      final entry = report.entries.single;
      expect(
        entry.images.single.source,
        'images/concept/encoded-whitespace/trailing.png',
      );
      expect(
        entry.descriptionMarkdown,
        '![Trailing](images/concept/encoded-whitespace/trailing.png)',
      );
      expect(
        report.warnings.where(
          (warning) => warning.message.contains('Could not resolve image'),
        ),
        isEmpty,
      );
    });

    test(
      'sanitizes reserved, trailing, and C0 image basename characters',
      () async {
        final concepts = Directory(
          '${vaultDirectory.path}${Platform.pathSeparator}Concepts',
        );
        await concepts.create();
        const sourceNames = ['CON.png', 'trailing.png. ', 'control\u001f.png'];
        for (final sourceName in sourceNames) {
          await File(
            '${vaultDirectory.path}${Platform.pathSeparator}$sourceName',
          ).writeAsBytes([1, 2, 3]);
        }
        await File(
          '${concepts.path}${Platform.pathSeparator}Reserved.md',
        ).writeAsString('''
---
id: concept/reserved
---
![Reserved](CON.png)
![Trailing](trailing.png.%20)
![Control](control%1F.png)
''');

        final report = await const ObsidianVaultImporter().importVault(
          vaultDirectory: vaultDirectory,
          outputDirectory: outputDirectory,
        );

        final entry = report.entries.single;
        expect(entry.images.map((image) => image.source), [
          'images/concept/reserved/_CON.png',
          'images/concept/reserved/trailing.png',
          'images/concept/reserved/control-.png',
        ]);
        expect(
          entry.descriptionMarkdown,
          '![Reserved](images/concept/reserved/_CON.png)\n'
          '![Trailing](images/concept/reserved/trailing.png)\n'
          '![Control](images/concept/reserved/control-.png)',
        );
        expect(
          report.warnings.where(
            (warning) => warning.message.contains('Could not resolve image'),
          ),
          isEmpty,
        );
        for (final basename in ['_CON.png', 'trailing.png', 'control-.png']) {
          expect(
            await File(
              '${outputDirectory.path}${Platform.pathSeparator}images'
              '${Platform.pathSeparator}concept'
              '${Platform.pathSeparator}reserved'
              '${Platform.pathSeparator}$basename',
            ).exists(),
            isTrue,
          );
        }
      },
      skip: Platform.isWindows
          ? 'Windows cannot create these intentionally non-portable sources.'
          : false,
    );

    test(
      'keeps unresolved links readable and reports bad references',
      () async {
        final concepts = Directory(
          '${vaultDirectory.path}${Platform.pathSeparator}Concepts',
        );
        await concepts.create();
        await File(
          '${concepts.path}${Platform.pathSeparator}Example.md',
        ).writeAsString('''
Related to [[Missing Page]].

![Secret](../../secret.png)

Mentioned in:
Not a reference
''');

        final report = await const ObsidianVaultImporter().importVault(
          vaultDirectory: vaultDirectory,
          outputDirectory: outputDirectory,
        );
        final entry = report.entries.single;

        expect(entry.descriptionMarkdown, 'Related to Missing Page.\n\nSecret');
        expect(entry.images, isEmpty);
        expect(entry.bibleReferences, isEmpty);
        expect(entry.relatedEntries.single.entryId, isNull);
        expect(
          report.warnings.map((warning) => warning.message),
          containsAll([
            'Could not parse Bible reference "Not a reference".',
            'Unresolved wiki link "Missing Page".',
            'Could not resolve image "../../secret.png".',
          ]),
        );
      },
    );

    test('reads links from YAML descriptions and rejects non-images', () async {
      final people = Directory(
        '${vaultDirectory.path}${Platform.pathSeparator}Persons',
      );
      await people.create();
      await File(
        '${people.path}${Platform.pathSeparator}Isaac.md',
      ).writeAsString('Mentioned in:\nGenesis 21:3\n');
      await File(
        '${vaultDirectory.path}${Platform.pathSeparator}private.json',
      ).writeAsString('{"secret":true}');
      await File(
        '${people.path}${Platform.pathSeparator}Abraham.md',
      ).writeAsString('''
---
description: "Father of [[Isaac|]]."
images:
  - private.json
---
Mentioned in:
Genesis 12:1
''');

      final report = await const ObsidianVaultImporter().importVault(
        vaultDirectory: vaultDirectory,
        outputDirectory: outputDirectory,
      );
      final abraham = report.entries.singleWhere(
        (entry) => entry.id == 'person/abraham',
      );

      expect(
        abraham.descriptionMarkdown,
        'Father of [Isaac](entry://person/isaac).',
      );
      expect(abraham.relatedEntries.single.entryId, 'person/isaac');
      expect(abraham.images, isEmpty);
      expect(
        report.warnings.map((warning) => warning.message),
        contains('Ignored unsupported image source "private.json".'),
      );
    });

    test('rejects output nested inside the source vault', () async {
      final nestedOutput = Directory(
        '${vaultDirectory.path}${Platform.pathSeparator}generated',
      );

      expect(
        () => const ObsidianVaultImporter().importVault(
          vaultDirectory: vaultDirectory,
          outputDirectory: nestedOutput,
        ),
        throwsArgumentError,
      );
    });

    test('rejects an output directory that contains the vault', () async {
      expect(
        () => const ObsidianVaultImporter().importVault(
          vaultDirectory: vaultDirectory,
          outputDirectory: temporaryDirectory,
        ),
        throwsArgumentError,
      );
      expect(await vaultDirectory.exists(), isTrue);
    });

    test('refuses to replace a non-owned non-empty directory', () async {
      final unrelatedFile = File(
        '${outputDirectory.path}${Platform.pathSeparator}keep.txt',
      );
      await outputDirectory.create();
      await unrelatedFile.writeAsString('keep me');

      expect(
        () => const ObsidianVaultImporter().importVault(
          vaultDirectory: vaultDirectory,
          outputDirectory: outputDirectory,
        ),
        throwsA(isA<FileSystemException>()),
      );
      expect(await unrelatedFile.readAsString(), 'keep me');
    });

    test('atomically replaces owned output and removes stale files', () async {
      final people = Directory(
        '${vaultDirectory.path}${Platform.pathSeparator}Persons',
      );
      await people.create();
      final note = File('${people.path}${Platform.pathSeparator}Adam.md');
      await note.writeAsString('Mentioned in:\nLuke 3:38\n');
      const importer = ObsidianVaultImporter();
      await importer.importVault(
        vaultDirectory: vaultDirectory,
        outputDirectory: outputDirectory,
      );
      final firstBundle = await File(
        '${outputDirectory.path}${Platform.pathSeparator}'
        'encyclopedia.bundle.json',
      ).readAsBytes();
      final staleFile = File(
        '${outputDirectory.path}${Platform.pathSeparator}entries'
        '${Platform.pathSeparator}person${Platform.pathSeparator}stale.json',
      );
      await staleFile.writeAsString('{}');

      await importer.importVault(
        vaultDirectory: vaultDirectory,
        outputDirectory: outputDirectory,
      );

      expect(await staleFile.exists(), isFalse);
      expect(
        await File(
          '${outputDirectory.path}${Platform.pathSeparator}'
          'encyclopedia.bundle.json',
        ).readAsBytes(),
        firstBundle,
      );
      expect(
        await File(
          '${outputDirectory.path}${Platform.pathSeparator}'
          '.bible-pedia-generated',
        ).exists(),
        isTrue,
      );
    });

    test('keeps explicit identity when a note title and path change', () async {
      final people = Directory(
        '${vaultDirectory.path}${Platform.pathSeparator}Persons',
      );
      await people.create();
      final original = File(
        '${people.path}${Platform.pathSeparator}Saul of Tarsus.md',
      );
      await original.writeAsString('''
---
id: person/paul-apostle
legacyIds:
  - person/saul-apostle
categoryId: apostles
title: Saul of Tarsus
---
An apostle.
''');

      const importer = ObsidianVaultImporter();
      final first = await importer.importVault(
        vaultDirectory: vaultDirectory,
        outputDirectory: outputDirectory,
      );
      expect(first.entries.single.id, 'person/paul-apostle');

      final movedDirectory = Directory(
        '${vaultDirectory.path}${Platform.pathSeparator}People'
        '${Platform.pathSeparator}Biographies',
      );
      await movedDirectory.create(recursive: true);
      final moved = await original.rename(
        '${movedDirectory.path}${Platform.pathSeparator}Paul the Apostle.md',
      );
      await moved.writeAsString('''
---
id: person/paul-apostle
legacyIds: [person/saul-apostle]
categoryId: apostles
title: Paul the Apostle
---
An apostle to the nations.
''');

      final second = await importer.importVault(
        vaultDirectory: vaultDirectory,
        outputDirectory: outputDirectory,
      );
      final entry = second.entries.single;
      final artifact = await JsonEncyclopediaRepository.fromDirectory(
        outputDirectory,
      ).load();
      final encyclopedia = artifact.dataset;

      expect(entry.id, 'person/paul-apostle');
      expect(entry.legacyIds, ['person/saul-apostle']);
      expect(entry.categoryId, 'apostles');
      expect(entry.title, 'Paul the Apostle');
      expect(entry.sourcePath, 'People/Biographies/Paul the Apostle.md');
      expect(encyclopedia.entryById('person/paul-apostle'), entry);
      expect(
        encyclopedia.entryById('person/saul-apostle'),
        same(encyclopedia.entryById('person/paul-apostle')),
      );
      expect(
        await File(
          '${outputDirectory.path}${Platform.pathSeparator}entries'
          '${Platform.pathSeparator}person${Platform.pathSeparator}'
          'paul-apostle.json',
        ).exists(),
        isTrue,
      );
    });

    test('derives a stable category slug from an unknown folder', () async {
      final organizations = Directory(
        '${vaultDirectory.path}${Platform.pathSeparator}Organizations',
      );
      await organizations.create();
      await File(
        '${organizations.path}${Platform.pathSeparator}Sanhedrin.md',
      ).writeAsString('A council.');

      final report = await const ObsidianVaultImporter().importVault(
        vaultDirectory: vaultDirectory,
        outputDirectory: outputDirectory,
      );

      expect(report.entries.single.type, EntryType.other);
      expect(report.entries.single.categoryId, 'organizations');
      final bundle = BibleEncyclopediaBundle.fromUtf8Bytes(
        await File(
          '${outputDirectory.path}${Platform.pathSeparator}'
          'encyclopedia.bundle.json',
        ).readAsBytes(),
      );
      expect(bundle.categoryById('organizations')?.label, 'Organizations');
      expect(bundle.categoryById('organizations')?.entryType, EntryType.other);
    });

    test('imports curated key passages with citation roles', () async {
      final concepts = Directory(
        '${vaultDirectory.path}${Platform.pathSeparator}Concepts',
      );
      await concepts.create();
      await File(
        '${concepts.path}${Platform.pathSeparator}Grace.md',
      ).writeAsString('''
---
id: concept/grace
keyPassages:
  - John 1:16
references:
  - John 1:17
---
Grace.
''');

      final report = await const ObsidianVaultImporter().importVault(
        vaultDirectory: vaultDirectory,
        outputDirectory: outputDirectory,
      );

      expect(
        report.entries.single.bibleReferences.map((citation) => citation.role),
        [CitationRole.keyPassage, CitationRole.mention],
      );
    });

    test('rejects invalid explicit IDs without replacing output', () async {
      final people = Directory(
        '${vaultDirectory.path}${Platform.pathSeparator}Persons',
      );
      await people.create();
      final note = File('${people.path}${Platform.pathSeparator}Paul.md');
      await note.writeAsString('''
---
id: person/paul
---
Description.
''');
      const importer = ObsidianVaultImporter();
      await importer.importVault(
        vaultDirectory: vaultDirectory,
        outputDirectory: outputDirectory,
      );
      final bundleFile = File(
        '${outputDirectory.path}${Platform.pathSeparator}'
        'encyclopedia.bundle.json',
      );
      final originalBundle = await bundleFile.readAsBytes();

      await note.writeAsString('''
---
id: Person/Paul the Apostle
---
Description.
''');

      await expectLater(
        importer.importVault(
          vaultDirectory: vaultDirectory,
          outputDirectory: outputDirectory,
        ),
        throwsA(
          isA<FormatException>()
              .having(
                (error) => error.message,
                'message',
                contains('Persons/Paul.md'),
              )
              .having(
                (error) => error.message,
                'message',
                contains('frontmatter "id"'),
              ),
        ),
      );
      expect(await bundleFile.readAsBytes(), originalBundle);
    });

    test('strict identity mode rejects notes without explicit IDs', () async {
      final people = Directory(
        '${vaultDirectory.path}${Platform.pathSeparator}Persons',
      );
      await people.create();
      await File(
        '${people.path}${Platform.pathSeparator}Paul.md',
      ).writeAsString('Description.');

      await expectLater(
        const ObsidianVaultImporter(requireExplicitIds: true).importVault(
          vaultDirectory: vaultDirectory,
          outputDirectory: outputDirectory,
        ),
        throwsA(
          isA<FormatException>()
              .having(
                (error) => error.message,
                'message',
                contains('Persons/Paul.md'),
              )
              .having(
                (error) => error.message,
                'message',
                contains('missing required immutable frontmatter "id"'),
              ),
        ),
      );
      expect(await outputDirectory.exists(), isFalse);
    });

    test('invalid frontmatter never falls back to a generated ID', () async {
      final people = Directory(
        '${vaultDirectory.path}${Platform.pathSeparator}Persons',
      );
      await people.create();
      await File(
        '${people.path}${Platform.pathSeparator}Paul.md',
      ).writeAsString('---\nid: [broken\n---\nDescription.');

      await expectLater(
        const ObsidianVaultImporter().importVault(
          vaultDirectory: vaultDirectory,
          outputDirectory: outputDirectory,
        ),
        throwsA(
          isA<FormatException>().having(
            (error) => error.message,
            'message',
            contains('invalid YAML frontmatter'),
          ),
        ),
      );
      expect(await outputDirectory.exists(), isFalse);
    });

    test('strict warnings do not replace the last good output', () async {
      final people = Directory(
        '${vaultDirectory.path}${Platform.pathSeparator}Persons',
      );
      await people.create();
      final note = File('${people.path}${Platform.pathSeparator}Paul.md');
      await note.writeAsString('Mentioned in:\nJohn 1:1\n');
      const importer = ObsidianVaultImporter();
      await importer.importVault(
        vaultDirectory: vaultDirectory,
        outputDirectory: outputDirectory,
      );
      final bundleFile = File(
        '${outputDirectory.path}${Platform.pathSeparator}'
        'encyclopedia.bundle.json',
      );
      final originalBundle = await bundleFile.readAsBytes();
      await note.writeAsString('Mentioned in:\nJohn 1:1\nJohn 1:1\n');

      await expectLater(
        importer.importVault(
          vaultDirectory: vaultDirectory,
          outputDirectory: outputDirectory,
          failOnWarnings: true,
        ),
        throwsA(
          isA<FormatException>().having(
            (error) => error.message,
            'message',
            contains('strict import rejected 1 warning'),
          ),
        ),
      );
      expect(await bundleFile.readAsBytes(), originalBundle);
    });

    test('rejects generated ID collisions deterministically', () async {
      final people = Directory(
        '${vaultDirectory.path}${Platform.pathSeparator}Persons',
      );
      await people.create();
      await File(
        '${people.path}${Platform.pathSeparator}Zeta.md',
      ).writeAsString('---\ntitle: Shared Name\n---\nSecond.');
      await File(
        '${people.path}${Platform.pathSeparator}Alpha.md',
      ).writeAsString('---\ntitle: Shared Name\n---\nFirst.');

      Future<String> importError() async {
        try {
          await const ObsidianVaultImporter().importVault(
            vaultDirectory: vaultDirectory,
            outputDirectory: outputDirectory,
          );
        } on FormatException catch (error) {
          return error.message;
        }
        fail('Expected a generated ID collision.');
      }

      final firstError = await importError();
      final secondError = await importError();
      expect(secondError, firstError);
      expect(
        firstError,
        contains('Entry ID collision for "person/shared-name"'),
      );
      expect(firstError, contains('Persons/Alpha.md'));
      expect(firstError, contains('Persons/Zeta.md'));
      expect(
        firstError.indexOf('Persons/Alpha.md'),
        lessThan(firstError.indexOf('Persons/Zeta.md')),
      );
      expect(await outputDirectory.exists(), isFalse);
    });
  });
}

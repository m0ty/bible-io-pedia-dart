import 'dart:io';

import 'package:bible_pedia_dart/bible_pedia_io.dart';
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

      final encyclopedia = await JsonEncyclopediaRepository.fromDirectory(
        outputDirectory,
      ).load();
      final bundleFile = File(
        '${outputDirectory.path}${Platform.pathSeparator}'
        'encyclopedia.bundle.json',
      );
      final bundle = BibleEncyclopediaBundle.fromUtf8Bytes(
        await bundleFile.readAsBytes(),
      );
      expect(bundle.languageCode, 'en-us');
      expect(bundle.contentVersion, '2026.08.02-test');
      expect(bundle.encyclopedia, encyclopedia);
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
        await File(
          '${outputDirectory.path}${Platform.pathSeparator}'
          'images${Platform.pathSeparator}person${Platform.pathSeparator}'
          'abraham${Platform.pathSeparator}100% faith.png',
        ).exists(),
        isTrue,
      );
    });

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
  });
}

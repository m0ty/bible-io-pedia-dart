import 'dart:io';

import 'package:bible_pedia_dart/bible_pedia_io.dart';
import 'package:crypto/crypto.dart';
import 'package:path/path.dart' as p;
import 'package:test/test.dart';

void main() {
  group('localized category authoring', () {
    test(
      'an explicit configured category determines a localized note type',
      () async {
        final fixture = await _ImportFixture.create();
        addTearDown(fixture.dispose);
        final localizedFolder = Directory(p.join(fixture.vault.path, 'אנשים'));
        await localizedFolder.create();
        await File(p.join(localizedFolder.path, 'אברהם.md')).writeAsString('''
---
id: person/abraham
categoryId: person
title: Abraham
---
Father of Isaac.
''');

        final report =
            await ObsidianVaultImporter(
              categories: [
                CategoryDescriptor(
                  id: 'person',
                  label: 'אנשים',
                  singularLabel: 'אדם',
                  entryType: EntryType.person,
                ),
              ],
            ).importVault(
              vaultDirectory: fixture.vault,
              outputDirectory: fixture.output,
            );

        expect(report.entries.single.type, EntryType.person);
        expect(report.entries.single.categoryId, 'person');
        final bundle = BibleEncyclopediaBundle.fromJsonString(
          await File(
            p.join(fixture.output.path, 'encyclopedia.bundle.json'),
          ).readAsString(),
        );
        expect(bundle.categoryById('person')?.label, 'אנשים');
        expect(bundle.categoryById('person')?.singularLabel, 'אדם');
      },
    );
  });

  group('image authoring integrity', () {
    test('preserves escaped and code-literal image and wiki syntax', () async {
      final fixture = await _ImportFixture.create();
      addTearDown(fixture.dispose);
      await fixture.writeBytes('Concepts/portrait.png', [1, 2, 3]);
      await fixture.writeNote('Concepts/Literals.md', r'''
---
id: concept/literals
---
Inline `![Code image](missing-inline.png)` and `[[Missing inline entry]]`.

\![Escaped image](missing-escaped.png)
\[[Escaped entry]]

```markdown
![Fenced image](missing-fenced.png)
![[missing-fenced-wiki.png]]
[[Missing fenced entry]]
```

![Real image](portrait.png)
''');

      final report = await fixture.runImport();
      final entry = report.entries.single;

      expect(entry.images, hasLength(1));
      expect(
        entry.images.single.source,
        'images/concept/literals/portrait.png',
      );
      expect(
        entry.descriptionMarkdown,
        contains(r'`![Code image](missing-inline.png)`'),
      );
      expect(
        entry.descriptionMarkdown,
        contains(r'`[[Missing inline entry]]`'),
      );
      expect(
        entry.descriptionMarkdown,
        contains(r'\![Escaped image](missing-escaped.png)'),
      );
      expect(entry.descriptionMarkdown, contains(r'\[[Escaped entry]]'));
      expect(
        entry.descriptionMarkdown,
        contains('''```markdown
![Fenced image](missing-fenced.png)
![[missing-fenced-wiki.png]]
[[Missing fenced entry]]
```'''),
      );
      expect(
        entry.descriptionMarkdown,
        contains('![Real image](images/concept/literals/portrait.png)'),
      );
      expect(
        report.warnings.map((warning) => warning.message).join('\n'),
        isNot(
          anyOf(
            contains('missing-'),
            contains('Missing inline'),
            contains('Missing fenced'),
          ),
        ),
      );
    });

    test('closes CRLF fenced code before processing later images', () async {
      final fixture = await _ImportFixture.create();
      addTearDown(fixture.dispose);
      await fixture.writeBytes('Concepts/portrait.png', [1, 2, 3]);
      await fixture.writeNote(
        'Concepts/Crlf.md',
        '```markdown\r\n'
            '![Fenced image](missing-fenced.png)\r\n'
            '```\r\n'
            '\r\n'
            '![Real image](portrait.png)\r\n',
      );

      final report = await fixture.runImport();
      final entry = report.entries.single;

      expect(entry.images, hasLength(1));
      expect(entry.images.single.source, 'images/concept/crlf/portrait.png');
      expect(
        entry.descriptionMarkdown,
        contains('![Fenced image](missing-fenced.png)'),
      );
      expect(
        entry.descriptionMarkdown,
        contains('![Real image](images/concept/crlf/portrait.png)'),
      );
      expect(
        report.warnings.map((warning) => warning.message).join('\n'),
        isNot(contains('missing-fenced.png')),
      );
    });

    test('imports balanced and angle-bracket image destinations', () async {
      final fixture = await _ImportFixture.create();
      addTearDown(fixture.dispose);
      await fixture.writeBytes('Concepts/nested_(one).png', [1]);
      await fixture.writeBytes('Concepts/angle)two.png', [2]);
      await fixture.writeNote('Concepts/Balanced.md', '''
---
id: concept/balanced
---
![Nested](nested_(one).png)
![Angle](<angle)two.png>)
''');

      final entry = (await fixture.runImport()).entries.single;

      expect(entry.images.map((image) => image.source), [
        'images/concept/balanced/nested_(one).png',
        'images/concept/balanced/angle)two.png',
      ]);
      expect(
        entry.descriptionMarkdown,
        contains('![Nested](<images/concept/balanced/nested_(one).png>)'),
      );
      expect(
        entry.descriptionMarkdown,
        contains('![Angle](<images/concept/balanced/angle)two.png>)'),
      );
    });

    test('rewrites reference images through compiled source spans', () async {
      final fixture = await _ImportFixture.create();
      addTearDown(fixture.dispose);
      await fixture.writeBytes('Concepts/reference portrait.png', [1, 2]);
      await fixture.writeNote('Concepts/Reference.md', '''
---
id: concept/reference
---
Before ![Reference portrait][portrait] after.

[portrait]: <reference portrait.png> "Authored title"
''');

      final entry = (await fixture.runImport()).entries.single;

      expect(entry.images, hasLength(1));
      expect(
        entry.images.single.source,
        'images/concept/reference/reference portrait.png',
      );
      expect(
        entry.descriptionMarkdown,
        contains(
          'Before ![Reference portrait]'
          '(<images/concept/reference/reference portrait.png>) after.',
        ),
      );
      expect(
        entry.descriptionMarkdown,
        contains('[portrait]: <reference portrait.png> "Authored title"'),
      );
    });

    test(
      'keeps case-sensitive remote sources distinct during rewrite',
      () async {
        final fixture = await _ImportFixture.create();
        addTearDown(fixture.dispose);
        await fixture.writeNote('Concepts/Case.md', '''
---
id: concept/case
---
![Upper](https://example.test/A.png)
![Lower](https://example.test/a.png)
''');

        final entry = (await fixture.runImport()).entries.single;
        expect(entry.images.map((image) => image.source), [
          'https://example.test/A.png',
          'https://example.test/a.png',
        ]);
        expect(
          entry.descriptionMarkdown,
          contains('https://example.test/A.png'),
        );
        expect(
          entry.descriptionMarkdown,
          contains('https://example.test/a.png'),
        );
      },
    );

    test(
      'deduplicates resolved local aliases and rewrites every occurrence',
      () async {
        final fixture = await _ImportFixture.create();
        addTearDown(fixture.dispose);
        await fixture.writeBytes('Concepts/portrait.png', [1, 2, 3, 4]);
        await fixture.writeNote('Concepts/Alias.md', '''
---
id: concept/alias
images:
  - source: portrait.png
    credit: Example Archive
---
![Direct](portrait.png)
![Alias](./portrait.png)
''');

        final report = await fixture.runImport();
        final entry = report.entries.single;
        final image = entry.images.single;
        expect(report.copiedImageCount, 1);
        expect(image.source, 'images/concept/alias/portrait.png');
        expect(image.altText, 'Direct');
        expect(image.credit, 'Example Archive');
        expect(
          entry.descriptionMarkdown,
          contains('![Direct](images/concept/alias/portrait.png)'),
        );
        expect(
          entry.descriptionMarkdown,
          contains('![Alias](images/concept/alias/portrait.png)'),
        );
        expect(entry.descriptionMarkdown, isNot(contains('portrait-2.png')));

        final copiedFiles = await Directory(
          p.join(fixture.output.path, 'images'),
        ).list(recursive: true).where((entity) => entity is File).toList();
        expect(copiedFiles, hasLength(1));
      },
    );

    test(
      'computes data URI hashes and rejects contradictory MIME metadata',
      () async {
        final fixture = await _ImportFixture.create();
        addTearDown(fixture.dispose);
        await fixture.writeNote('Concepts/Inline.md', '''
---
id: concept/inline
images:
  - source: data:image/png;base64,AA==
    altText: Inline
    mimeType: image/png
---
Inline image.
''');

        final image = (await fixture.runImport()).entries.single.images.single;
        expect(image.sha256, sha256.convert([0]).toString());

        final invalid = await _ImportFixture.create();
        addTearDown(invalid.dispose);
        await invalid.writeNote('Concepts/Invalid.md', '''
---
id: concept/invalid
images:
  - source: data:image/png;base64,AA==
    mimeType: image/jpeg
---
Invalid image.
''');
        await expectLater(
          invalid.runImport(),
          throwsA(
            isA<FormatException>()
                .having(
                  (error) => error.message,
                  'message',
                  contains('Invalid.md'),
                )
                .having(
                  (error) => error.message,
                  'message',
                  contains('mimeType'),
                ),
          ),
        );
      },
    );

    test('verifies local hashes and auto-populates a valid digest', () async {
      final fixture = await _ImportFixture.create();
      addTearDown(fixture.dispose);
      final bytes = <int>[1, 2, 3, 4];
      await fixture.writeBytes('Concepts/portrait.png', bytes);
      await fixture.writeNote('Concepts/Portrait.md', '''
---
id: concept/portrait
images:
  - source: portrait.png
    sha256: ${sha256.convert(bytes)}
---
Portrait.
''');
      final image = (await fixture.runImport()).entries.single.images.single;
      expect(image.sha256, sha256.convert(bytes).toString());

      final invalid = await _ImportFixture.create();
      addTearDown(invalid.dispose);
      await invalid.writeBytes('Concepts/portrait.png', bytes);
      await invalid.writeNote('Concepts/Portrait.md', '''
---
id: concept/portrait
images:
  - source: portrait.png
    sha256: "${List.filled(64, '0').join()}"
---
Portrait.
''');
      await expectLater(
        invalid.runImport(),
        throwsA(
          isA<FormatException>().having(
            (error) => error.message,
            'message',
            allOf(contains('Portrait.md'), contains('SHA-256')),
          ),
        ),
      );
    });

    test(
      'reports contextual validation and conflicting duplicate metadata',
      () async {
        final invalid = await _ImportFixture.create();
        addTearDown(invalid.dispose);
        await invalid.writeNote('Concepts/Invalid.md', '''
---
id: concept/invalid
images:
  - source: https://example.test/image.png
    aspectRatio: -1
---
Invalid image.
''');
        await expectLater(
          invalid.runImport(),
          throwsA(
            isA<FormatException>().having(
              (error) => error.message,
              'message',
              allOf(contains('Invalid.md'), contains('images[0].aspectRatio')),
            ),
          ),
        );

        final conflict = await _ImportFixture.create();
        addTearDown(conflict.dispose);
        await conflict.writeNote('Concepts/Conflict.md', '''
---
id: concept/conflict
images:
  - source: https://example.test/image.png
    license: CC-BY-4.0
  - source: https://example.test/image.png
    license: CC0-1.0
---
Conflicting image metadata.
''');
        await expectLater(
          conflict.runImport(),
          throwsA(
            isA<FormatException>().having(
              (error) => error.message,
              'message',
              allOf(contains('Conflict.md'), contains('license')),
            ),
          ),
        );
      },
    );
  });
}

final class _ImportFixture {
  _ImportFixture._(this.root, this.vault, this.output);

  final Directory root;
  final Directory vault;
  final Directory output;

  static Future<_ImportFixture> create() async {
    final root = await Directory.systemTemp.createTemp('pedia-media-');
    final vault = Directory(p.join(root.path, 'vault'));
    await vault.create();
    return _ImportFixture._(root, vault, Directory(p.join(root.path, 'data')));
  }

  Future<void> writeNote(String relativePath, String contents) async {
    final file = File(p.join(vault.path, relativePath));
    await file.parent.create(recursive: true);
    await file.writeAsString(contents);
  }

  Future<void> writeBytes(String relativePath, List<int> bytes) async {
    final file = File(p.join(vault.path, relativePath));
    await file.parent.create(recursive: true);
    await file.writeAsBytes(bytes);
  }

  Future<ObsidianImportReport> runImport() => const ObsidianVaultImporter()
      .importVault(vaultDirectory: vault, outputDirectory: output);

  Future<void> dispose() => root.delete(recursive: true);
}

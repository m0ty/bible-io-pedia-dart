import 'dart:convert';
import 'dart:io';

import 'package:bible_pedia_dart/bible_pedia_io.dart';
import 'package:path/path.dart' as p;
import 'package:test/test.dart';

void main() {
  test(
    'importer carries configured relationship kinds into the bundle',
    () async {
      final root = await Directory.systemTemp.createTemp(
        'bible-pedia-relationship-kinds-',
      );
      addTearDown(() => root.delete(recursive: true));
      final vault = Directory(p.join(root.path, 'vault'));
      final output = Directory(p.join(root.path, 'output'));
      await vault.create();
      await File(p.join(vault.path, 'Parent.md')).writeAsString('''
---
id: person/parent
---
Parent.
''');
      await File(p.join(vault.path, 'Child.md')).writeAsString('''
---
id: person/child
relationships:
  - {target: Parent, kind: parent}
---
Child.
''');

      await ObsidianVaultImporter(
        relationshipKinds: [
          RelationshipKindDescriptor(
            id: 'parent',
            outgoingLabel: 'Parent',
            incomingLabel: 'Child',
          ),
        ],
      ).importVault(vaultDirectory: vault, outputDirectory: output);

      final bundle = const BiblePediaBundleCodec().decodeString(
        await File(
          p.join(output.path, 'encyclopedia.bundle.json'),
        ).readAsString(),
      );
      expect(bundle.relationshipKindById('parent')?.incomingLabel, 'Child');
    },
  );

  test('configured importer rejects an undeclared authored kind', () async {
    final root = await Directory.systemTemp.createTemp(
      'bible-pedia-unknown-relationship-kind-',
    );
    addTearDown(() => root.delete(recursive: true));
    final vault = Directory(p.join(root.path, 'vault'));
    await vault.create();
    await File(p.join(vault.path, 'Entry.md')).writeAsString('''
---
id: person/entry
relationships:
  - {target: Missing, kind: sibling}
---
Entry.
''');

    await expectLater(
      ObsidianVaultImporter(
        relationshipKinds: [
          RelationshipKindDescriptor(
            id: 'parent',
            outgoingLabel: 'Parent',
            incomingLabel: 'Child',
          ),
        ],
      ).importVault(
        vaultDirectory: vault,
        outputDirectory: Directory(p.join(root.path, 'output')),
      ),
      throwsA(
        isA<FormatException>().having(
          (error) => error.message,
          'message',
          contains('relationship kind "sibling" is not declared'),
        ),
      ),
    );
  });

  test('CLI loads localized relationship-kind descriptors', () async {
    final root = await Directory.systemTemp.createTemp(
      'bible-pedia-relationship-kinds-cli-',
    );
    addTearDown(() => root.delete(recursive: true));
    final vault = Directory(p.join(root.path, 'vault'));
    final output = Directory(p.join(root.path, 'output'));
    final descriptors = File(p.join(root.path, 'relationships.json'));
    await vault.create();
    await descriptors.writeAsString(
      jsonEncode({
        'relationshipKinds': [
          {'id': 'parent', 'outgoingLabel': 'הורה', 'incomingLabel': 'ילד'},
        ],
      }),
    );

    final result = await Process.run(Platform.resolvedExecutable, [
      'run',
      'bin/bible_pedia_dart.dart',
      'import',
      '--vault',
      vault.path,
      '--output',
      output.path,
      '--relationship-kinds-file',
      descriptors.path,
    ], workingDirectory: Directory.current.path);

    expect(result.exitCode, 0, reason: '${result.stdout}\n${result.stderr}');
    final bundle = const BiblePediaBundleCodec().decodeString(
      await File(
        p.join(output.path, 'encyclopedia.bundle.json'),
      ).readAsString(),
    );
    expect(bundle.relationshipKindById('parent')?.outgoingLabel, 'הורה');
    expect(bundle.relationshipKindById('parent')?.incomingLabel, 'ילד');
  });
}

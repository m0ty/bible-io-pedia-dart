import 'dart:convert';
import 'dart:io';

import 'package:bible_pedia_dart/bible_pedia_io.dart';
import 'package:path/path.dart' as p;
import 'package:test/test.dart';

void main() {
  late Directory root;
  late Directory source;
  late Directory runtime;

  setUp(() async {
    root = await Directory.systemTemp.createTemp('bible-pedia-runtime-');
    addTearDown(() => root.delete(recursive: true));
    source = Directory(p.join(root.path, 'data'));
    runtime = Directory(p.join(root.path, 'runtime'));
    await source.create();

    final bundle = BibleEncyclopediaBundle(
      datasetId: 'test-pedia',
      languageCode: 'en',
      contentVersion: '1.2.3',
      entries: [
        EncyclopediaEntry(
          id: 'person/test',
          title: 'Test',
          type: EntryType.person,
          descriptionMarkdown: '',
          images: [
            EncyclopediaImage(
              source: 'images/people/test.png',
              altText: 'Test',
            ),
          ],
          sourcePath: 'People/Test.md',
        ),
      ],
      coverage: EditorialCoverage.gospels(),
      provenance: BundleProvenance(
        generatorName: 'test',
        generatorVersion: '1',
        sourceRevision: 'source-123',
      ),
      rights: ContentRights(
        license: 'CC-BY-4.0',
        attribution: 'Test contributors',
      ),
    );
    await File(
      p.join(source.path, 'encyclopedia.bundle.json'),
    ).writeAsString(bundle.toJsonString(prettyPrint: true));
    final entry = bundle.entries.single;
    final entryPath = p.join('entries', 'person', 'test.json');
    final entryFile = File(p.join(source.path, entryPath));
    await entryFile.parent.create(recursive: true);
    await entryFile.writeAsString(jsonEncode(entry.toJson()));
    await File(p.join(source.path, 'manifest.json')).writeAsString(
      jsonEncode({
        'schemaVersion': 1,
        'entries': [
          {
            'id': entry.id,
            'legacyIds': entry.legacyIds,
            'title': entry.title,
            'type': entry.type.name,
            'categoryId': entry.categoryId,
            'path': entryPath.replaceAll('\\', '/'),
          },
        ],
      }),
    );
    final image = File(p.join(source.path, 'images', 'people', 'test.png'));
    await image.parent.create(recursive: true);
    await image.writeAsBytes([0x89, 0x50, 0x4e, 0x47]);
  });

  test('exports compact bundle, images, metadata, and hashes', () async {
    final report = await RuntimeArtifact.export(
      sourceDirectory: source,
      outputDirectory: runtime,
    );

    expect(report.bundle.datasetId, 'test-pedia');
    expect(report.files.map((file) => file.path), [
      'encyclopedia.bundle.json',
      'images/people/test.png',
    ]);
    final manifest =
        jsonDecode(
              await File(
                p.join(runtime.path, 'runtime.manifest.json'),
              ).readAsString(),
            )
            as Map<String, dynamic>;
    expect(manifest['contentVersion'], '1.2.3');
    expect(manifest['coverage'], isA<Map<String, dynamic>>());
    expect(manifest['rights']['license'], 'CC-BY-4.0');
    final verified = await RuntimeArtifact.verify(runtime);
    expect(verified, isA<RuntimeArtifactReport>());
    expect(verified.artifact.dataset.datasetId, 'test-pedia');
    expect(verified.artifact.manifest.files, verified.files);
    expect(verified.artifact.resourceRoot.uri.isScheme('file'), isTrue);

    final loaded = await RuntimeArtifact.load(runtime);
    final localSource =
        loaded.dataset.entries.single.images.single.imageSource
            as LocalImageSource;
    final resource = loaded.resolveLocalImage(localSource);
    expect(resource.uri.path, endsWith('/images/people/test.png'));
    expect(resource.file.hasIntegrity, isTrue);
  });

  test('export rejects a symbolic-link source image root', () async {
    final bundleFile = File(p.join(source.path, 'encyclopedia.bundle.json'));
    final bundleJson = jsonDecode(await bundleFile.readAsString()) as Map;
    final bundleEntry = (bundleJson['entries'] as List).single as Map;
    bundleEntry['images'] = <Object?>[];
    await bundleFile.writeAsString(jsonEncode(bundleJson));

    final entryFile = File(
      p.join(source.path, 'entries', 'person', 'test.json'),
    );
    final entryJson = jsonDecode(await entryFile.readAsString()) as Map;
    entryJson['images'] = <Object?>[];
    await entryFile.writeAsString(jsonEncode(entryJson));

    final imageRoot = Directory(p.join(source.path, 'images'));
    await imageRoot.delete(recursive: true);
    final outside = Directory(p.join(root.path, 'outside-images'));
    await outside.create();
    await File(
      p.join(outside.path, 'unreferenced-secret.txt'),
    ).writeAsString('must not be exported');
    try {
      await Link(imageRoot.path).create(outside.path);
    } on FileSystemException {
      markTestSkipped('This platform cannot create directory links.');
      return;
    }

    await expectLater(
      RuntimeArtifact.export(sourceDirectory: source, outputDirectory: runtime),
      throwsA(
        isA<FileSystemException>().having(
          (error) => error.message,
          'message',
          anyOf(contains('symbolic link'), contains('outside')),
        ),
      ),
    );
    expect(await runtime.exists(), isFalse);
  });

  test('verification detects modified files', () async {
    await RuntimeArtifact.export(
      sourceDirectory: source,
      outputDirectory: runtime,
    );
    await File(
      p.join(runtime.path, 'images', 'people', 'test.png'),
    ).writeAsBytes([1, 2, 3]);

    expect(
      () => RuntimeArtifact.verify(runtime),
      throwsA(
        isA<FormatException>().having(
          (error) => error.message,
          'message',
          anyOf(contains('bytes'), contains('SHA-256')),
        ),
      ),
    );
  });

  test('export rejects image metadata with a false SHA-256 digest', () async {
    final bundleFile = File(p.join(source.path, 'encyclopedia.bundle.json'));
    final bundleJson = jsonDecode(await bundleFile.readAsString()) as Map;
    final bundleEntries = bundleJson['entries'] as List;
    final bundleImage =
        ((bundleEntries.single as Map)['images'] as List).single as Map;
    bundleImage['sha256'] = '0' * 64;
    await bundleFile.writeAsString(jsonEncode(bundleJson));

    final entryFile = File(
      p.join(source.path, 'entries', 'person', 'test.json'),
    );
    final entryJson = jsonDecode(await entryFile.readAsString()) as Map;
    final entryImage = (entryJson['images'] as List).single as Map;
    entryImage['sha256'] = '0' * 64;
    await entryFile.writeAsString(jsonEncode(entryJson));

    await expectLater(
      RuntimeArtifact.export(sourceDirectory: source, outputDirectory: runtime),
      throwsA(
        isA<FormatException>().having(
          (error) => error.message,
          'message',
          contains('declared SHA-256'),
        ),
      ),
    );
  });

  test('export rejects a stale bundle before replacing output', () async {
    await RuntimeArtifact.export(
      sourceDirectory: source,
      outputDirectory: runtime,
    );
    final sentinel = File(p.join(runtime.path, '.bible-pedia-runtime'));
    final originalSentinel = await sentinel.readAsBytes();
    final entryFile = File(
      p.join(source.path, 'entries', 'person', 'test.json'),
    );
    final entry = jsonDecode(await entryFile.readAsString()) as Map;
    entry['title'] = 'Changed only in the repository';
    await entryFile.writeAsString(jsonEncode(entry));
    final manifestFile = File(p.join(source.path, 'manifest.json'));
    final manifest = jsonDecode(await manifestFile.readAsString()) as Map;
    ((manifest['entries'] as List).single as Map)['title'] =
        'Changed only in the repository';
    await manifestFile.writeAsString(jsonEncode(manifest));

    await expectLater(
      RuntimeArtifact.export(sourceDirectory: source, outputDirectory: runtime),
      throwsA(
        isA<FormatException>().having(
          (error) => error.message,
          'message',
          contains('does not match manifest.json'),
        ),
      ),
    );
    expect(await sentinel.readAsBytes(), originalSentinel);
  });

  test('refuses to replace an unrelated output directory', () async {
    await runtime.create();
    await File(p.join(runtime.path, 'keep.txt')).writeAsString('keep');

    expect(
      () => RuntimeArtifact.export(
        sourceDirectory: source,
        outputDirectory: runtime,
      ),
      throwsA(isA<FileSystemException>()),
    );
    expect(await File(p.join(runtime.path, 'keep.txt')).readAsString(), 'keep');
  });

  test('validates source before replacing a managed artifact', () async {
    await RuntimeArtifact.export(
      sourceDirectory: source,
      outputDirectory: runtime,
    );
    final manifest = File(p.join(runtime.path, 'runtime.manifest.json'));
    final originalManifest = await manifest.readAsBytes();
    await File(p.join(source.path, 'images', 'people', 'test.png')).delete();

    await expectLater(
      RuntimeArtifact.export(sourceDirectory: source, outputDirectory: runtime),
      throwsA(
        isA<InvalidEncyclopediaContentException>().having(
          (error) => error.message,
          'message',
          contains('missing local resource'),
        ),
      ),
    );
    expect(await manifest.readAsBytes(), originalManifest);
  });

  test('requires the exact ownership sentinel before replacement', () async {
    await RuntimeArtifact.export(
      sourceDirectory: source,
      outputDirectory: runtime,
    );
    await File(
      p.join(runtime.path, '.bible-pedia-runtime'),
    ).writeAsString('forged');

    await expectLater(
      RuntimeArtifact.export(sourceDirectory: source, outputDirectory: runtime),
      throwsA(isA<FileSystemException>()),
    );
  });

  test(
    'accepts semantically equal metadata with reordered object keys',
    () async {
      await RuntimeArtifact.export(
        sourceDirectory: source,
        outputDirectory: runtime,
      );
      final manifestFile = File(p.join(runtime.path, 'runtime.manifest.json'));
      final manifest = jsonDecode(await manifestFile.readAsString()) as Map;
      final coverage = manifest['coverage'] as Map;
      manifest['coverage'] = {
        'books': coverage['books'],
        'defaultStatus': coverage['defaultStatus'],
      };
      await manifestFile.writeAsString(jsonEncode(manifest));

      await expectLater(
        RuntimeArtifact.verify(runtime),
        completion(isA<RuntimeArtifactReport>()),
      );
    },
  );

  test('rejects case-folded duplicate manifest paths', () async {
    await RuntimeArtifact.export(
      sourceDirectory: source,
      outputDirectory: runtime,
    );
    final manifestFile = File(p.join(runtime.path, 'runtime.manifest.json'));
    final manifest = jsonDecode(await manifestFile.readAsString()) as Map;
    final files = manifest['files'] as List;
    final bundleRecord = Map<String, Object?>.from(files.first as Map)
      ..['path'] = 'ENCYCLOPEDIA.BUNDLE.JSON';
    files.add(bundleRecord);
    await manifestFile.writeAsString(jsonEncode(manifest));

    await expectLater(
      RuntimeArtifact.verify(runtime),
      throwsA(
        isA<FormatException>().having(
          (error) => error.message,
          'message',
          contains('collide on case-insensitive file systems'),
        ),
      ),
    );
  });

  test('rejects case-folded file and directory prefix collisions', () async {
    await RuntimeArtifact.export(
      sourceDirectory: source,
      outputDirectory: runtime,
    );
    final manifestFile = File(p.join(runtime.path, 'runtime.manifest.json'));
    final manifest = jsonDecode(await manifestFile.readAsString()) as Map;
    final files = manifest['files'] as List;
    final bundleRecord = Map<String, Object?>.from(files.first as Map)
      ..['path'] = 'ENCYCLOPEDIA.BUNDLE.JSON/child';
    files.add(bundleRecord);
    await manifestFile.writeAsString(jsonEncode(manifest));

    await expectLater(
      RuntimeArtifact.verify(runtime),
      throwsA(
        isA<FormatException>().having(
          (error) => error.message,
          'message',
          contains('file/directory pair'),
        ),
      ),
    );
  });

  test('rejects payload names that are not cross-platform safe', () {
    for (final path in [
      'images/CON.png',
      'images/question?.png',
      'images/trailing-dot.',
      'images/trailing-space ',
      'images/control\u{7f}.png',
    ]) {
      expect(
        () => RuntimeArtifactFile(path: path, sha256: '0' * 64, byteLength: 0),
        throwsArgumentError,
        reason: path,
      );
    }
  });

  test('report rejects an artifact backed by a non-bundle dataset', () {
    final bundle = BibleEncyclopediaBundle(
      languageCode: 'en',
      contentVersion: 'test',
      entries: const [],
    );
    final dataset = _DatasetProxy(bundle);
    final artifact = BiblePediaArtifact(
      dataset: dataset,
      manifest: BiblePediaManifest.forDataset(dataset),
      resourceRoot: BiblePediaResourceRoot.asset('pedia'),
    );

    expect(
      () =>
          RuntimeArtifactReport(directory: Directory('.'), artifact: artifact),
      throwsArgumentError,
    );
  });
}

final class _DatasetProxy implements BiblePediaDataset {
  _DatasetProxy(this.delegate);

  final BiblePediaDataset delegate;

  @override
  int get schemaVersion => delegate.schemaVersion;

  @override
  DatasetIdentity get identity => delegate.identity;

  @override
  String get datasetId => delegate.datasetId;

  @override
  String get languageCode => delegate.languageCode;

  @override
  String get contentVersion => delegate.contentVersion;

  @override
  EditorialCoverage get coverage => delegate.coverage;

  @override
  BundleProvenance get provenance => delegate.provenance;

  @override
  ContentRights get rights => delegate.rights;

  @override
  List<EncyclopediaEntry> get entries => delegate.entries;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

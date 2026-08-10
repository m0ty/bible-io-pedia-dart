import 'dart:convert';
import 'dart:typed_data';

import 'package:bible_pedia_dart/bible_pedia.dart';
import 'package:crypto/crypto.dart';
import 'package:test/test.dart';

void main() {
  const codec = BiblePediaArtifactCodec();
  final root = BiblePediaResourceRoot.asset('assets/pedia');

  test('decodes and verifies a complete artifact in one entry point', () {
    final fixture = _fixture();

    final artifact = codec.decode(
      manifestBytes: fixture.manifestBytes,
      bundleBytes: fixture.bundleBytes,
      resourceRoot: root,
    );

    expect(artifact.dataset.datasetId, 'codec-test');
    expect(artifact.dataset.entries.single.title, 'Test');
    expect(
      artifact.manifest.fileByPath(BiblePediaArtifactCodec.bundlePath),
      isNotNull,
    );
    expect(artifact.resourceRoot, root);
  });

  test(
    'async decoding invokes a platform isolate delegate when supplied',
    () async {
      final fixture = _fixture();
      var invoked = false;

      final artifact = await codec.decodeAsync(
        manifestBytes: fixture.manifestBytes,
        bundleBytes: fixture.bundleBytes,
        resourceRoot: root,
        delegate:
            ({
              required manifestBytes,
              required bundleBytes,
              required resourceRoot,
            }) async {
              invoked = true;
              return codec.decode(
                manifestBytes: manifestBytes,
                bundleBytes: bundleBytes,
                resourceRoot: resourceRoot,
              );
            },
      );

      expect(invoked, isTrue);
      expect(artifact.dataset.datasetId, 'codec-test');
    },
  );

  test('reports malformed manifest UTF-8 as typed invalid content', () {
    final fixture = _fixture();

    expect(
      () => codec.decode(
        manifestBytes: Uint8List.fromList([0xc3, 0x28]),
        bundleBytes: fixture.bundleBytes,
        resourceRoot: root,
      ),
      throwsA(
        isA<InvalidEncyclopediaContentException>()
            .having(
              (error) => error.code,
              'code',
              BiblePediaErrorCode.invalidContent,
            )
            .having((error) => error.artifact, 'artifact', 'artifact manifest'),
      ),
    );
  });

  test('reports manifest schema independently from bundle schema', () {
    final fixture = _fixture(manifestSchemaVersion: 2);

    expect(
      () => codec.decode(
        manifestBytes: fixture.manifestBytes,
        bundleBytes: fixture.bundleBytes,
        resourceRoot: root,
      ),
      throwsA(
        isA<UnsupportedEncyclopediaSchemaException>()
            .having((error) => error.artifact, 'artifact', 'artifact manifest')
            .having((error) => error.actualVersion, 'version', 2),
      ),
    );
  });

  test('rejects bundle bytes that do not match the manifest', () {
    final fixture = _fixture();
    final tampered = Uint8List.fromList(fixture.bundleBytes)..[0] ^= 1;

    expect(
      () => codec.decode(
        manifestBytes: fixture.manifestBytes,
        bundleBytes: tampered,
        resourceRoot: root,
      ),
      throwsA(
        isA<InvalidEncyclopediaContentException>().having(
          (error) => error.message,
          'message',
          contains('SHA-256'),
        ),
      ),
    );
  });

  test('rejects manifest metadata for another release', () {
    final fixture = _fixture(manifestContentVersion: 'other');

    expect(
      () => codec.decode(
        manifestBytes: fixture.manifestBytes,
        bundleBytes: fixture.bundleBytes,
        resourceRoot: root,
      ),
      throwsA(isA<InvalidEncyclopediaContentException>()),
    );
  });

  test('requires integrity on every runtime manifest file', () {
    final fixture = _fixture(includeUnverifiedFile: true);

    expect(
      () => codec.decode(
        manifestBytes: fixture.manifestBytes,
        bundleBytes: fixture.bundleBytes,
        resourceRoot: root,
      ),
      throwsA(
        isA<InvalidEncyclopediaContentException>().having(
          (error) => error.message,
          'message',
          contains('must declare SHA-256'),
        ),
      ),
    );
  });
}

({Uint8List bundleBytes, Uint8List manifestBytes}) _fixture({
  int manifestSchemaVersion = BiblePediaManifest.currentSchemaVersion,
  String manifestContentVersion = '1.0.0',
  bool includeUnverifiedFile = false,
}) {
  final dataset = BibleEncyclopediaBundle(
    datasetId: 'codec-test',
    languageCode: 'en',
    contentVersion: '1.0.0',
    entries: [
      EncyclopediaEntry(
        id: 'concept/test',
        title: 'Test',
        type: EntryType.concept,
        descriptionMarkdown: 'Test entry.',
        sourcePath: 'Concepts/Test.md',
      ),
    ],
  );
  final bundleBytes = Uint8List.fromList(
    const BiblePediaBundleCodec().encodeUtf8(dataset),
  );
  final manifest = BiblePediaManifest(
    schemaVersion:
        manifestSchemaVersion == BiblePediaManifest.currentSchemaVersion
        ? manifestSchemaVersion
        : BiblePediaManifest.currentSchemaVersion,
    datasetId: dataset.datasetId,
    languageCode: dataset.languageCode,
    contentVersion: manifestContentVersion,
    coverage: dataset.coverage,
    provenance: dataset.provenance,
    rights: dataset.rights,
    files: [
      BiblePediaManifestFile(
        path: BiblePediaArtifactCodec.bundlePath,
        sha256: sha256.convert(bundleBytes).toString(),
        byteLength: bundleBytes.length,
      ),
      if (includeUnverifiedFile)
        BiblePediaManifestFile(path: 'images/unverified.png'),
    ],
  ).toJson();
  manifest['schemaVersion'] = manifestSchemaVersion;
  return (
    bundleBytes: bundleBytes,
    manifestBytes: Uint8List.fromList(utf8.encode(jsonEncode(manifest))),
  );
}

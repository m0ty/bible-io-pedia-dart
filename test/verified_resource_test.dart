import 'dart:convert';
import 'dart:typed_data';

import 'package:bible_pedia_dart/bible_pedia.dart';
import 'package:crypto/crypto.dart';
import 'package:test/test.dart';

void main() {
  final payload = Uint8List.fromList([1, 2, 3, 4]);

  test(
    'artifact declares and validates images referenced only by Markdown',
    () {
      final dataset = BibleEncyclopediaBundle(
        languageCode: 'en',
        contentVersion: 'test',
        entries: [
          EncyclopediaEntry(
            id: 'concept/markdown-image',
            title: 'Markdown image',
            type: EntryType.concept,
            descriptionMarkdown: '![Portrait](images/portrait.png)',
            sourcePath: 'Concepts/Markdown image.md',
          ),
        ],
      );

      expect(
        () => BiblePediaArtifact(
          dataset: dataset,
          manifest: BiblePediaManifest.forDataset(dataset),
          resourceRoot: BiblePediaResourceRoot.asset('assets/test'),
        ),
        throwsArgumentError,
      );
      expect(
        BiblePediaArtifact(
          dataset: dataset,
          manifest: BiblePediaManifest.forDataset(
            dataset,
            files: [BiblePediaManifestFile(path: 'images/portrait.png')],
          ),
          resourceRoot: BiblePediaResourceRoot.asset('assets/test'),
        ).manifest.fileByPath('images/portrait.png'),
        isNotNull,
      );
    },
  );

  test('loads a local manifest resource, verifies it, and caches it', () async {
    final image = EncyclopediaImage(
      source: 'images/test.png',
      altText: 'Test',
      mimeType: 'image/png',
      sha256: sha256.convert(payload).toString(),
    );
    final artifact = _artifactFor(image, payload);
    final loader = _Loader(payload);
    final cache = BiblePediaMemoryVerifiedByteCache(maximumEntries: 2);

    final first = await artifact.loadVerifiedImageBytes(
      image,
      loader: loader,
      cache: cache,
    );
    first[0] = 99;
    final second = await artifact.loadVerifiedImageBytes(
      image,
      loader: loader,
      cache: cache,
    );

    expect(second, payload);
    expect(loader.calls, 1);
  });

  test('rejects a local payload that fails manifest integrity', () async {
    final image = EncyclopediaImage(
      source: 'images/test.png',
      altText: 'Test',
      mimeType: 'image/png',
    );
    final artifact = _artifactFor(image, payload);

    await expectLater(
      artifact.loadVerifiedImageBytes(
        image,
        loader: _Loader(Uint8List.fromList([9, 9, 9, 9])),
      ),
      throwsA(
        isA<BiblePediaResourceException>().having(
          (error) => error.code,
          'code',
          BiblePediaErrorCode.resourceIntegrity,
        ),
      ),
    );
  });

  test(
    're-verifies optional cache bytes against the cache-key digest',
    () async {
      final source = EncyclopediaImageSource.parse(
        'data:image/png;base64,${base64Encode(payload)}',
      );

      await expectLater(
        _emptyArtifact().loadVerifiedBytes(
          source,
          cache: _PoisonedCache(Uint8List.fromList([9, 9, 9, 9])),
        ),
        throwsA(
          isA<BiblePediaResourceException>().having(
            (error) => error.code,
            'code',
            BiblePediaErrorCode.resourceIntegrity,
          ),
        ),
      );
    },
  );

  test('rejects a declared oversized resource before invoking transport', () {
    final image = EncyclopediaImage(
      source: 'images/test.png',
      altText: 'Test',
      mimeType: 'image/png',
    );
    final artifact = _artifactFor(image, payload);
    final loader = _Loader(payload);

    expect(
      artifact.loadVerifiedImageBytes(
        image,
        loader: loader,
        policy: BiblePediaResourcePolicy(maximumBytes: 3),
      ),
      throwsA(
        isA<BiblePediaResourceException>().having(
          (error) => error.code,
          'code',
          BiblePediaErrorCode.resourceTooLarge,
        ),
      ),
    );
    expect(loader.calls, 0);
  });

  test(
    'decodes data URIs without a platform loader and enforces limits',
    () async {
      final source = EncyclopediaImageSource.parse(
        'data:image/png;base64,${base64Encode(payload)}',
      );
      final artifact = _emptyArtifact();

      expect(await artifact.loadVerifiedBytes(source), payload);
      await expectLater(
        artifact.loadVerifiedBytes(
          source,
          policy: BiblePediaResourcePolicy(maximumBytes: 3),
        ),
        throwsA(
          isA<BiblePediaResourceException>().having(
            (error) => error.code,
            'code',
            BiblePediaErrorCode.resourceTooLarge,
          ),
        ),
      );
    },
  );

  test('data URI MIME is authoritative', () async {
    final source = EncyclopediaImageSource.parse(
      'data:image/png;base64,${base64Encode(payload)}',
    );

    await expectLater(
      _emptyArtifact().loadVerifiedBytes(source, mimeType: 'image/jpeg'),
      throwsA(
        isA<BiblePediaResourceException>().having(
          (error) => error.code,
          'code',
          BiblePediaErrorCode.resourcePolicy,
        ),
      ),
    );
  });

  test('applies HTTPS policy to a resolved local resource root', () async {
    final image = EncyclopediaImage(
      source: 'images/test.png',
      altText: 'Test',
      mimeType: 'image/png',
    );
    final artifact = _artifactFor(
      image,
      payload,
      resourceRoot: BiblePediaResourceRoot.parse(
        'http://cdn.example.test/pedia/',
      ),
    );
    final loader = _Loader(payload);

    await expectLater(
      artifact.loadVerifiedImageBytes(image, loader: loader),
      throwsA(
        isA<BiblePediaResourceException>().having(
          (error) => error.code,
          'code',
          BiblePediaErrorCode.resourcePolicy,
        ),
      ),
    );
    expect(loader.calls, 0);
  });

  test('enforces HTTPS, no-credentials, and MIME allow-list policy', () async {
    final artifact = _emptyArtifact();
    for (final value in [
      'http://cdn.example.test/test.png',
      'https://user:secret@cdn.example.test/test.png',
    ]) {
      await expectLater(
        artifact.loadVerifiedBytes(
          EncyclopediaImageSource.parse(value),
          loader: _Loader(payload),
        ),
        throwsA(
          isA<BiblePediaResourceException>().having(
            (error) => error.code,
            'code',
            BiblePediaErrorCode.resourcePolicy,
          ),
        ),
        reason: value,
      );
    }

    await expectLater(
      artifact.loadVerifiedBytes(
        EncyclopediaImageSource.parse('https://cdn.example.test/test.svg'),
        loader: _Loader(payload),
        mimeType: 'image/svg+xml',
      ),
      throwsA(
        isA<BiblePediaResourceException>().having(
          (error) => error.code,
          'code',
          BiblePediaErrorCode.resourcePolicy,
        ),
      ),
    );

    await expectLater(
      artifact.loadVerifiedBytes(
        EncyclopediaImageSource.parse('https://cdn.example.test/test.png'),
        loader: _Loader(payload),
        mimeType: 'not a mime type',
      ),
      throwsA(
        isA<BiblePediaResourceException>().having(
          (error) => error.code,
          'code',
          BiblePediaErrorCode.resourcePolicy,
        ),
      ),
    );
  });

  test(
    'wraps platform transport failures in a stable resource error',
    () async {
      final artifact = _emptyArtifact();

      await expectLater(
        artifact.loadVerifiedBytes(
          EncyclopediaImageSource.parse('https://cdn.example.test/test.png'),
          loader: _ThrowingLoader(),
        ),
        throwsA(
          isA<BiblePediaResourceException>()
              .having(
                (error) => error.code,
                'code',
                BiblePediaErrorCode.resourceIo,
              )
              .having((error) => error.isRetryable, 'retryable', isTrue),
        ),
      );
    },
  );
}

BiblePediaArtifact _artifactFor(
  EncyclopediaImage image,
  Uint8List payload, {
  BiblePediaResourceRoot? resourceRoot,
}) {
  final dataset = BibleEncyclopediaBundle(
    languageCode: 'en',
    contentVersion: 'test',
    entries: [
      EncyclopediaEntry(
        id: 'concept/test',
        title: 'Test',
        type: EntryType.concept,
        descriptionMarkdown: 'Test.',
        images: [image],
        sourcePath: 'Concepts/Test.md',
      ),
    ],
  );
  return BiblePediaArtifact(
    dataset: dataset,
    manifest: BiblePediaManifest.forDataset(
      dataset,
      files: [
        BiblePediaManifestFile(
          path: (image.imageSource as LocalImageSource).portablePath,
          sha256: sha256.convert(payload).toString(),
          byteLength: payload.length,
        ),
      ],
    ),
    resourceRoot: resourceRoot ?? BiblePediaResourceRoot.asset('assets/test'),
  );
}

BiblePediaArtifact _emptyArtifact() {
  final dataset = BibleEncyclopediaBundle(
    languageCode: 'en',
    contentVersion: 'test',
    entries: const [],
  );
  return BiblePediaArtifact(
    dataset: dataset,
    manifest: BiblePediaManifest.forDataset(dataset),
    resourceRoot: BiblePediaResourceRoot.asset('assets/test'),
  );
}

final class _Loader implements BiblePediaResourceByteLoader {
  _Loader(this.bytes);

  final Uint8List bytes;
  int calls = 0;

  @override
  Future<Uint8List> loadBytes(Uri uri, {required int maximumBytes}) async {
    calls++;
    return Uint8List.fromList(bytes);
  }
}

final class _ThrowingLoader implements BiblePediaResourceByteLoader {
  @override
  Future<Uint8List> loadBytes(Uri uri, {required int maximumBytes}) async {
    throw StateError('offline');
  }
}

final class _PoisonedCache implements BiblePediaVerifiedByteCache {
  _PoisonedCache(this.bytes);

  final Uint8List bytes;

  @override
  Future<Uint8List?> read(String key) async => Uint8List.fromList(bytes);

  @override
  Future<void> write(String key, Uint8List bytes) async {}
}

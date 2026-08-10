import 'dart:convert';
import 'dart:io';

import 'package:bible_pedia_dart/bible_pedia_io.dart';
import 'package:path/path.dart' as p;
import 'package:test/test.dart';

void main() {
  group('typed bundle errors', () {
    test('distinguishes unsupported schemas from corrupt content', () {
      expect(
        () => BibleEncyclopediaBundle.fromJson({
          'schemaVersion': 99,
          'languageCode': 'en',
          'contentVersion': '1.0.0',
          'entries': <Object?>[],
        }),
        throwsA(
          isA<UnsupportedEncyclopediaSchemaException>()
              .having((error) => error.artifact, 'artifact', 'bundle')
              .having((error) => error.actualVersion, 'actualVersion', 99)
              .having(
                (error) => error.code,
                'code',
                BiblePediaErrorCode.unsupportedSchema,
              )
              .having((error) => error.isRetryable, 'isRetryable', isFalse),
        ),
      );
      expect(
        () => BibleEncyclopediaBundle.fromJsonString('{bad'),
        throwsA(
          isA<InvalidEncyclopediaContentException>()
              .having((error) => error.artifact, 'artifact', 'bundle')
              .having(
                (error) => error.code,
                'code',
                BiblePediaErrorCode.invalidContent,
              )
              .having((error) => error.isRetryable, 'isRetryable', isFalse),
        ),
      );
      expect(
        () => BibleEncyclopediaBundle.fromJson({
          'languageCode': 'en',
          'contentVersion': '1.0.0',
          'entries': <Object?>[],
        }),
        throwsA(isA<InvalidEncyclopediaContentException>()),
      );
    });
  });

  group('typed repository errors', () {
    late Directory root;

    setUp(() async {
      root = await Directory.systemTemp.createTemp('pedia-errors-');
      addTearDown(() => root.delete(recursive: true));
    });

    test('maps OS failures to stable retry policies', () {
      final permission = EncyclopediaRepositoryException.fromOsError(
        message: 'denied',
        operation: 'read',
        osErrorCode: Platform.isWindows ? 5 : 13,
      );
      final transient = EncyclopediaRepositoryException.fromOsError(
        message: 'temporary I/O failure',
        operation: 'read',
        osErrorCode: null,
      );

      expect(permission.code, BiblePediaErrorCode.repositoryPermissionDenied);
      expect(permission.isRetryable, isFalse);
      expect(transient.code, BiblePediaErrorCode.repositoryIo);
      expect(transient.isRetryable, isTrue);
    });

    test('distinguishes unsupported schemas from corrupt content', () async {
      await File(p.join(root.path, 'manifest.json')).writeAsString(
        jsonEncode({'schemaVersion': 99, 'entries': <Object?>[]}),
      );

      await expectLater(
        JsonEncyclopediaRepository(root.path).load(),
        throwsA(
          isA<UnsupportedEncyclopediaSchemaException>()
              .having((error) => error.artifact, 'artifact', 'manifest')
              .having((error) => error.actualVersion, 'actualVersion', 99)
              .having((error) => error.isRetryable, 'isRetryable', isFalse),
        ),
      );

      await File(p.join(root.path, 'manifest.json')).writeAsString('{bad');
      await expectLater(
        JsonEncyclopediaRepository(root.path).load(),
        throwsA(
          isA<InvalidEncyclopediaContentException>()
              .having((error) => error.artifact, 'artifact', 'repository')
              .having((error) => error.isRetryable, 'isRetryable', isFalse),
        ),
      );
    });

    test('reports missing files with a stable non-retryable code', () async {
      final missingRoot = p.join(root.path, 'missing');

      await expectLater(
        JsonEncyclopediaRepository(missingRoot).load(),
        throwsA(
          isA<EncyclopediaRepositoryException>()
              .having((error) => error.operation, 'operation', 'resolve')
              .having((error) => error.path, 'path', missingRoot)
              .having(
                (error) => error.code,
                'code',
                BiblePediaErrorCode.repositoryNotFound,
              )
              .having((error) => error.isRetryable, 'isRetryable', isFalse),
        ),
      );
    });

    test(
      'rejects malformed manifest entry IDs as typed content errors',
      () async {
        await File(p.join(root.path, 'manifest.json')).writeAsString(
          jsonEncode({
            'schemaVersion': 1,
            'entries': [
              {
                'id': 'Invalid ID',
                'title': 'Invalid',
                'type': 'concept',
                'path': 'invalid.json',
              },
            ],
          }),
        );

        await expectLater(
          JsonEncyclopediaRepository(root.path).load(),
          throwsA(
            isA<InvalidEncyclopediaContentException>().having(
              (error) => error.message,
              'message',
              contains('lowercase ASCII'),
            ),
          ),
        );
      },
    );
  });
}

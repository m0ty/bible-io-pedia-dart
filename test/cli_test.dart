import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:test/test.dart';

void main() {
  group('CLI exit codes', () {
    test('missing import arguments are usage errors', () async {
      final result = await _runCli(['import']);

      expect(result.exitCode, 64);
      expect(result.stderr, contains('requires --vault'));
    });

    test('unsupported parsing languages are usage errors', () async {
      final result = await _runCli([
        'import',
        '--vault',
        'unused',
        '--language',
        'el',
      ]);

      expect(result.exitCode, 64);
      expect(result.stderr, contains('not supported for parsing'));
    });

    test('import writes explicit bundle content metadata', () async {
      final root = await Directory.systemTemp.createTemp('bible-pedia-cli-');
      addTearDown(() => root.delete(recursive: true));
      final vault = Directory(p.join(root.path, 'vault'));
      final output = Directory(p.join(root.path, 'data'));
      await vault.create();

      final result = await _runCli([
        'import',
        '--vault',
        vault.path,
        '--output',
        output.path,
        '--content-language',
        'he',
        '--content-version',
        '2026.08.02-test',
      ]);

      expect(result.exitCode, 0, reason: result.stderr);
      final bundle =
          jsonDecode(
                await File(
                  p.join(output.path, 'encyclopedia.bundle.json'),
                ).readAsString(),
              )
              as Map<String, dynamic>;
      expect(bundle['languageCode'], 'he');
      expect(bundle['contentVersion'], '2026.08.02-test');
      expect(bundle['entries'], isEmpty);
    });

    test('invalid bundle content metadata is a usage error', () async {
      final root = await Directory.systemTemp.createTemp('bible-pedia-cli-');
      addTearDown(() => root.delete(recursive: true));
      final vault = Directory(p.join(root.path, 'vault'));
      await vault.create();

      final result = await _runCli([
        'import',
        '--vault',
        vault.path,
        '--output',
        p.join(root.path, 'data'),
        '--content-language',
        'not a language',
      ]);

      expect(result.exitCode, 64);
      expect(result.stderr, contains('BCP-47-style language code'));
    });

    test('corrupt repository JSON is a data error', () async {
      final root = await Directory.systemTemp.createTemp('bible-pedia-cli-');
      addTearDown(() => root.delete(recursive: true));
      await File(p.join(root.path, 'manifest.json')).writeAsString('{broken');

      final result = await _runCli(['inspect', '--data', root.path]);

      expect(result.exitCode, 65);
      expect(result.stderr, contains('Invalid encyclopedia data'));
      expect(result.stderr, isNot(contains('Usage:')));
    });
  });
}

Future<ProcessResult> _runCli(List<String> arguments) => Process.run(
  Platform.resolvedExecutable,
  ['run', 'bin/bible_pedia_dart.dart', ...arguments],
  workingDirectory: Directory.current.path,
);

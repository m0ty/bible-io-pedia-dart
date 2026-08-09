import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:test/test.dart';
import 'package:yaml/yaml.dart';

void main() {
  group('CLI', () {
    test('--version matches the package version', () async {
      final pubspec = loadYaml(await File('pubspec.yaml').readAsString());
      final result = await _runCli(['--version']);

      expect(result.exitCode, 0, reason: result.stderr);
      expect(
        result.stdout.trim(),
        'bible_pedia_dart ${(pubspec as YamlMap)['version']}',
      );
    });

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
        '--dataset-id',
        'test-pedia',
        '--covered-book',
        'jo',
        '--content-license',
        'CC-BY-4.0',
        '--attribution',
        'Test contributors',
        '--source-revision',
        'source-123',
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
      expect(bundle['datasetId'], 'test-pedia');
      expect(bundle['coverage']['books'], hasLength(1));
      expect(bundle['coverage']['books'][0]['book'], 'jo');
      expect(bundle['rights']['license'], 'CC-BY-4.0');
      expect(bundle['provenance']['sourceRevision'], 'source-123');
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

    test('release lint, export, and verify commands compose', () async {
      final root = await Directory.systemTemp.createTemp('bible-pedia-cli-');
      addTearDown(() => root.delete(recursive: true));
      final runtime = p.join(root.path, 'runtime');

      final lint = await _runCli([
        'lint',
        '--data',
        'data',
        '--minimum-entries',
        '300',
      ]);
      expect(lint.exitCode, 0, reason: lint.stderr);
      expect(lint.stdout, contains('Content lint passed'));

      final export = await _runCli([
        'export',
        '--data',
        'data',
        '--output',
        runtime,
      ]);
      expect(export.exitCode, 0, reason: export.stderr);

      final verify = await _runCli(['verify', '--runtime', runtime]);
      expect(verify.exitCode, 0, reason: verify.stderr);
      expect(verify.stdout, contains('Verified bible-pedia 1.0.0'));
    });

    test('import requires explicit note IDs by default', () async {
      final root = await Directory.systemTemp.createTemp('bible-pedia-cli-');
      addTearDown(() => root.delete(recursive: true));
      final vault = Directory(p.join(root.path, 'vault'));
      await vault.create();
      await File(p.join(vault.path, 'Paul.md')).writeAsString('Description.');

      final result = await _runCli([
        'import',
        '--vault',
        vault.path,
        '--output',
        p.join(root.path, 'data'),
      ]);

      expect(result.exitCode, 65);
      expect(result.stderr, contains('missing required immutable'));
    });
  });
}

Future<ProcessResult> _runCli(List<String> arguments) => Process.run(
  Platform.resolvedExecutable,
  ['run', 'bin/bible_pedia_dart.dart', ...arguments],
  workingDirectory: Directory.current.path,
);

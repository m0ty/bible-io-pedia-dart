import 'dart:io';

import 'package:args/args.dart';
import 'package:bible_io_references/bible_io_references.dart';
import 'package:bible_pedia_dart/bible_pedia_io.dart';

const version = '0.1.0';

Future<void> main(List<String> arguments) async {
  final parser = _buildParser();
  final ArgResults results;

  try {
    results = parser.parse(arguments);
  } on FormatException catch (error) {
    stderr.writeln('Error: ${error.message}');
    stderr.writeln();
    _printUsage(parser, sink: stderr);
    exitCode = 64;
    return;
  }

  try {
    if (results.flag('version')) {
      stdout.writeln('bible_pedia_dart $version');
      return;
    }
    if (results.flag('help') || results.command == null) {
      _printUsage(parser);
      return;
    }

    switch (results.command!.name) {
      case 'import':
        await _runImport(results.command!);
      case 'inspect':
        await _runInspect(results.command!);
    }
  } on FormatException catch (error) {
    stderr.writeln('Invalid encyclopedia data: ${error.message}');
    exitCode = 65;
  } on ArgumentError catch (error) {
    stderr.writeln('Error: ${error.message}');
    exitCode = 64;
  } on FileSystemException catch (error) {
    stderr.writeln('File error: ${error.message}');
    if (error.path != null) {
      stderr.writeln('Path: ${error.path}');
    }
    exitCode = 66;
  }
}

ArgParser _buildParser() {
  final importParser = ArgParser()
    ..addOption(
      'vault',
      abbr: 'v',
      valueHelp: 'path',
      help: 'Path to the Obsidian vault to import.',
    )
    ..addOption(
      'output',
      abbr: 'o',
      defaultsTo: 'data',
      valueHelp: 'path',
      help: 'Directory for generated JSON and copied images.',
    )
    ..addOption(
      'language',
      abbr: 'l',
      defaultsTo: 'auto',
      valueHelp: 'code',
      help: 'Bible-reference language name or code (for example en or he).',
    )
    ..addOption(
      'content-language',
      defaultsTo: 'und',
      valueHelp: 'code',
      help: 'Encyclopedia content language code (for example en or he).',
    )
    ..addOption(
      'content-version',
      defaultsTo: BibleEncyclopediaBundle.defaultContentVersion,
      valueHelp: 'version',
      help: 'Stable revision identifier for the generated content bundle.',
    )
    ..addFlag(
      'copy-images',
      defaultsTo: true,
      help: 'Copy local note images into the generated data directory.',
    )
    ..addFlag('pretty', defaultsTo: true, help: 'Pretty-print generated JSON.')
    ..addFlag(
      'strict',
      negatable: false,
      help: 'Return a failing exit code when the import has warnings.',
    )
    ..addFlag(
      'verbose',
      abbr: 'V',
      negatable: false,
      help: 'Print every import warning.',
    )
    ..addFlag('help', abbr: 'h', negatable: false, help: 'Show import help.');

  final inspectParser = ArgParser()
    ..addOption(
      'data',
      abbr: 'd',
      defaultsTo: 'data',
      valueHelp: 'path',
      help: 'Generated encyclopedia data directory.',
    )
    ..addOption(
      'query',
      abbr: 'q',
      valueHelp: 'text',
      help: 'Search titles, aliases, tags, IDs, and descriptions.',
    )
    ..addOption(
      'type',
      allowed: EntryType.values.map((type) => type.name),
      valueHelp: 'type',
      help: 'Only show entries of this type.',
    )
    ..addFlag('help', abbr: 'h', negatable: false, help: 'Show inspect help.');

  return ArgParser()
    ..addFlag('help', abbr: 'h', negatable: false, help: 'Show this help.')
    ..addFlag('version', negatable: false, help: 'Show the program version.')
    ..addCommand('import', importParser)
    ..addCommand('inspect', inspectParser);
}

Future<void> _runImport(ArgResults results) async {
  if (results.flag('help')) {
    _printCommandUsage('import');
    return;
  }
  final vaultPath = results.option('vault');
  if (vaultPath == null || vaultPath.trim().isEmpty) {
    throw ArgumentError('The import command requires --vault <path>.');
  }

  final languageName = results.option('language')!;
  final language = BibleLanguageEnum.fromStr(languageName);
  if (!language.isParsingSupported) {
    throw ArgumentError(
      'Bible-reference language "$languageName" is not supported for parsing.',
    );
  }

  final report =
      await ObsidianVaultImporter(
        language: language,
        contentLanguageCode: results.option('content-language')!,
        contentVersion: results.option('content-version')!,
      ).importVault(
        vaultDirectory: Directory(vaultPath),
        outputDirectory: Directory(results.option('output')!),
        copyImages: results.flag('copy-images'),
        prettyPrint: results.flag('pretty'),
      );

  final typeCounts = <EntryType, int>{};
  for (final entry in report.entries) {
    typeCounts.update(entry.type, (count) => count + 1, ifAbsent: () => 1);
  }
  final entriesWithDescriptions = report.entries
      .where((entry) => entry.descriptionMarkdown.trim().isNotEmpty)
      .length;
  final entriesWithReferences = report.entries
      .where((entry) => entry.bibleReferences.isNotEmpty)
      .length;
  stdout.writeln(
    'Imported ${report.entryCount} entries and ${report.referenceCount} '
    'Bible references to ${report.outputDirectory.absolute.path}.',
  );
  stdout.writeln(
    EntryType.values
        .where((type) => (typeCounts[type] ?? 0) > 0)
        .map((type) => '${type.name}: ${typeCounts[type]}')
        .join(', '),
  );
  stdout.writeln(
    'Images found: ${report.discoveredImageCount}; '
    'copied: ${report.copiedImageCount}.',
  );
  stdout.writeln(
    'Descriptions present: $entriesWithDescriptions/${report.entryCount}; '
    'entries with Bible references: '
    '$entriesWithReferences/${report.entryCount}.',
  );

  if (report.warnings.isNotEmpty) {
    stderr.writeln('Warnings: ${report.warnings.length}');
    final visibleWarnings = results.flag('verbose')
        ? report.warnings
        : report.warnings.take(20);
    for (final warning in visibleWarnings) {
      stderr.writeln('  - $warning');
    }
    if (!results.flag('verbose') && report.warnings.length > 20) {
      stderr.writeln(
        '  ... ${report.warnings.length - 20} more; rerun with --verbose.',
      );
    }
    if (results.flag('strict')) {
      exitCode = 65;
    }
  }
}

Future<void> _runInspect(ArgResults results) async {
  if (results.flag('help')) {
    _printCommandUsage('inspect');
    return;
  }

  final encyclopedia = await JsonEncyclopediaRepository(
    results.option('data')!,
  ).load();
  final selectedType = results.option('type');
  final query = results.option('query');
  Iterable<EncyclopediaEntry> entries = query == null
      ? encyclopedia.entries
      : encyclopedia.search(query);
  if (selectedType != null) {
    final type = EntryType.fromJson(selectedType);
    entries = entries.where((entry) => entry.type == type);
  }
  final matches = entries.toList()
    ..sort((a, b) => a.title.toLowerCase().compareTo(b.title.toLowerCase()));

  final referenceCount = encyclopedia.entries.fold<int>(
    0,
    (count, entry) => count + entry.bibleReferences.length,
  );
  final imageCount = encyclopedia.entries.fold<int>(
    0,
    (count, entry) => count + entry.images.length,
  );
  stdout.writeln(
    'Encyclopedia: ${encyclopedia.length} entries, '
    '$referenceCount Bible references, $imageCount images.',
  );
  if (query != null || selectedType != null) {
    stdout.writeln('Matches: ${matches.length}');
    for (final entry in matches) {
      stdout.writeln('${entry.id}\t${entry.title}');
    }
  }
}

void _printUsage(ArgParser parser, {StringSink? sink}) {
  final output = sink ?? stdout;
  output.writeln('Bible Pedia importer and data inspector');
  output.writeln();
  output.writeln('Usage: dart run bible_pedia_dart <command> [options]');
  output.writeln();
  output.writeln('Commands:');
  output.writeln('  import   Convert an Obsidian vault to JSON.');
  output.writeln('  inspect  Load generated JSON into Dart objects.');
  output.writeln();
  output.writeln(parser.usage);
}

void _printCommandUsage(String command) {
  stdout.writeln('Usage: dart run bible_pedia_dart $command [options]');
  stdout.writeln();
  stdout.writeln(_buildParser().commands[command]!.usage);
}

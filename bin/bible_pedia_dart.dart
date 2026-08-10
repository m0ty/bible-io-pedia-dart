import 'dart:convert';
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
      case 'export':
        await _runExport(results.command!);
      case 'verify':
        await _runVerify(results.command!);
      case 'lint':
        await _runLint(results.command!);
    }
  } on FormatException catch (error) {
    stderr.writeln('Invalid encyclopedia data: ${error.message}');
    exitCode = 65;
  } on ArgumentError catch (error) {
    stderr.writeln('Error: ${error.message}');
    exitCode = 64;
  } on EncyclopediaRepositoryException catch (error) {
    stderr.writeln('Repository error: ${error.message}');
    if (error.path != null) {
      stderr.writeln('Path: ${error.path}');
    }
    exitCode = 66;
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
      'dataset-id',
      defaultsTo: BibleEncyclopediaBundle.defaultDatasetId,
      valueHelp: 'id',
      help: 'Stable identity shared by releases of this dataset.',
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
    ..addOption(
      'coverage-file',
      valueHelp: 'path',
      help: 'JSON EditorialCoverage object, including chapter overrides.',
    )
    ..addOption(
      'categories-file',
      valueHelp: 'path',
      help: 'JSON array of localized CategoryDescriptor objects.',
    )
    ..addOption(
      'relationship-kinds-file',
      valueHelp: 'path',
      help: 'JSON array of localized RelationshipKindDescriptor objects.',
    )
    ..addMultiOption(
      'covered-book',
      valueHelp: 'abbr',
      help: 'Book abbreviation with complete editorial coverage; repeatable.',
    )
    ..addMultiOption(
      'partially-covered-book',
      valueHelp: 'abbr',
      help: 'Book abbreviation with partial editorial coverage; repeatable.',
    )
    ..addOption(
      'source-revision',
      valueHelp: 'revision',
      help: 'Source-vault commit or revision used for this import.',
    )
    ..addOption(
      'generator-revision',
      valueHelp: 'revision',
      help: 'bible_pedia_dart commit used for this import.',
    )
    ..addOption(
      'content-license',
      defaultsTo: 'NOASSERTION',
      valueHelp: 'SPDX-or-name',
      help: 'License applying to the generated encyclopedia content.',
    )
    ..addOption(
      'attribution',
      defaultsTo: 'Attribution not supplied',
      valueHelp: 'text',
      help: 'Attribution consumers should display for this content.',
    )
    ..addFlag(
      'release',
      negatable: false,
      help: 'Require explicit content, source, and generator revision options.',
    )
    ..addFlag(
      'copy-images',
      defaultsTo: true,
      help: 'Copy local note images into the generated data directory.',
    )
    ..addFlag(
      'require-explicit-ids',
      defaultsTo: true,
      help:
          'Require every note to declare immutable id frontmatter. Disable '
          'only for a one-time legacy migration.',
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

  final exportParser = ArgParser()
    ..addOption(
      'data',
      abbr: 'd',
      defaultsTo: 'data',
      valueHelp: 'path',
      help: 'Generated encyclopedia data directory.',
    )
    ..addOption(
      'output',
      abbr: 'o',
      defaultsTo: 'runtime',
      valueHelp: 'path',
      help: 'Destination for the self-contained runtime artifact.',
    )
    ..addFlag('help', abbr: 'h', negatable: false, help: 'Show export help.');

  final verifyParser = ArgParser()
    ..addOption(
      'runtime',
      abbr: 'r',
      defaultsTo: 'runtime',
      valueHelp: 'path',
      help: 'Runtime artifact directory to verify.',
    )
    ..addFlag('help', abbr: 'h', negatable: false, help: 'Show verify help.');

  final lintParser = ArgParser()
    ..addOption(
      'data',
      abbr: 'd',
      defaultsTo: 'data',
      valueHelp: 'path',
      help: 'Generated encyclopedia data directory.',
    )
    ..addOption(
      'minimum-entries',
      defaultsTo: '1',
      valueHelp: 'count',
      help: 'Required absolute number of encyclopedia entries.',
    )
    ..addOption(
      'minimum-descriptions',
      defaultsTo: '0.45',
      valueHelp: 'ratio',
      help: 'Required fraction of entries with non-empty descriptions.',
    )
    ..addOption(
      'minimum-references',
      defaultsTo: '0.95',
      valueHelp: 'ratio',
      help: 'Required fraction of entries with at least one citation.',
    )
    ..addFlag(
      'require-coverage',
      defaultsTo: true,
      help: 'Require explicit covered or partially covered books.',
    )
    ..addFlag('help', abbr: 'h', negatable: false, help: 'Show lint help.');

  return ArgParser()
    ..addFlag('help', abbr: 'h', negatable: false, help: 'Show this help.')
    ..addFlag('version', negatable: false, help: 'Show the program version.')
    ..addCommand('import', importParser)
    ..addCommand('inspect', inspectParser)
    ..addCommand('export', exportParser)
    ..addCommand('verify', verifyParser)
    ..addCommand('lint', lintParser);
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

  _validateReleaseOptions(results);
  final coverage = await _readCoverage(results);
  final categories = await _readCategories(results);
  final relationshipKinds = await _readRelationshipKinds(results);
  final report =
      await ObsidianVaultImporter(
        language: language,
        datasetId: results.option('dataset-id')!,
        contentLanguageCode: results.option('content-language')!,
        contentVersion: results.option('content-version')!,
        requireExplicitIds: results.flag('require-explicit-ids'),
        releaseMode: results.flag('release'),
        coverage: coverage,
        categories: categories,
        relationshipKinds: relationshipKinds,
        provenance: BundleProvenance(
          generatorName: 'bible_pedia_dart',
          generatorVersion: version,
          generatorRevision: _nonBlankOption(results, 'generator-revision'),
          sourceRevision: _nonBlankOption(results, 'source-revision'),
        ),
        rights: ContentRights(
          license: results.option('content-license')!,
          attribution: results.option('attribution')!,
        ),
      ).importVault(
        vaultDirectory: Directory(vaultPath),
        outputDirectory: Directory(results.option('output')!),
        copyImages: results.flag('copy-images'),
        prettyPrint: results.flag('pretty'),
        failOnWarnings: results.flag('strict'),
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

void _validateReleaseOptions(ArgResults results) {
  if (!results.flag('release')) return;
  final missing = <String>[
    for (final name in const [
      'content-version',
      'source-revision',
      'generator-revision',
    ])
      if (!results.wasParsed(name) || _nonBlankOption(results, name) == null)
        '--$name',
  ];
  if (missing.isNotEmpty) {
    throw ArgumentError(
      '--release requires explicit ${missing.join(', ')} option(s).',
    );
  }
}

Future<EditorialCoverage> _readCoverage(ArgResults results) async {
  final coveragePath = _nonBlankOption(results, 'coverage-file');
  final coveredBooks = results.multiOption('covered-book');
  final partiallyCoveredBooks = results.multiOption('partially-covered-book');
  if (coveragePath != null) {
    if (coveredBooks.isNotEmpty || partiallyCoveredBooks.isNotEmpty) {
      throw ArgumentError(
        '--coverage-file cannot be combined with --covered-book or '
        '--partially-covered-book.',
      );
    }
    final Object? decoded;
    try {
      decoded = jsonDecode(await File(coveragePath).readAsString());
    } on FormatException catch (error) {
      throw FormatException(
        'invalid editorial coverage JSON: ${error.message}',
      );
    }
    if (decoded is! Map) {
      throw const FormatException('editorial coverage JSON must be an object');
    }
    return EditorialCoverage.fromJson(Map<String, Object?>.from(decoded));
  }

  final books = <BookCoverage>[];
  for (final value in coveredBooks) {
    books.add(
      BookCoverage(
        book: _parseBookOption(value),
        status: CoverageStatus.covered,
      ),
    );
  }
  for (final value in partiallyCoveredBooks) {
    books.add(
      BookCoverage(
        book: _parseBookOption(value),
        status: CoverageStatus.partiallyCovered,
      ),
    );
  }
  return EditorialCoverage(books: books);
}

Future<List<CategoryDescriptor>?> _readCategories(ArgResults results) async {
  final categoriesPath = _nonBlankOption(results, 'categories-file');
  if (categoriesPath == null) return null;

  final Object? decoded;
  try {
    decoded = jsonDecode(await File(categoriesPath).readAsString());
  } on FormatException catch (error) {
    throw FormatException('invalid category descriptor JSON: ${error.message}');
  }

  Object? values = decoded;
  if (decoded is Map && decoded.containsKey('categories')) {
    values = decoded['categories'];
  }
  if (values is! List) {
    throw const FormatException(
      'category descriptor JSON must be an array or an object containing a '
      '"categories" array',
    );
  }

  final categories = <CategoryDescriptor>[];
  final categoryIndexes = <String, int>{};
  for (var index = 0; index < values.length; index++) {
    final value = values[index];
    if (value is! Map) {
      throw FormatException(
        'category descriptor at index $index must be an object',
      );
    }
    final Map<String, Object?> json;
    try {
      json = Map<String, Object?>.from(value);
    } on TypeError {
      throw FormatException(
        'category descriptor at index $index must have string keys',
      );
    }
    try {
      final category = CategoryDescriptor.fromJson(json);
      final previousIndex = categoryIndexes[category.id];
      if (previousIndex != null) {
        throw FormatException(
          '$categoriesPath: duplicate category ID "${category.id}" at '
          'index $index (first declared at index $previousIndex)',
        );
      }
      categoryIndexes[category.id] = index;
      categories.add(category);
    } on FormatException catch (error) {
      if (error.message.startsWith('$categoriesPath:')) rethrow;
      throw FormatException(
        '$categoriesPath: invalid category descriptor at index $index: '
        '${error.message}',
      );
    }
  }
  return List<CategoryDescriptor>.unmodifiable(categories);
}

Future<List<RelationshipKindDescriptor>?> _readRelationshipKinds(
  ArgResults results,
) async {
  final descriptorsPath = _nonBlankOption(results, 'relationship-kinds-file');
  if (descriptorsPath == null) return null;

  final Object? decoded;
  try {
    decoded = jsonDecode(await File(descriptorsPath).readAsString());
  } on FormatException catch (error) {
    throw FormatException(
      'invalid relationship-kind descriptor JSON: ${error.message}',
    );
  }

  Object? values = decoded;
  if (decoded is Map && decoded.containsKey('relationshipKinds')) {
    values = decoded['relationshipKinds'];
  }
  if (values is! List) {
    throw const FormatException(
      'relationship-kind descriptor JSON must be an array or an object '
      'containing a "relationshipKinds" array',
    );
  }

  final descriptors = <RelationshipKindDescriptor>[];
  final descriptorIndexes = <String, int>{};
  for (var index = 0; index < values.length; index++) {
    final value = values[index];
    if (value is! Map) {
      throw FormatException(
        'relationship-kind descriptor at index $index must be an object',
      );
    }
    final Map<String, Object?> json;
    try {
      json = Map<String, Object?>.from(value);
    } on TypeError {
      throw FormatException(
        'relationship-kind descriptor at index $index must have string keys',
      );
    }
    try {
      final descriptor = RelationshipKindDescriptor.fromJson(json);
      final previousIndex = descriptorIndexes[descriptor.id];
      if (previousIndex != null) {
        throw FormatException(
          '$descriptorsPath: duplicate relationship-kind ID '
          '"${descriptor.id}" at index $index '
          '(first declared at index $previousIndex)',
        );
      }
      descriptorIndexes[descriptor.id] = index;
      descriptors.add(descriptor);
    } on FormatException catch (error) {
      if (error.message.startsWith('$descriptorsPath:')) rethrow;
      throw FormatException(
        '$descriptorsPath: invalid relationship-kind descriptor at index '
        '$index: ${error.message}',
      );
    }
  }
  return List<RelationshipKindDescriptor>.unmodifiable(descriptors);
}

BibleBookEnum _parseBookOption(String value) {
  try {
    return BibleBookEnum.fromStr(value);
  } on ParseBibleBookError {
    throw ArgumentError.value(
      value,
      'coverage book',
      'must be a Bible book abbreviation such as mt, mk, lk, or jo',
    );
  }
}

String? _nonBlankOption(ArgResults results, String name) {
  final value = results.option(name);
  return value == null || value.trim().isEmpty ? null : value;
}

Future<void> _runInspect(ArgResults results) async {
  if (results.flag('help')) {
    _printCommandUsage('inspect');
    return;
  }

  final artifact = await JsonEncyclopediaRepository(
    results.option('data')!,
  ).load();
  final encyclopedia = artifact.dataset;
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

Future<void> _runExport(ArgResults results) async {
  if (results.flag('help')) {
    _printCommandUsage('export');
    return;
  }
  final report = await RuntimeArtifact.export(
    sourceDirectory: Directory(results.option('data')!),
    outputDirectory: Directory(results.option('output')!),
  );
  stdout.writeln(
    'Exported ${report.bundle.datasetId} ${report.bundle.contentVersion} '
    '(${report.bundle.languageCode}) with ${report.files.length} verified '
    'payload files to ${report.directory.absolute.path}.',
  );
}

Future<void> _runVerify(ArgResults results) async {
  if (results.flag('help')) {
    _printCommandUsage('verify');
    return;
  }
  final report = await RuntimeArtifact.verify(
    Directory(results.option('runtime')!),
  );
  stdout.writeln(
    'Verified ${report.bundle.datasetId} ${report.bundle.contentVersion} '
    '(${report.bundle.languageCode}): ${report.files.length} payload files.',
  );
}

Future<void> _runLint(ArgResults results) async {
  if (results.flag('help')) {
    _printCommandUsage('lint');
    return;
  }
  final dataDirectory = Directory(results.option('data')!);
  final bundleFile = File(
    '${dataDirectory.path}${Platform.pathSeparator}encyclopedia.bundle.json',
  );
  final bundle = const BiblePediaBundleCodec().decodeUtf8(
    await bundleFile.readAsBytes(),
  );
  final report = ContentLinter(
    thresholds: ContentQualityThresholds(
      minimumEntryCount: _nonNegativeIntOption(results, 'minimum-entries'),
      minimumDescriptionRatio: _ratioOption(results, 'minimum-descriptions'),
      minimumReferenceRatio: _ratioOption(results, 'minimum-references'),
      requireDeclaredCoverage: results.flag('require-coverage'),
    ),
  ).lint(bundle);

  stdout.writeln(
    'Content quality: ${report.entriesWithDescriptions}/${report.entryCount} '
    'descriptions, ${report.entriesWithReferences}/${report.entryCount} '
    'entries with references.',
  );
  if (report.isClean) {
    stdout.writeln('Content lint passed.');
    return;
  }
  stderr.writeln('Content lint failed with ${report.issues.length} issue(s):');
  for (final issue in report.issues) {
    stderr.writeln('  - $issue');
  }
  exitCode = 65;
}

double _ratioOption(ArgResults results, String name) {
  final source = results.option(name)!;
  final value = double.tryParse(source);
  if (value == null || !value.isFinite || value < 0 || value > 1) {
    throw ArgumentError.value(
      source,
      name,
      'must be a number from 0 through 1',
    );
  }
  return value;
}

int _nonNegativeIntOption(ArgResults results, String name) {
  final source = results.option(name)!;
  final value = int.tryParse(source);
  if (value == null || value < 0) {
    throw ArgumentError.value(source, name, 'must be a non-negative integer');
  }
  return value;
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
  output.writeln('  export   Build a self-contained, hashed runtime artifact.');
  output.writeln(
    '  verify   Verify a runtime artifact and every payload hash.',
  );
  output.writeln('  lint     Enforce release-blocking content quality rules.');
  output.writeln();
  output.writeln(parser.usage);
}

void _printCommandUsage(String command) {
  stdout.writeln('Usage: dart run bible_pedia_dart $command [options]');
  stdout.writeln();
  stdout.writeln(_buildParser().commands[command]!.usage);
}

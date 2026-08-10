import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart' as crypto;
import 'package:path/path.dart' as p;

import '../model/bible_encyclopedia.dart';
import '../model/bible_pedia_artifact.dart';
import '../model/bible_pedia_bundle_codec.dart';
import '../model/bible_pedia_dataset.dart';
import '../model/encyclopedia_bundle.dart';
import '../model/encyclopedia_errors.dart';
import '../model/encyclopedia_entry.dart';
import '../model/entry_type.dart';
import '../model/model_support.dart';
import '../model/pedia_entry_id.dart';

/// Loads a generated encyclopedia from a manifest and per-entry JSON files.
final class JsonEncyclopediaRepository implements BiblePediaSource {
  JsonEncyclopediaRepository(String rootPath, {String? resourceRootPath})
    : rootDirectory = Directory(rootPath),
      resourceDirectory = Directory(resourceRootPath ?? rootPath);

  JsonEncyclopediaRepository.fromDirectory(
    this.rootDirectory, {
    Directory? resourceDirectory,
  }) : resourceDirectory = resourceDirectory ?? rootDirectory;

  final Directory rootDirectory;

  /// Filesystem origin for relative entry resources.
  ///
  /// This defaults to [rootDirectory]. Pass the source vault when loading an
  /// authoring repository imported with `copyImages: false`, whose image paths
  /// deliberately remain relative to that vault instead of the generated data
  /// directory.
  final Directory resourceDirectory;

  /// Loads one complete dataset and validates its repository representation.
  ///
  /// When `encyclopedia.bundle.json` is present, its metadata is preserved and
  /// its entries must exactly match `manifest.json` and the per-entry files.
  /// A legacy repository without a bundle receives unmistakable sentinel
  /// metadata (`und` and `legacy-unspecified`) rather than a plausible release
  /// version.
  @override
  Future<BiblePediaArtifact> load() async {
    try {
      final dataset = await _loadDataset();
      final resources = await _loadLocalResources(dataset);
      return BiblePediaArtifact(
        dataset: dataset,
        manifest: BiblePediaManifest.forDataset(
          dataset,
          files: resources.files,
        ),
        resourceRoot: resources.root,
      );
    } on EncyclopediaLoadException {
      rethrow;
    } on FormatException catch (error) {
      throw InvalidEncyclopediaContentException(
        error.message,
        artifact: 'repository',
        cause: error,
        source: error.source,
        offset: error.offset,
      );
    } on ArgumentError catch (error) {
      throw InvalidEncyclopediaContentException(
        'invalid encyclopedia repository: ${error.message}',
        artifact: 'repository',
        cause: error,
      );
    } on FileSystemException catch (error) {
      throw EncyclopediaRepositoryException.fromOsError(
        message: error.message,
        operation: 'load',
        osErrorCode: error.osError?.errorCode,
        path: error.path,
        cause: error,
      );
    }
  }

  /// Loads only the lower-level entry collection.
  ///
  /// Prefer [load] so release metadata and editorial context are not lost.
  @Deprecated('Use load() and keep the returned BiblePediaArtifact')
  Future<BibleEncyclopedia> loadEncyclopedia() async =>
      BibleEncyclopedia((await load()).dataset.entries);

  /// Loads only the dataset, discarding its manifest and resource origin.
  @Deprecated('Use load() and keep the returned BiblePediaArtifact')
  Future<BiblePediaDataset> loadDataset() async => (await load()).dataset;

  Future<BiblePediaDataset> _loadDataset() async {
    final rootPath = p.normalize(p.absolute(rootDirectory.path));
    final canonicalRootPath = await _resolveCanonicalPath(
      rootDirectory,
      description: 'repository root "${rootDirectory.path}"',
    );
    final manifestFile = File(p.join(rootDirectory.path, 'manifest.json'));
    final canonicalManifestPath = await _resolveCanonicalPath(
      manifestFile,
      description: 'repository manifest "${manifestFile.path}"',
    );
    if (!p.isWithin(canonicalRootPath, canonicalManifestPath)) {
      throw const FormatException(
        'repository manifest resolves outside the repository root',
      );
    }
    final manifest = await _readJsonObject(
      File(canonicalManifestPath),
      kind: 'manifest',
    );

    final schemaVersion = readRequiredInt(manifest, 'schemaVersion');
    if (schemaVersion != EncyclopediaEntry.currentSchemaVersion) {
      throw UnsupportedEncyclopediaSchemaException(
        artifact: 'manifest',
        actualVersion: schemaVersion,
        supportedVersion: EncyclopediaEntry.currentSchemaVersion,
      );
    }

    final rawEntries = readRequiredList(manifest, 'entries');
    final descriptors = <_ManifestEntry>[];
    final seenIds = <String>{};
    final seenPaths = <String>{};

    for (var index = 0; index < rawEntries.length; index++) {
      final descriptor = withFormatContext(
        'manifest "entries[$index]"',
        () => _ManifestEntry.fromJson(
          requireJsonObject(rawEntries[index], 'value'),
        ),
      );
      if (!seenIds.add(descriptor.id)) {
        throw FormatException(
          'manifest contains duplicate entry ID "${descriptor.id}"',
        );
      }
      final normalizedPath = p.normalize(descriptor.path);
      if (!seenPaths.add(normalizedPath)) {
        throw FormatException(
          'manifest contains duplicate entry path "${descriptor.path}"',
        );
      }
      descriptors.add(descriptor);
    }

    final loadedEntries = await Future.wait([
      for (final descriptor in descriptors)
        _loadEntry(
          descriptor,
          rootPath: rootPath,
          canonicalRootPath: canonicalRootPath,
        ),
    ]);
    final encyclopedia = BibleEncyclopedia(loadedEntries);
    for (final entry in encyclopedia.entries) {
      for (var index = 0; index < entry.relatedEntries.length; index++) {
        final targetId = entry.relatedEntries[index].entryId;
        if (targetId != null && encyclopedia.entryById(targetId) == null) {
          throw FormatException(
            'entry "${entry.id}" relatedEntries[$index] points to unknown '
            'entry ID "$targetId"',
          );
        }
      }
    }
    final bundleFile = File(
      p.join(rootDirectory.path, 'encyclopedia.bundle.json'),
    );
    final bundleEntityType = await FileSystemEntity.type(
      bundleFile.path,
      followLinks: false,
    );
    if (bundleEntityType != FileSystemEntityType.notFound) {
      if (bundleEntityType != FileSystemEntityType.file &&
          bundleEntityType != FileSystemEntityType.link) {
        throw const FormatException(
          'repository bundle encyclopedia.bundle.json must be a regular file',
        );
      }
      final canonicalBundlePath = await _resolveCanonicalPath(
        bundleFile,
        description: 'repository bundle "${bundleFile.path}"',
      );
      if (!p.isWithin(canonicalRootPath, canonicalBundlePath)) {
        throw const FormatException(
          'repository bundle resolves outside the repository root',
        );
      }
      final canonicalBundleType = await FileSystemEntity.type(
        canonicalBundlePath,
        followLinks: false,
      );
      if (canonicalBundleType != FileSystemEntityType.file) {
        throw const FormatException(
          'repository bundle encyclopedia.bundle.json must resolve to a '
          'regular file',
        );
      }
      final bundle = const BiblePediaBundleCodec().decodeUtf8(
        await File(canonicalBundlePath).readAsBytes(),
      );
      if (!listValuesEqual(bundle.entries, encyclopedia.entries)) {
        throw const FormatException(
          'encyclopedia.bundle.json does not match manifest.json and its '
          'entry files',
        );
      }
      return bundle;
    }

    // Repositories generated before the consolidated bundle contract contain
    // no release metadata. Keep them loadable, but make the missing values
    // explicit rather than returning a metadata-free entry collection.
    return BibleEncyclopediaBundle(
      languageCode: 'und',
      contentVersion: 'legacy-unspecified',
      entries: encyclopedia.entries,
    );
  }

  Future<({BiblePediaResourceRoot root, List<BiblePediaManifestFile> files})>
  _loadLocalResources(BiblePediaDataset dataset) async {
    final canonicalRootPath = await _resolveCanonicalPath(
      resourceDirectory,
      description: 'repository resource root "${resourceDirectory.path}"',
    );
    final rootType = await FileSystemEntity.type(
      canonicalRootPath,
      followLinks: false,
    );
    if (rootType != FileSystemEntityType.directory) {
      throw const FormatException(
        'repository resource root must resolve to a directory',
      );
    }

    final recordsByPath = <String, BiblePediaManifestFile>{};
    for (final entry in dataset.entries) {
      for (final image in entry.images) {
        final source = image.imageSource;
        if (!source.isLocal) continue;
        final path = validateBiblePediaResourcePath(
          source.value.replaceAll('\\', '/'),
        );
        var record = recordsByPath[path];
        if (record == null) {
          final candidate = File(
            p.joinAll([canonicalRootPath, ...path.split('/')]),
          );
          final candidateType = await FileSystemEntity.type(
            candidate.path,
            followLinks: false,
          );
          if (candidateType == FileSystemEntityType.notFound) {
            throw FormatException(
              'entry "${entry.id}" references missing local resource "$path" '
              'below "${resourceDirectory.path}"',
            );
          }
          if (candidateType != FileSystemEntityType.file &&
              candidateType != FileSystemEntityType.link) {
            throw FormatException(
              'entry "${entry.id}" local resource "$path" is not a regular '
              'file',
            );
          }
          final canonicalFilePath = await _resolveCanonicalPath(
            candidate,
            description: 'local resource "$path"',
          );
          if (!p.isWithin(canonicalRootPath, canonicalFilePath)) {
            throw FormatException(
              'entry "${entry.id}" local resource "$path" resolves outside '
              'the repository resource root',
            );
          }
          final canonicalType = await FileSystemEntity.type(
            canonicalFilePath,
            followLinks: false,
          );
          if (canonicalType != FileSystemEntityType.file) {
            throw FormatException(
              'entry "${entry.id}" local resource "$path" must resolve to a '
              'regular file',
            );
          }
          final canonicalFile = File(canonicalFilePath);
          final byteLength = await canonicalFile.length();
          final digest = await crypto.sha256
              .bind(canonicalFile.openRead())
              .first;
          if (await canonicalFile.length() != byteLength) {
            throw FormatException(
              'local resource "$path" changed while it was being loaded',
            );
          }
          record = BiblePediaManifestFile(
            path: path,
            sha256: digest.toString(),
            byteLength: byteLength,
          );
          recordsByPath[path] = record;
        }
        if (image.sha256 != null && image.sha256 != record.sha256) {
          throw FormatException(
            'entry "${entry.id}" local resource "$path" does not match its '
            'declared SHA-256 digest',
          );
        }
      }
    }

    final paths = recordsByPath.keys.toList()..sort();
    return (
      root: BiblePediaResourceRoot(Directory(canonicalRootPath).uri),
      files: List<BiblePediaManifestFile>.unmodifiable([
        for (final path in paths) recordsByPath[path]!,
      ]),
    );
  }

  Future<EncyclopediaEntry> _loadEntry(
    _ManifestEntry descriptor, {
    required String rootPath,
    required String canonicalRootPath,
  }) async {
    if (p.isAbsolute(descriptor.path)) {
      throw FormatException(
        'manifest entry path must be relative: "${descriptor.path}"',
      );
    }

    final entryPath = p.normalize(p.join(rootPath, descriptor.path));
    if (!p.isWithin(rootPath, entryPath)) {
      throw FormatException(
        'manifest entry path escapes the repository root: '
        '"${descriptor.path}"',
      );
    }

    final entryFile = File(entryPath);
    final canonicalEntryPath = await _resolveCanonicalPath(
      entryFile,
      description: 'manifest entry path "${descriptor.path}"',
    );
    if (!p.isWithin(canonicalRootPath, canonicalEntryPath)) {
      throw FormatException(
        'manifest entry path resolves outside the repository root: '
        '"${descriptor.path}"',
      );
    }

    // Read the exact canonical target that passed the containment check.
    final canonicalEntryFile = File(canonicalEntryPath);
    final json = await _readJsonObject(canonicalEntryFile, kind: 'entry');
    final EncyclopediaEntry entry;
    try {
      entry = EncyclopediaEntry.fromJson(json);
    } on EncyclopediaLoadException {
      rethrow;
    } on FormatException catch (error) {
      throw FormatException(
        'invalid entry file "${entryFile.path}": ${error.message}',
      );
    }

    if (entry.id != descriptor.id) {
      throw FormatException(
        'manifest ID "${descriptor.id}" does not match entry ID '
        '"${entry.id}" in "${entryFile.path}"',
      );
    }
    if (entry.title != descriptor.title) {
      throw FormatException(
        'manifest title "${descriptor.title}" does not match entry title '
        '"${entry.title}" for ID "${entry.id}"',
      );
    }
    if (entry.type != descriptor.type) {
      throw FormatException(
        'manifest type "${descriptor.type.name}" does not match entry type '
        '"${entry.type.name}" for ID "${entry.id}"',
      );
    }
    if (descriptor.legacyIds != null &&
        !listValuesEqual(entry.legacyIds, descriptor.legacyIds!)) {
      throw FormatException(
        'manifest legacyIds ${descriptor.legacyIds} do not match entry '
        'legacyIds ${entry.legacyIds} for ID "${entry.id}"',
      );
    }
    if (descriptor.categoryId != null &&
        entry.categoryId != descriptor.categoryId) {
      throw FormatException(
        'manifest categoryId "${descriptor.categoryId}" does not match entry '
        'categoryId "${entry.categoryId}" for ID "${entry.id}"',
      );
    }

    return entry;
  }

  Future<String> _resolveCanonicalPath(
    FileSystemEntity entity, {
    required String description,
  }) async {
    try {
      return p.normalize(await entity.resolveSymbolicLinks());
    } on FileSystemException catch (error) {
      throw EncyclopediaRepositoryException.fromOsError(
        message: 'could not resolve $description: ${error.message}',
        operation: 'resolve',
        osErrorCode: error.osError?.errorCode,
        path: entity.path,
        cause: error,
      );
    }
  }

  Future<Map<String, Object?>> _readJsonObject(
    File file, {
    required String kind,
  }) async {
    final source = await file.readAsString();
    final Object? decoded;
    try {
      decoded = jsonDecode(source);
    } on FormatException catch (error) {
      throw FormatException(
        'invalid JSON in $kind file "${file.path}": ${error.message}',
      );
    }
    return requireJsonObject(decoded, '$kind file "${file.path}"');
  }
}

final class _ManifestEntry {
  const _ManifestEntry({
    required this.id,
    required this.legacyIds,
    required this.title,
    required this.type,
    required this.categoryId,
    required this.path,
  });

  factory _ManifestEntry.fromJson(Map<String, Object?> json) {
    final id = readRequiredString(json, 'id');
    if (!PediaEntryId.isValid(id)) {
      throw FormatException(
        '"id" ${PediaEntryId.grammarDescription}; got "$id"',
      );
    }
    final legacyIds = json.containsKey('legacyIds')
        ? readStringList(json, 'legacyIds')
        : null;
    if (legacyIds != null) {
      for (var index = 0; index < legacyIds.length; index++) {
        if (!PediaEntryId.isValidLegacy(legacyIds[index])) {
          throw FormatException(
            '"legacyIds[$index]" ${PediaEntryId.legacyGrammarDescription}; '
            'got "${legacyIds[index]}"',
          );
        }
      }
    }
    final categoryId = json.containsKey('categoryId')
        ? readRequiredString(json, 'categoryId')
        : null;
    if (categoryId != null && !PediaCategoryId.isValid(categoryId)) {
      throw FormatException(
        '"categoryId" ${PediaCategoryId.grammarDescription}; got '
        '"$categoryId"',
      );
    }
    return _ManifestEntry(
      id: id,
      legacyIds: legacyIds,
      title: readRequiredString(json, 'title'),
      type: EntryType.fromJson(json['type']),
      categoryId: categoryId,
      path: readRequiredString(json, 'path'),
    );
  }

  final String id;
  final List<String>? legacyIds;
  final String title;
  final EntryType type;
  final String? categoryId;
  final String path;
}

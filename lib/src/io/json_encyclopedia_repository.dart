import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;

import '../model/bible_encyclopedia.dart';
import '../model/encyclopedia_entry.dart';
import '../model/entry_type.dart';
import '../model/model_support.dart';

/// Loads a generated encyclopedia from a manifest and per-entry JSON files.
final class JsonEncyclopediaRepository {
  JsonEncyclopediaRepository(String rootPath)
    : rootDirectory = Directory(rootPath);

  JsonEncyclopediaRepository.fromDirectory(this.rootDirectory);

  final Directory rootDirectory;

  /// Loads `manifest.json` and every entry path declared by it.
  Future<BibleEncyclopedia> load() async {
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
      throw FormatException(
        'unsupported manifest "schemaVersion" $schemaVersion; '
        'expected ${EncyclopediaEntry.currentSchemaVersion}',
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
    return encyclopedia;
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

    return entry;
  }

  Future<String> _resolveCanonicalPath(
    FileSystemEntity entity, {
    required String description,
  }) async {
    try {
      return p.normalize(await entity.resolveSymbolicLinks());
    } on FileSystemException catch (error) {
      throw FormatException('could not resolve $description: ${error.message}');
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
    required this.title,
    required this.type,
    required this.path,
  });

  factory _ManifestEntry.fromJson(Map<String, Object?> json) => _ManifestEntry(
    id: readRequiredString(json, 'id'),
    title: readRequiredString(json, 'title'),
    type: EntryType.fromJson(json['type']),
    path: readRequiredString(json, 'path'),
  );

  final String id;
  final String title;
  final EntryType type;
  final String path;
}

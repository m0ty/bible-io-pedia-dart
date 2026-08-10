import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:path/path.dart' as p;

import '../model/encyclopedia_bundle.dart';
import '../model/model_support.dart';
import 'json_encyclopedia_repository.dart';

const _bundleFileName = 'encyclopedia.bundle.json';
const _manifestFileName = 'runtime.manifest.json';
const _sentinelFileName = '.bible-pedia-runtime';

/// Creates and verifies self-contained, cross-platform runtime artifacts.
final class RuntimeArtifact {
  const RuntimeArtifact._();

  /// Exports a compact bundle, all local images, and a SHA-256 manifest.
  ///
  /// An existing [outputDirectory] is replaced only when it contains the
  /// runtime sentinel created by this exporter. This prevents an accidental
  /// recursive delete of an unrelated directory.
  static Future<RuntimeArtifactReport> export({
    required Directory sourceDirectory,
    required Directory outputDirectory,
  }) async {
    if (!await sourceDirectory.exists()) {
      throw FileSystemException(
        'The encyclopedia data directory does not exist.',
        sourceDirectory.path,
      );
    }
    await _requireSeparateTrees(sourceDirectory, outputDirectory);

    final sourceBundleFile = File(
      p.join(sourceDirectory.path, _bundleFileName),
    );
    if (!await sourceBundleFile.exists()) {
      throw FileSystemException(
        'The encyclopedia bundle does not exist.',
        sourceBundleFile.path,
      );
    }
    final bundle = BibleEncyclopediaBundle.fromUtf8Bytes(
      await sourceBundleFile.readAsBytes(),
    );
    final repository = await JsonEncyclopediaRepository.fromDirectory(
      sourceDirectory,
    ).load();
    if (bundle.encyclopedia != repository.encyclopedia) {
      throw const FormatException(
        'encyclopedia.bundle.json does not match manifest.json and its entry '
        'files; regenerate the source data before export',
      );
    }

    final outputPath = p.normalize(outputDirectory.absolute.path);
    await outputDirectory.parent.create(recursive: true);
    await _requireManagedDestination(outputDirectory);
    final stagingDirectory = Directory(
      '$outputPath.staging-$pid-${DateTime.now().microsecondsSinceEpoch}',
    );
    await stagingDirectory.create();

    var installed = false;
    try {
      final outputBundle = File(p.join(stagingDirectory.path, _bundleFileName));
      await outputBundle.writeAsBytes(bundle.toUtf8Bytes(), flush: true);

      final sourceImages = Directory(p.join(sourceDirectory.path, 'images'));
      if (await sourceImages.exists()) {
        await _copyImageTree(sourceImages, stagingDirectory);
      }

      final files = await _hashPayloadFiles(stagingDirectory);
      final manifest = <String, Object?>{
        'schemaVersion': 1,
        'datasetId': bundle.datasetId,
        'languageCode': bundle.languageCode,
        'contentVersion': bundle.contentVersion,
        'coverage': bundle.coverage.toJson(),
        'provenance': bundle.provenance.toJson(),
        'rights': bundle.rights.toJson(),
        'files': [for (final file in files) file.toJson()],
      };
      await File(
        p.join(stagingDirectory.path, _manifestFileName),
      ).writeAsString(
        '${const JsonEncoder.withIndent('  ').convert(manifest)}\n',
      );
      await File(
        p.join(stagingDirectory.path, _sentinelFileName),
      ).writeAsString('bible-pedia-dart runtime artifact v1\n', flush: true);

      final stagedReport = await verify(stagingDirectory);
      await _installStagedDirectory(stagingDirectory, outputDirectory);
      installed = true;
      return RuntimeArtifactReport(
        directory: outputDirectory,
        bundle: stagedReport.bundle,
        files: stagedReport.files,
      );
    } finally {
      if (!installed && await stagingDirectory.exists()) {
        await stagingDirectory.delete(recursive: true);
      }
    }
  }

  /// Verifies every payload file and checks manifest metadata against bundle.
  static Future<RuntimeArtifactReport> verify(
    Directory artifactDirectory,
  ) async {
    final artifactType = await FileSystemEntity.type(
      artifactDirectory.path,
      followLinks: false,
    );
    if (artifactType == FileSystemEntityType.notFound) {
      throw FileSystemException(
        'The runtime artifact directory does not exist.',
        artifactDirectory.path,
      );
    }
    if (artifactType != FileSystemEntityType.directory) {
      throw FileSystemException(
        'The runtime artifact path must be a directory, not a symbolic link.',
        artifactDirectory.path,
      );
    }
    final manifestFile = File(
      p.join(artifactDirectory.path, _manifestFileName),
    );
    final manifestType = await FileSystemEntity.type(
      manifestFile.path,
      followLinks: false,
    );
    if (manifestType == FileSystemEntityType.notFound) {
      throw FileSystemException(
        'The runtime artifact manifest does not exist.',
        manifestFile.path,
      );
    }
    if (manifestType != FileSystemEntityType.file) {
      throw FileSystemException(
        'The runtime artifact manifest must be a regular file.',
        manifestFile.path,
      );
    }

    final Object? decoded;
    try {
      decoded = jsonDecode(await manifestFile.readAsString());
    } on FormatException catch (error) {
      throw FormatException('invalid runtime manifest JSON: ${error.message}');
    }
    final manifest = requireJsonObject(decoded, 'runtime manifest');
    final schemaVersion = readRequiredInt(manifest, 'schemaVersion');
    if (schemaVersion != 1) {
      throw FormatException(
        'unsupported runtime manifest schema version $schemaVersion; expected 1',
      );
    }

    final actualPayloadPaths = await _scanPayloadFiles(artifactDirectory);

    final declaredFiles = readObjectList(
      manifest,
      'files',
      RuntimeArtifactFile.fromJson,
    );
    final declaredPaths = <String>{};
    final declaredPathsByWindowsKey = <String, String>{};
    for (final declared in declaredFiles) {
      final windowsKey = declared.path.toLowerCase();
      if (windowsKey == _manifestFileName.toLowerCase() ||
          windowsKey == _sentinelFileName.toLowerCase()) {
        throw FormatException(
          'runtime manifest cannot declare reserved path "${declared.path}"',
        );
      }
      if (!declaredPaths.add(declared.path)) {
        throw FormatException(
          'runtime manifest contains duplicate path "${declared.path}"',
        );
      }
      final collidingPath = declaredPathsByWindowsKey[windowsKey];
      if (collidingPath != null) {
        throw FormatException(
          'runtime manifest paths "$collidingPath" and "${declared.path}" '
          'collide on case-insensitive file systems',
        );
      }
      String? prefixCollision;
      for (final existing in declaredPathsByWindowsKey.entries) {
        if (windowsKey.startsWith('${existing.key}/') ||
            existing.key.startsWith('$windowsKey/')) {
          prefixCollision = existing.value;
          break;
        }
      }
      if (prefixCollision != null) {
        throw FormatException(
          'runtime manifest paths "$prefixCollision" and "${declared.path}" '
          'collide as a file/directory pair on case-insensitive file systems',
        );
      }
      declaredPathsByWindowsKey[windowsKey] = declared.path;
      final file = _artifactFile(artifactDirectory, declared.path);
      final fileType = await FileSystemEntity.type(
        file.path,
        followLinks: false,
      );
      if (fileType == FileSystemEntityType.notFound) {
        throw FormatException(
          'runtime artifact is missing declared file "${declared.path}"',
        );
      }
      if (fileType != FileSystemEntityType.file) {
        throw FormatException(
          'runtime artifact path "${declared.path}" is not a regular file',
        );
      }
      final bytes = await file.readAsBytes();
      if (bytes.length != declared.byteLength) {
        throw FormatException(
          'runtime artifact file "${declared.path}" has ${bytes.length} bytes; '
          'expected ${declared.byteLength}',
        );
      }
      final actualHash = sha256.convert(bytes).toString();
      if (actualHash != declared.sha256) {
        throw FormatException(
          'runtime artifact file "${declared.path}" failed SHA-256 verification',
        );
      }
    }
    if (!declaredPaths.contains(_bundleFileName)) {
      throw const FormatException(
        'runtime manifest must declare encyclopedia.bundle.json',
      );
    }

    final untracked = actualPayloadPaths.difference(declaredPaths);
    if (untracked.isNotEmpty) {
      final sorted = untracked.toList()..sort();
      throw FormatException(
        'runtime artifact contains untracked payload file "${sorted.first}"',
      );
    }

    final bundle = BibleEncyclopediaBundle.fromUtf8Bytes(
      await _artifactFile(artifactDirectory, _bundleFileName).readAsBytes(),
    );
    _validateBundleImages(bundle, {
      for (final file in declaredFiles) file.path: file.sha256,
    });
    _expectManifestValue(manifest, 'datasetId', bundle.datasetId);
    _expectManifestValue(manifest, 'languageCode', bundle.languageCode);
    _expectManifestValue(manifest, 'contentVersion', bundle.contentVersion);
    if (!_jsonValuesEqual(manifest['coverage'], bundle.coverage.toJson()) ||
        !_jsonValuesEqual(manifest['provenance'], bundle.provenance.toJson()) ||
        !_jsonValuesEqual(manifest['rights'], bundle.rights.toJson())) {
      throw const FormatException(
        'runtime manifest metadata does not match the encyclopedia bundle',
      );
    }

    return RuntimeArtifactReport(
      directory: artifactDirectory,
      bundle: bundle,
      files: declaredFiles,
    );
  }
}

void _validateBundleImages(
  BibleEncyclopediaBundle bundle,
  Map<String, String> declaredHashes,
) {
  for (final entry in bundle.entries) {
    for (final image in entry.images) {
      final uri = Uri.tryParse(image.source);
      if (uri?.hasScheme == true) {
        if (uri!.scheme == 'data' && image.sha256 != null) {
          final actualHash = sha256
              .convert(UriData.fromUri(uri).contentAsBytes())
              .toString();
          if (actualHash != image.sha256) {
            throw FormatException(
              'entry "${entry.id}" has a data image that does not match its '
              'declared SHA-256 digest',
            );
          }
        }
        continue;
      }
      final path = _validateArtifactPath(_portablePath(image.source));
      final artifactHash = declaredHashes[path];
      if (artifactHash == null) {
        throw FormatException(
          'entry "${entry.id}" references image "$path" that is not in the '
          'runtime manifest',
        );
      }
      if (image.sha256 != null && image.sha256 != artifactHash) {
        throw FormatException(
          'entry "${entry.id}" image "$path" does not match its declared '
          'SHA-256 digest',
        );
      }
    }
  }
}

/// One file protected by a runtime artifact's SHA-256 manifest.
final class RuntimeArtifactFile {
  RuntimeArtifactFile({
    required String path,
    required String sha256,
    required int byteLength,
  }) : path = _validateArtifactPath(path),
       sha256 = _validateSha256(sha256),
       byteLength = _validateByteLength(byteLength);

  factory RuntimeArtifactFile.fromJson(Map<String, Object?> json) {
    try {
      return RuntimeArtifactFile(
        path: readRequiredString(json, 'path'),
        sha256: readRequiredString(json, 'sha256'),
        byteLength: readRequiredInt(json, 'bytes'),
      );
    } on ArgumentError catch (error) {
      throw FormatException('invalid runtime file record: ${error.message}');
    }
  }

  final String path;
  final String sha256;
  final int byteLength;

  Map<String, Object?> toJson() => {
    'path': path,
    'sha256': sha256,
    'bytes': byteLength,
  };
}

/// Successful runtime artifact export or verification details.
final class RuntimeArtifactReport {
  RuntimeArtifactReport({
    required this.directory,
    required this.bundle,
    required Iterable<RuntimeArtifactFile> files,
  }) : files = immutableList(files);

  final Directory directory;
  final BibleEncyclopediaBundle bundle;
  final List<RuntimeArtifactFile> files;
}

Future<void> _copyImageTree(
  Directory sourceImages,
  Directory stagingDirectory,
) async {
  await for (final entity in sourceImages.list(
    recursive: true,
    followLinks: false,
  )) {
    if (entity is Link) {
      throw FileSystemException(
        'Symbolic links are not allowed in runtime image trees.',
        entity.path,
      );
    }
    if (entity is! File) continue;
    final relative = p.relative(entity.path, from: sourceImages.path);
    final destination = File(p.join(stagingDirectory.path, 'images', relative));
    await destination.parent.create(recursive: true);
    await entity.copy(destination.path);
  }
}

Future<List<RuntimeArtifactFile>> _hashPayloadFiles(Directory directory) async {
  final paths = <String>[];
  await for (final entity in directory.list(
    recursive: true,
    followLinks: false,
  )) {
    if (entity is Link) {
      throw FileSystemException(
        'Symbolic links are not allowed in runtime artifacts.',
        entity.path,
      );
    }
    if (entity is File) {
      paths.add(_portablePath(p.relative(entity.path, from: directory.path)));
    }
  }
  paths.sort();
  final records = <RuntimeArtifactFile>[];
  for (final relativePath in paths) {
    final bytes = await _artifactFile(directory, relativePath).readAsBytes();
    records.add(
      RuntimeArtifactFile(
        path: relativePath,
        sha256: sha256.convert(bytes).toString(),
        byteLength: bytes.length,
      ),
    );
  }
  return records;
}

Future<void> _requireManagedDestination(Directory outputDirectory) async {
  final type = await FileSystemEntity.type(
    outputDirectory.path,
    followLinks: false,
  );
  if (type == FileSystemEntityType.notFound) return;
  if (type != FileSystemEntityType.directory) {
    throw FileSystemException(
      'The runtime output path must be a directory.',
      outputDirectory.path,
    );
  }
  final sentinel = File(p.join(outputDirectory.path, _sentinelFileName));
  final sentinelType = await FileSystemEntity.type(
    sentinel.path,
    followLinks: false,
  );
  if (sentinelType != FileSystemEntityType.file ||
      (await sentinel.readAsString()).trim() !=
          'bible-pedia-dart runtime artifact v1') {
    throw FileSystemException(
      'Refusing to replace an output directory not created by this exporter.',
      outputDirectory.path,
    );
  }
}

Future<void> _installStagedDirectory(
  Directory stagingDirectory,
  Directory outputDirectory,
) async {
  final outputExists = await outputDirectory.exists();
  Directory? backup;
  if (outputExists) {
    backup = Directory(
      '${outputDirectory.absolute.path}.backup-$pid-'
      '${DateTime.now().microsecondsSinceEpoch}',
    );
    await outputDirectory.rename(backup.path);
  }
  try {
    await stagingDirectory.rename(outputDirectory.absolute.path);
  } catch (_) {
    if (backup != null && await backup.exists()) {
      await backup.rename(outputDirectory.absolute.path);
    }
    rethrow;
  }
  if (backup != null && await backup.exists()) {
    await backup.delete(recursive: true);
  }
}

Future<void> _requireSeparateTrees(Directory source, Directory output) async {
  final sourcePath = p.normalize(await source.resolveSymbolicLinks());
  final outputPath = await _resolvePotentialPath(output.absolute.path);
  if (p.equals(sourcePath, outputPath) ||
      p.isWithin(sourcePath, outputPath) ||
      p.isWithin(outputPath, sourcePath)) {
    throw ArgumentError.value(
      output.path,
      'outputDirectory',
      'must be separate from the source data tree',
    );
  }
}

Future<String> _resolvePotentialPath(String path) async {
  var candidate = p.normalize(p.absolute(path));
  final missingSegments = <String>[];
  var candidateType = await FileSystemEntity.type(
    candidate,
    followLinks: false,
  );
  while (candidateType == FileSystemEntityType.notFound) {
    final parent = p.dirname(candidate);
    if (p.equals(parent, candidate)) return candidate;
    missingSegments.insert(0, p.basename(candidate));
    candidate = parent;
    candidateType = await FileSystemEntity.type(candidate, followLinks: false);
  }
  final FileSystemEntity existingEntity = switch (candidateType) {
    FileSystemEntityType.directory => Directory(candidate),
    FileSystemEntityType.file => File(candidate),
    FileSystemEntityType.link => Link(candidate),
    _ => Directory(candidate),
  };
  final resolvedBase = await existingEntity.resolveSymbolicLinks();
  return p.normalize(p.joinAll([resolvedBase, ...missingSegments]));
}

Future<Set<String>> _scanPayloadFiles(Directory artifactDirectory) async {
  final paths = <String>{};
  final pathsByWindowsKey = <String, String>{};
  await for (final entity in artifactDirectory.list(
    recursive: true,
    followLinks: false,
  )) {
    final relative = _portablePath(
      p.relative(entity.path, from: artifactDirectory.path),
    );
    if (entity is Link) {
      throw FormatException(
        'runtime artifacts cannot contain symbolic link "$relative"',
      );
    }
    if (entity is File &&
        relative != _manifestFileName &&
        relative != _sentinelFileName) {
      _validateArtifactPath(relative);
      final windowsKey = relative.toLowerCase();
      final collidingPath = pathsByWindowsKey[windowsKey];
      if (collidingPath != null) {
        throw FormatException(
          'runtime artifact paths "$collidingPath" and "$relative" collide '
          'on case-insensitive file systems',
        );
      }
      pathsByWindowsKey[windowsKey] = relative;
      paths.add(relative);
    }
  }
  return paths;
}

File _artifactFile(Directory root, String relativePath) =>
    File(p.joinAll([root.path, ...relativePath.split('/')]));

String _portablePath(String value) => value.replaceAll('\\', '/');

String _validateArtifactPath(String value) {
  final normalized = p.posix.normalize(value);
  if (value != normalized ||
      value.startsWith('/') ||
      value.contains('\\') ||
      normalized == '.' ||
      normalized == '..' ||
      normalized.startsWith('../') ||
      Uri.tryParse(value)?.hasScheme == true) {
    throw ArgumentError.value(
      value,
      'path',
      'must be a normalized relative POSIX path',
    );
  }
  for (final segment in value.split('/')) {
    if (RegExp(r'[<>:"|?*\x00-\x1f\x7f]').hasMatch(segment) ||
        segment.endsWith('.') ||
        segment.endsWith(' ') ||
        _windowsReservedName.hasMatch(segment)) {
      throw ArgumentError.value(
        value,
        'path',
        'must be valid on Windows, macOS, and POSIX file systems',
      );
    }
  }
  return value;
}

final RegExp _windowsReservedName = RegExp(
  r'^(?:con|prn|aux|nul|com[1-9]|lpt[1-9])(?:\..*)?$',
  caseSensitive: false,
);

String _validateSha256(String value) {
  if (!RegExp(r'^[a-f0-9]{64}$').hasMatch(value)) {
    throw ArgumentError.value(
      value,
      'sha256',
      'must be a lowercase SHA-256 digest',
    );
  }
  return value;
}

int _validateByteLength(int value) {
  if (value < 0) {
    throw ArgumentError.value(value, 'byteLength', 'must not be negative');
  }
  return value;
}

void _expectManifestValue(
  Map<String, Object?> manifest,
  String key,
  String expected,
) {
  final actual = readRequiredString(manifest, key);
  if (actual != expected) {
    throw FormatException(
      'runtime manifest "$key" is "$actual"; bundle declares "$expected"',
    );
  }
}

bool _jsonValuesEqual(Object? left, Object? right) {
  if (identical(left, right) || left == right) return true;
  if (left is List && right is List) {
    if (left.length != right.length) return false;
    for (var index = 0; index < left.length; index++) {
      if (!_jsonValuesEqual(left[index], right[index])) return false;
    }
    return true;
  }
  if (left is Map && right is Map) {
    if (left.length != right.length || !left.keys.every(right.containsKey)) {
      return false;
    }
    return left.keys.every((key) => _jsonValuesEqual(left[key], right[key]));
  }
  return false;
}

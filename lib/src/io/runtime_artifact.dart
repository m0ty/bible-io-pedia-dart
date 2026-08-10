import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:path/path.dart' as p;

import '../model/bible_pedia_artifact.dart';
import '../model/bible_pedia_bundle_codec.dart';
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
    final bundle = const BiblePediaBundleCodec().decodeUtf8(
      await sourceBundleFile.readAsBytes(),
    );
    final repositoryArtifact = await JsonEncyclopediaRepository.fromDirectory(
      sourceDirectory,
    ).load();
    if (!listValuesEqual(bundle.entries, repositoryArtifact.dataset.entries)) {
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
      await outputBundle.writeAsBytes(
        const BiblePediaBundleCodec().encodeUtf8(bundle),
        flush: true,
      );

      final sourceImages = Directory(p.join(sourceDirectory.path, 'images'));
      final sourceImagesType = await FileSystemEntity.type(
        sourceImages.path,
        followLinks: false,
      );
      if (sourceImagesType == FileSystemEntityType.link) {
        throw FileSystemException(
          'The source image root must not be a symbolic link.',
          sourceImages.path,
        );
      }
      if (sourceImagesType != FileSystemEntityType.notFound &&
          sourceImagesType != FileSystemEntityType.directory) {
        throw FileSystemException(
          'The source image root must be a directory.',
          sourceImages.path,
        );
      }
      if (sourceImagesType == FileSystemEntityType.directory) {
        final canonicalSourcePath = p.normalize(
          await sourceDirectory.resolveSymbolicLinks(),
        );
        final canonicalImagesPath = p.normalize(
          await sourceImages.resolveSymbolicLinks(),
        );
        if (p.equals(canonicalSourcePath, canonicalImagesPath) ||
            !p.isWithin(canonicalSourcePath, canonicalImagesPath)) {
          throw FileSystemException(
            'The source image root resolves outside the source data tree.',
            sourceImages.path,
          );
        }
        await _copyImageTree(
          sourceImages,
          stagingDirectory,
          canonicalSourceRoot: canonicalImagesPath,
        );
      }

      final files = await _hashPayloadFiles(stagingDirectory);
      final manifest = BiblePediaManifest.forDataset(bundle, files: files);
      await File(
        p.join(stagingDirectory.path, _manifestFileName),
      ).writeAsString(
        '${const JsonEncoder.withIndent('  ').convert(manifest.toJson())}\n',
      );
      await File(
        p.join(stagingDirectory.path, _sentinelFileName),
      ).writeAsString('bible-pedia-dart runtime artifact v1\n', flush: true);

      final stagedReport = await verify(stagingDirectory);
      await _installStagedDirectory(stagingDirectory, outputDirectory);
      installed = true;
      return RuntimeArtifactReport(
        directory: outputDirectory,
        artifact: BiblePediaArtifact(
          dataset: stagedReport.artifact.dataset,
          manifest: stagedReport.artifact.manifest,
          resourceRoot: BiblePediaResourceRoot(outputDirectory.absolute.uri),
        ),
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
    final manifestJson = requireJsonObject(decoded, 'runtime manifest');
    final schemaVersion = readRequiredInt(manifestJson, 'schemaVersion');
    if (schemaVersion != 1) {
      throw FormatException(
        'unsupported runtime manifest schema version $schemaVersion; expected 1',
      );
    }

    final actualPayloadPaths = await _scanPayloadFiles(artifactDirectory);

    final manifest = BiblePediaManifest.fromJson(manifestJson);
    final declaredFiles = manifest.files;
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
      if (!declared.hasIntegrity) {
        throw FormatException(
          'runtime manifest file "${declared.path}" must declare integrity',
        );
      }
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

    final bundle = const BiblePediaBundleCodec().decodeUtf8(
      await _artifactFile(artifactDirectory, _bundleFileName).readAsBytes(),
    );
    _validateBundleImages(bundle, {
      for (final file in declaredFiles) file.path: file.sha256!,
    });
    try {
      return RuntimeArtifactReport(
        directory: artifactDirectory,
        artifact: BiblePediaArtifact(
          dataset: bundle,
          manifest: manifest,
          resourceRoot: BiblePediaResourceRoot(artifactDirectory.absolute.uri),
        ),
      );
    } on ArgumentError catch (error) {
      throw FormatException(
        'runtime manifest metadata or resources do not match the '
        'encyclopedia bundle: ${error.message}',
      );
    }
  }

  /// Verifies and loads a complete runtime artifact.
  static Future<BiblePediaArtifact> load(Directory artifactDirectory) async =>
      (await verify(artifactDirectory)).artifact;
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

/// Deprecated spelling for a file in [BiblePediaManifest].
@Deprecated('Use BiblePediaManifestFile')
typedef RuntimeArtifactFile = BiblePediaManifestFile;

/// Successful runtime artifact export or verification details.
final class RuntimeArtifactReport {
  factory RuntimeArtifactReport({
    required Directory directory,
    required BiblePediaArtifact artifact,
  }) {
    final dataset = artifact.dataset;
    if (dataset is! BibleEncyclopediaBundle) {
      throw ArgumentError.value(
        dataset,
        'artifact',
        'must contain a BibleEncyclopediaBundle',
      );
    }
    return RuntimeArtifactReport._(
      directory: directory,
      artifact: artifact,
      bundle: dataset,
    );
  }

  const RuntimeArtifactReport._({
    required this.directory,
    required this.artifact,
    required this.bundle,
  });

  final Directory directory;
  final BiblePediaArtifact artifact;
  final BibleEncyclopediaBundle bundle;

  List<BiblePediaManifestFile> get files => artifact.manifest.files;
}

Future<void> _copyImageTree(
  Directory sourceImages,
  Directory stagingDirectory, {
  required String canonicalSourceRoot,
}) async {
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
    final canonicalFilePath = p.normalize(await entity.resolveSymbolicLinks());
    if (!p.isWithin(canonicalSourceRoot, canonicalFilePath)) {
      throw FileSystemException(
        'A source image resolves outside the source image tree.',
        entity.path,
      );
    }
    final canonicalType = await FileSystemEntity.type(
      canonicalFilePath,
      followLinks: false,
    );
    if (canonicalType != FileSystemEntityType.file) {
      throw FileSystemException(
        'A source image must resolve to a regular file.',
        entity.path,
      );
    }
    final relative = p.relative(entity.path, from: sourceImages.path);
    final destination = File(p.join(stagingDirectory.path, 'images', relative));
    await destination.parent.create(recursive: true);
    await File(canonicalFilePath).copy(destination.path);
  }
}

Future<List<BiblePediaManifestFile>> _hashPayloadFiles(
  Directory directory,
) async {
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
  final records = <BiblePediaManifestFile>[];
  for (final relativePath in paths) {
    final bytes = await _artifactFile(directory, relativePath).readAsBytes();
    records.add(
      BiblePediaManifestFile(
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

import 'package:crypto/crypto.dart' as crypto;

import 'bible_pedia_dataset.dart';
import 'bundle_metadata.dart';
import 'editorial_coverage.dart';
import 'image_source.dart';
import 'model_support.dart';

/// A platform-neutral root from which logical artifact resources are loaded.
///
/// The URI scheme is intentionally application-defined. For example, Flutter
/// may interpret `asset:///assets/bible_pedia/` as an asset-bundle root, while
/// a downloader may use an HTTPS or file URI. Resolution is confined to this
/// root and accepts only normalized, portable relative paths.
final class BiblePediaResourceRoot {
  factory BiblePediaResourceRoot(Uri uri) {
    if (!uri.isAbsolute ||
        uri.scheme.isEmpty ||
        uri.isScheme('data') ||
        !uri.path.startsWith('/')) {
      throw ArgumentError.value(
        uri,
        'uri',
        'must be an absolute hierarchical resource-root URI',
      );
    }
    if (uri.hasQuery || uri.hasFragment || uri.userInfo.isNotEmpty) {
      throw ArgumentError.value(
        uri,
        'uri',
        'must not contain credentials, a query, or a fragment',
      );
    }
    final segments = uri.pathSegments;
    if (segments.any((segment) => segment == '.' || segment == '..')) {
      throw ArgumentError.value(
        uri,
        'uri',
        'must not contain traversal path segments',
      );
    }
    final path = uri.path.endsWith('/') ? uri.path : '${uri.path}/';
    return BiblePediaResourceRoot._(uri.replace(path: path));
  }

  factory BiblePediaResourceRoot.parse(String value) {
    if (_containsEncodedTraversal(value)) {
      throw ArgumentError.value(
        value,
        'value',
        'must not contain encoded traversal path segments',
      );
    }
    final uri = Uri.tryParse(value);
    if (uri == null) {
      throw ArgumentError.value(value, 'value', 'must be a valid URI');
    }
    return BiblePediaResourceRoot(uri);
  }

  /// Creates a logical root commonly mapped to a Flutter asset bundle.
  factory BiblePediaResourceRoot.asset(String assetPath) {
    final portable = validateBiblePediaResourcePath(assetPath);
    return BiblePediaResourceRoot(Uri(scheme: 'asset', path: '/$portable/'));
  }

  const BiblePediaResourceRoot._(this.uri);

  final Uri uri;

  /// Resolves [relativePath] without allowing it to escape this root.
  Uri resolvePath(String relativePath) {
    final safePath = validateBiblePediaResourcePath(relativePath);
    final result = uri.resolveUri(Uri(path: safePath));
    if (result.scheme != uri.scheme ||
        result.authority != uri.authority ||
        !result.path.startsWith(uri.path)) {
      throw StateError('resolved resource escaped its declared root');
    }
    return result;
  }

  Uri resolveImage(LocalImageSource source) => resolvePath(source.portablePath);

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is BiblePediaResourceRoot && uri == other.uri;

  @override
  int get hashCode => uri.hashCode;

  @override
  String toString() => uri.toString();
}

/// One logical file declared by a loaded Bible Pedia artifact.
///
/// Integrity fields are present for verified runtime artifacts and may be
/// absent for authoring repositories that do not ship a hash manifest.
final class BiblePediaManifestFile {
  BiblePediaManifestFile({
    required String path,
    String? sha256,
    int? byteLength,
  }) : path = validateBiblePediaResourcePath(path),
       sha256 = _validateSha256(sha256),
       byteLength = _validateByteLength(byteLength) {
    if ((sha256 == null) != (byteLength == null)) {
      throw ArgumentError(
        'sha256 and byteLength must either both be supplied or both omitted',
      );
    }
  }

  factory BiblePediaManifestFile.fromJson(Map<String, Object?> json) {
    try {
      final hasHash = json.containsKey('sha256');
      final hasLength = json.containsKey('bytes');
      if (hasHash != hasLength) {
        throw const FormatException(
          'resource integrity requires both "sha256" and "bytes"',
        );
      }
      return BiblePediaManifestFile(
        path: readRequiredString(json, 'path'),
        sha256: hasHash ? readRequiredString(json, 'sha256') : null,
        byteLength: hasLength ? readRequiredInt(json, 'bytes') : null,
      );
    } on ArgumentError catch (error) {
      throw FormatException('invalid artifact file record: ${error.message}');
    }
  }

  final String path;
  final String? sha256;
  final int? byteLength;

  bool get hasIntegrity => sha256 != null;

  /// Verifies an exact payload against this manifest record.
  ///
  /// This operation is platform-neutral so asset bundles, downloaded files,
  /// and in-memory payloads can enforce the same manifest contract as the
  /// `dart:io` runtime verifier.
  void verifyBytes(List<int> bytes) {
    if (!hasIntegrity) {
      throw FormatException(
        'artifact file "$path" does not declare payload integrity',
      );
    }
    if (bytes.length != byteLength) {
      throw FormatException(
        'artifact file "$path" has ${bytes.length} bytes; '
        'expected $byteLength',
      );
    }
    final actualHash = crypto.sha256.convert(bytes).toString();
    if (actualHash != sha256) {
      throw FormatException(
        'artifact file "$path" failed SHA-256 verification',
      );
    }
  }

  Map<String, Object?> toJson() => {
    'path': path,
    if (sha256 != null) 'sha256': sha256,
    if (byteLength != null) 'bytes': byteLength,
  };

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is BiblePediaManifestFile &&
          path == other.path &&
          sha256 == other.sha256 &&
          byteLength == other.byteLength;

  @override
  int get hashCode => Object.hash(path, sha256, byteLength);
}

/// Platform-neutral metadata and logical resources for a loaded artifact.
final class BiblePediaManifest {
  factory BiblePediaManifest({
    int schemaVersion = 1,
    required String datasetId,
    required String languageCode,
    required String contentVersion,
    required EditorialCoverage coverage,
    required BundleProvenance provenance,
    required ContentRights rights,
    Iterable<BiblePediaManifestFile> files = const [],
  }) {
    if (schemaVersion != currentSchemaVersion) {
      throw ArgumentError.value(
        schemaVersion,
        'schemaVersion',
        'unsupported artifact manifest schema version; expected '
            '$currentSchemaVersion',
      );
    }
    final copiedFiles = immutableList(files);
    final byPath = <String, BiblePediaManifestFile>{};
    final caseInsensitivePaths = <String, String>{};
    for (final file in copiedFiles) {
      if (byPath.containsKey(file.path)) {
        throw ArgumentError.value(file.path, 'files', 'contains a duplicate');
      }
      final folded = file.path.toLowerCase();
      final collision = caseInsensitivePaths[folded];
      if (collision != null) {
        throw ArgumentError.value(
          file.path,
          'files',
          'and "$collision" collide on case-insensitive file systems',
        );
      }
      for (final existing in caseInsensitivePaths.entries) {
        if (folded.startsWith('${existing.key}/') ||
            existing.key.startsWith('$folded/')) {
          throw ArgumentError.value(
            file.path,
            'files',
            'collides with "${existing.value}" as a file/directory pair',
          );
        }
      }
      byPath[file.path] = file;
      caseInsensitivePaths[folded] = file.path;
    }
    return BiblePediaManifest._(
      schemaVersion: schemaVersion,
      datasetId: requireNonBlankArgument(datasetId, 'datasetId'),
      languageCode: requireNonBlankArgument(languageCode, 'languageCode'),
      contentVersion: requireNonBlankArgument(contentVersion, 'contentVersion'),
      coverage: coverage,
      provenance: provenance,
      rights: rights,
      files: copiedFiles,
      filesByPath: Map.unmodifiable(byPath),
    );
  }

  factory BiblePediaManifest.forDataset(
    BiblePediaDataset dataset, {
    Iterable<BiblePediaManifestFile> files = const [],
  }) => BiblePediaManifest(
    datasetId: dataset.datasetId,
    languageCode: dataset.languageCode,
    contentVersion: dataset.contentVersion,
    coverage: dataset.coverage,
    provenance: dataset.provenance,
    rights: dataset.rights,
    files: files,
  );

  factory BiblePediaManifest.fromJson(Map<String, Object?> json) {
    try {
      return BiblePediaManifest(
        schemaVersion: readRequiredInt(json, 'schemaVersion'),
        datasetId: readRequiredString(json, 'datasetId'),
        languageCode: readRequiredString(json, 'languageCode'),
        contentVersion: readRequiredString(json, 'contentVersion'),
        coverage: EditorialCoverage.fromJson(
          readRequiredObject(json, 'coverage'),
        ),
        provenance: BundleProvenance.fromJson(
          readRequiredObject(json, 'provenance'),
        ),
        rights: ContentRights.fromJson(readRequiredObject(json, 'rights')),
        files: readObjectList(json, 'files', BiblePediaManifestFile.fromJson),
      );
    } on ArgumentError catch (error) {
      throw FormatException('invalid artifact manifest: ${error.message}');
    }
  }

  const BiblePediaManifest._({
    required this.schemaVersion,
    required this.datasetId,
    required this.languageCode,
    required this.contentVersion,
    required this.coverage,
    required this.provenance,
    required this.rights,
    required this.files,
    required Map<String, BiblePediaManifestFile> filesByPath,
  }) : _filesByPath = filesByPath;

  final int schemaVersion;
  final String datasetId;
  final String languageCode;
  final String contentVersion;
  final EditorialCoverage coverage;
  final BundleProvenance provenance;
  final ContentRights rights;
  final List<BiblePediaManifestFile> files;
  final Map<String, BiblePediaManifestFile> _filesByPath;

  /// Current version of the platform-neutral artifact manifest contract.
  static const int currentSchemaVersion = 1;

  BiblePediaManifestFile? fileByPath(String path) =>
      _filesByPath[validateBiblePediaResourcePath(path)];

  /// Requires [path] to be declared and verifies its exact payload bytes.
  void verifyPayload(String path, List<int> bytes) {
    final normalizedPath = validateBiblePediaResourcePath(path);
    final file = _filesByPath[normalizedPath];
    if (file == null) {
      throw FormatException(
        'artifact manifest does not declare file "$normalizedPath"',
      );
    }
    file.verifyBytes(bytes);
  }

  Map<String, Object?> toJson() => {
    'schemaVersion': schemaVersion,
    'datasetId': datasetId,
    'languageCode': languageCode,
    'contentVersion': contentVersion,
    'coverage': coverage.toJson(),
    'provenance': provenance.toJson(),
    'rights': rights.toJson(),
    'files': [for (final file in files) file.toJson()],
  };
}

/// A dataset together with the manifest and origin of its logical resources.
final class BiblePediaArtifact {
  BiblePediaArtifact({
    required this.dataset,
    required this.manifest,
    required this.resourceRoot,
  }) {
    if (manifest.datasetId != dataset.datasetId ||
        manifest.languageCode != dataset.languageCode ||
        manifest.contentVersion != dataset.contentVersion ||
        manifest.coverage != dataset.coverage ||
        manifest.provenance != dataset.provenance ||
        manifest.rights != dataset.rights) {
      throw ArgumentError(
        'artifact manifest metadata must match the loaded dataset',
      );
    }
    final validatedLocalFiles = <String, BiblePediaManifestFile>{};
    BiblePediaManifestFile requireLocalFile(
      LocalImageSource source, {
      required String entryId,
      required String origin,
    }) {
      final cached = validatedLocalFiles[source.portablePath];
      if (cached != null) return cached;
      final file = manifest.fileByPath(source.portablePath);
      if (file == null) {
        throw ArgumentError.value(
          source.portablePath,
          'manifest',
          'does not declare a local image used by $origin in entry '
              '"$entryId"',
        );
      }
      validatedLocalFiles[source.portablePath] = file;
      return file;
    }

    for (final entry in dataset.entries) {
      for (final image in entry.images) {
        final source = image.imageSource;
        if (source is! LocalImageSource) continue;
        final file = requireLocalFile(
          source,
          entryId: entry.id,
          origin: 'structured image metadata',
        );
        if (image.sha256 != null &&
            file.sha256 != null &&
            image.sha256 != file.sha256) {
          throw ArgumentError.value(
            source.portablePath,
            'manifest',
            'declares SHA-256 "${file.sha256}" but entry "${entry.id}" '
                'declares "${image.sha256}"',
          );
        }
      }
      for (final markdownImage in entry.document.images) {
        final source = markdownImage.imageSource;
        if (source == null) {
          final location = markdownImage.sourceSpan == null
              ? ''
              : ' at offset ${markdownImage.sourceSpan!.startOffset}';
          throw ArgumentError.value(
            markdownImage.source,
            'manifest',
            'is not a safe Markdown image source$location in entry '
                '"${entry.id}"',
          );
        }
        if (source is LocalImageSource) {
          requireLocalFile(source, entryId: entry.id, origin: 'Markdown');
        }
      }
    }
  }

  final BiblePediaDataset dataset;
  final BiblePediaManifest manifest;
  final BiblePediaResourceRoot resourceRoot;

  /// Resolves a declared local source to its logical URI and integrity record.
  BiblePediaResource resolveLocalImage(LocalImageSource source) {
    final file = manifest.fileByPath(source.portablePath);
    if (file == null) {
      throw ArgumentError.value(
        source.portablePath,
        'source',
        'is not declared by this artifact',
      );
    }
    return BiblePediaResource(
      file: file,
      uri: resourceRoot.resolveImage(source),
    );
  }
}

/// A resolved logical artifact resource.
final class BiblePediaResource {
  const BiblePediaResource({required this.file, required this.uri});

  final BiblePediaManifestFile file;
  final Uri uri;
}

/// Validates a normalized relative path usable on Windows, macOS, and POSIX.
String validateBiblePediaResourcePath(String value) {
  if (value.isEmpty ||
      value.startsWith('/') ||
      value.contains('\\') ||
      Uri.tryParse(value)?.hasScheme == true) {
    throw ArgumentError.value(
      value,
      'path',
      'must be a normalized relative POSIX path',
    );
  }
  final segments = value.split('/');
  if (segments.any(
    (segment) => segment.isEmpty || segment == '.' || segment == '..',
  )) {
    throw ArgumentError.value(
      value,
      'path',
      'must not contain empty or traversal segments',
    );
  }
  if (_containsEncodedTraversal(value)) {
    throw ArgumentError.value(
      value,
      'path',
      'must not contain encoded traversal path segments',
    );
  }
  for (final segment in segments) {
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

bool _containsEncodedTraversal(String value) {
  var candidate = value.replaceAll('\\', '/');
  final decoded = <String>{};
  while (decoded.add(candidate)) {
    if (candidate.split('/').any((part) => part == '.' || part == '..')) {
      return true;
    }
    try {
      final next = Uri.decodeComponent(candidate).replaceAll('\\', '/');
      if (next == candidate) return false;
      candidate = next;
    } on FormatException {
      return false;
    } on ArgumentError {
      return false;
    }
  }
  return false;
}

String? _validateSha256(String? value) {
  if (value != null && !RegExp(r'^[a-f0-9]{64}$').hasMatch(value)) {
    throw ArgumentError.value(
      value,
      'sha256',
      'must be a lowercase SHA-256 digest',
    );
  }
  return value;
}

int? _validateByteLength(int? value) {
  if (value != null && value < 0) {
    throw ArgumentError.value(value, 'byteLength', 'must not be negative');
  }
  return value;
}

final RegExp _windowsReservedName = RegExp(
  r'^(?:con|prn|aux|nul|com[1-9]|lpt[1-9])(?:\..*)?$',
  caseSensitive: false,
);

import 'dart:collection';
import 'dart:typed_data';

import 'package:crypto/crypto.dart' as crypto;

import 'bible_pedia_artifact.dart';
import 'encyclopedia_errors.dart';
import 'encyclopedia_image.dart';
import 'image_source.dart';

/// Platform adapter used by the core package to obtain logical resource bytes.
///
/// Implementations may read Flutter assets, files, or HTTPS responses. They
/// should stop a streaming transfer once [maximumBytes] is exceeded; the core
/// verifier enforces the limit again on the returned payload. Network adapters
/// must disable automatic redirects and reapply the HTTPS/no-credentials
/// policy to every redirect target before following it.
abstract interface class BiblePediaResourceByteLoader {
  Future<Uint8List> loadBytes(Uri uri, {required int maximumBytes});
}

/// Optional cache for payloads that have already passed integrity checks.
abstract interface class BiblePediaVerifiedByteCache {
  Future<Uint8List?> read(String key);

  Future<void> write(String key, Uint8List bytes);
}

/// A small in-memory verified-byte cache suitable for UI sessions.
///
/// Values are copied on both read and write so consumers cannot mutate cached
/// verified content. Eviction is least-recently-used.
final class BiblePediaMemoryVerifiedByteCache
    implements BiblePediaVerifiedByteCache {
  BiblePediaMemoryVerifiedByteCache({this.maximumEntries = 32}) {
    if (maximumEntries <= 0) {
      throw ArgumentError.value(
        maximumEntries,
        'maximumEntries',
        'must be greater than zero',
      );
    }
  }

  final int maximumEntries;
  final LinkedHashMap<String, Uint8List> _entries = LinkedHashMap();

  @override
  Future<Uint8List?> read(String key) async {
    final value = _entries.remove(key);
    if (value == null) return null;
    _entries[key] = value;
    return Uint8List.fromList(value);
  }

  @override
  Future<void> write(String key, Uint8List bytes) async {
    _entries.remove(key);
    _entries[key] = Uint8List.fromList(bytes);
    while (_entries.length > maximumEntries) {
      _entries.remove(_entries.keys.first);
    }
  }

  void clear() => _entries.clear();
}

/// Security and resource-use policy applied before bytes reach a UI decoder.
final class BiblePediaResourcePolicy {
  factory BiblePediaResourcePolicy({
    int maximumBytes = 5 * 1024 * 1024,
    Iterable<String>? allowedMimeTypes = defaultImageMimeTypes,
    bool requireKnownMimeType = true,
  }) {
    if (maximumBytes <= 0) {
      throw ArgumentError.value(
        maximumBytes,
        'maximumBytes',
        'must be greater than zero',
      );
    }
    final normalizedMimeTypes = allowedMimeTypes
        ?.map(_normalizeMimeType)
        .toSet();
    return BiblePediaResourcePolicy._(
      maximumBytes: maximumBytes,
      allowedMimeTypes: normalizedMimeTypes == null
          ? null
          : Set.unmodifiable(normalizedMimeTypes),
      requireKnownMimeType: requireKnownMimeType,
    );
  }

  const BiblePediaResourcePolicy._({
    required this.maximumBytes,
    required this.allowedMimeTypes,
    required this.requireKnownMimeType,
  });

  /// Conservative raster formats commonly supported by native UI decoders.
  static const Set<String> defaultImageMimeTypes = {
    'image/avif',
    'image/bmp',
    'image/gif',
    'image/jpeg',
    'image/png',
    'image/webp',
    'image/x-icon',
  };

  final int maximumBytes;

  /// Lowercase MIME types accepted by the consumer, or `null` for any type.
  final Set<String>? allowedMimeTypes;

  /// Whether a missing declared/inferable MIME type must be rejected.
  final bool requireKnownMimeType;

  /// Returns whether [uri] is an absolute HTTPS URL without user credentials.
  static bool isSafeHttpsUri(Uri uri) =>
      uri.isAbsolute &&
      uri.isScheme('https') &&
      uri.hasAuthority &&
      uri.host.isNotEmpty &&
      uri.userInfo.isEmpty;

  void validateRemoteUri(Uri uri) {
    if (!isSafeHttpsUri(uri)) {
      throw BiblePediaResourceException(
        code: BiblePediaErrorCode.resourcePolicy,
        message: 'remote resources must use HTTPS without credentials',
        uri: uri,
      );
    }
  }

  void validateMimeType(String? mimeType, {required Uri uri}) {
    if (mimeType == null) {
      if (requireKnownMimeType) {
        throw BiblePediaResourceException(
          code: BiblePediaErrorCode.resourcePolicy,
          message: 'resource MIME type is not declared or inferable',
          uri: uri,
        );
      }
      return;
    }
    late final String normalized;
    try {
      normalized = _normalizeMimeType(mimeType);
    } on ArgumentError catch (error) {
      throw BiblePediaResourceException(
        code: BiblePediaErrorCode.resourcePolicy,
        message: 'resource MIME type is invalid',
        uri: uri,
        cause: error,
      );
    }
    final allowed = allowedMimeTypes;
    if (allowed != null && !allowed.contains(normalized)) {
      throw BiblePediaResourceException(
        code: BiblePediaErrorCode.resourcePolicy,
        message: 'resource MIME type "$normalized" is not allowed',
        uri: uri,
      );
    }
  }
}

/// Verified loading for local, HTTPS, and inline data image sources.
extension BiblePediaVerifiedResourceLoading on BiblePediaArtifact {
  /// Loads an authored image using its declared MIME and digest metadata.
  Future<Uint8List> loadVerifiedImageBytes(
    EncyclopediaImage image, {
    BiblePediaResourceByteLoader? loader,
    BiblePediaResourcePolicy? policy,
    BiblePediaVerifiedByteCache? cache,
  }) => loadVerifiedBytes(
    image.imageSource,
    loader: loader,
    policy: policy,
    cache: cache,
    mimeType: image.mimeType,
    sha256: image.sha256,
  );

  /// Loads [source], applies transport policy and byte limits, then verifies
  /// all available manifest and authored SHA-256 integrity declarations.
  ///
  /// Local resources must be declared with integrity in [manifest]. Remote
  /// resources must be credential-free HTTPS URLs. Data URIs are decoded in
  /// core and never passed to [loader]. Cache entries are re-verified before
  /// use and cache writes happen only after successful verification.
  Future<Uint8List> loadVerifiedBytes(
    EncyclopediaImageSource source, {
    BiblePediaResourceByteLoader? loader,
    BiblePediaResourcePolicy? policy,
    BiblePediaVerifiedByteCache? cache,
    String? mimeType,
    String? sha256,
  }) async {
    final effectivePolicy = policy ?? BiblePediaResourcePolicy();
    late final Uri uri;
    BiblePediaManifestFile? manifestFile;
    Uint8List? inlineBytes;

    switch (source) {
      case LocalImageSource():
        final resource = _resolveVerifiedLocalResource(this, source);
        uri = resource.uri;
        manifestFile = resource.file;
        if (!manifestFile.hasIntegrity) {
          throw BiblePediaResourceException(
            code: BiblePediaErrorCode.resourceIntegrity,
            message:
                'artifact resource "${manifestFile.path}" does not declare '
                'integrity',
            uri: uri,
          );
        }
        if (manifestFile.byteLength! > effectivePolicy.maximumBytes) {
          throw _tooLarge(uri, manifestFile.byteLength!, effectivePolicy);
        }
      case RemoteImageSource():
        uri = source.uri;
      case DataImageSource():
        uri = Uri.parse(source.value);
        final declaredMimeType = mimeType;
        if (declaredMimeType != null &&
            declaredMimeType.trim().toLowerCase() !=
                source.mimeType.toLowerCase()) {
          throw BiblePediaResourceException(
            code: BiblePediaErrorCode.resourcePolicy,
            message:
                'declared MIME type "$declaredMimeType" conflicts with '
                'the data URI MIME type "${source.mimeType}"',
            uri: uri,
          );
        }
        mimeType = source.mimeType;
        final minimumBytes = _minimumDecodedDataBytes(
          source.value,
          isBase64: source.data.isBase64,
        );
        if (minimumBytes > effectivePolicy.maximumBytes) {
          throw _tooLarge(uri, minimumBytes, effectivePolicy);
        }
        try {
          inlineBytes = Uint8List.fromList(source.data.contentAsBytes());
        } on FormatException catch (error) {
          throw BiblePediaResourceException(
            code: BiblePediaErrorCode.resourceIntegrity,
            message: 'inline data resource could not be decoded',
            uri: uri,
            cause: error,
          );
        }
    }

    // A logical local resource may resolve through a network-backed root.
    // Apply transport policy to the final URI, not only to an authored remote
    // source, so an HTTP resource root cannot bypass the HTTPS boundary.
    if (uri.isScheme('http') || uri.isScheme('https')) {
      effectivePolicy.validateRemoteUri(uri);
    }

    mimeType ??= _inferMimeType(uri.path);
    effectivePolicy.validateMimeType(mimeType, uri: uri);

    final expectedDigest =
        manifestFile?.sha256 ??
        sha256?.toLowerCase() ??
        (inlineBytes == null
            ? null
            : crypto.sha256.convert(inlineBytes).toString());
    final cacheKey = source is DataImageSource
        ? 'data:sha256=$expectedDigest'
        : '$uri#sha256=${expectedDigest ?? '-'}';
    final useCache = cache != null && expectedDigest != null;
    if (useCache) {
      Uint8List? cached;
      try {
        cached = await cache.read(cacheKey);
      } catch (_) {
        // Caching is an optimization and must not make a valid source fail.
      }
      if (cached != null) {
        _verifyLoadedBytes(
          cached,
          uri: uri,
          policy: effectivePolicy,
          manifestFile: manifestFile,
          sha256: sha256,
        );
        _verifyDigest(cached, expectedDigest, uri);
        return Uint8List.fromList(cached);
      }
    }

    final Uint8List bytes;
    if (inlineBytes != null) {
      bytes = inlineBytes;
    } else {
      if (loader == null) {
        throw BiblePediaResourceException(
          code: BiblePediaErrorCode.resourcePolicy,
          message: 'a platform byte loader is required for "$uri"',
          uri: uri,
        );
      }
      try {
        bytes = await loader.loadBytes(
          uri,
          maximumBytes: effectivePolicy.maximumBytes,
        );
      } on BiblePediaResourceException {
        rethrow;
      } catch (error) {
        throw BiblePediaResourceException(
          code: BiblePediaErrorCode.resourceIo,
          message: 'resource transport failed for "$uri"',
          uri: uri,
          cause: error,
          isRetryable: true,
        );
      }
    }

    _verifyLoadedBytes(
      bytes,
      uri: uri,
      policy: effectivePolicy,
      manifestFile: manifestFile,
      sha256: sha256,
    );
    final result = Uint8List.fromList(bytes);
    if (useCache) {
      try {
        await cache.write(cacheKey, result);
      } catch (_) {
        // A verified result remains usable when an optional cache is full or
        // unavailable.
      }
    }
    return result;
  }
}

void _verifyDigest(Uint8List bytes, String expected, Uri uri) {
  if (crypto.sha256.convert(bytes).toString() != expected) {
    throw BiblePediaResourceException(
      code: BiblePediaErrorCode.resourceIntegrity,
      message: '${_resourceLabel(uri)} failed cached SHA-256 verification',
      uri: uri,
    );
  }
}

BiblePediaResource _resolveVerifiedLocalResource(
  BiblePediaArtifact artifact,
  LocalImageSource source,
) {
  try {
    return artifact.resolveLocalImage(source);
  } on ArgumentError catch (error) {
    throw BiblePediaResourceException(
      code: BiblePediaErrorCode.resourceNotFound,
      message: 'resource "${source.portablePath}" is not declared',
      cause: error,
    );
  }
}

void _verifyLoadedBytes(
  Uint8List bytes, {
  required Uri uri,
  required BiblePediaResourcePolicy policy,
  required BiblePediaManifestFile? manifestFile,
  required String? sha256,
}) {
  if (bytes.length > policy.maximumBytes) {
    throw _tooLarge(uri, bytes.length, policy);
  }
  if (manifestFile != null) {
    try {
      manifestFile.verifyBytes(bytes);
    } on FormatException catch (error) {
      throw BiblePediaResourceException(
        code: BiblePediaErrorCode.resourceIntegrity,
        message: error.message,
        uri: uri,
        cause: error,
      );
    }
  }
  if (sha256 != null) {
    final actual = crypto.sha256.convert(bytes).toString();
    if (actual != sha256.toLowerCase()) {
      throw BiblePediaResourceException(
        code: BiblePediaErrorCode.resourceIntegrity,
        message:
            '${_resourceLabel(uri)} failed its authored SHA-256 '
            'verification',
        uri: uri,
      );
    }
  }
}

BiblePediaResourceException _tooLarge(
  Uri uri,
  int actualBytes,
  BiblePediaResourcePolicy policy,
) => BiblePediaResourceException(
  code: BiblePediaErrorCode.resourceTooLarge,
  message:
      '${_resourceLabel(uri)} has $actualBytes bytes; maximum is '
      '${policy.maximumBytes}',
  uri: uri,
);

String _resourceLabel(Uri uri) =>
    uri.isScheme('data') ? 'inline data resource' : 'resource "$uri"';

String _normalizeMimeType(String value) {
  final normalized = value.trim().toLowerCase();
  if (!RegExp(
    r'^[a-z0-9][a-z0-9!#$&^_.+-]*/[a-z0-9][a-z0-9!#$&^_.+-]*$',
  ).hasMatch(normalized)) {
    throw ArgumentError.value(value, 'mimeType', 'must be a valid MIME type');
  }
  return normalized;
}

String? _inferMimeType(String path) {
  final lower = path.toLowerCase();
  if (lower.endsWith('.avif')) return 'image/avif';
  if (lower.endsWith('.bmp')) return 'image/bmp';
  if (lower.endsWith('.gif')) return 'image/gif';
  if (lower.endsWith('.jpg') || lower.endsWith('.jpeg')) return 'image/jpeg';
  if (lower.endsWith('.png')) return 'image/png';
  if (lower.endsWith('.webp')) return 'image/webp';
  if (lower.endsWith('.ico')) return 'image/x-icon';
  return null;
}

int _minimumDecodedDataBytes(String source, {required bool isBase64}) {
  final separator = source.indexOf(',');
  if (separator < 0) return 0;
  var decodedUnits = 0;
  for (var index = separator + 1; index < source.length; index++) {
    if (source.codeUnitAt(index) == 0x25 && index + 2 < source.length) {
      index += 2;
    }
    decodedUnits++;
  }
  if (!isBase64) return decodedUnits;
  return ((decodedUnits ~/ 4) * 3 - 2).clamp(0, decodedUnits);
}

import 'dart:convert';
import 'dart:typed_data';

import 'bible_pedia_artifact.dart';
import 'bible_pedia_bundle_codec.dart';
import 'encyclopedia_errors.dart';
import 'model_support.dart';

/// Optional executor for moving artifact decoding to a platform isolate.
///
/// Flutter consumers can adapt `compute` and VM consumers can adapt
/// `Isolate.run` without making this platform-neutral library import
/// `dart:isolate`. The delegate must perform the same operation as
/// [BiblePediaArtifactCodec.decode].
typedef BiblePediaArtifactDecodeDelegate =
    Future<BiblePediaArtifact> Function({
      required Uint8List manifestBytes,
      required Uint8List bundleBytes,
      required BiblePediaResourceRoot resourceRoot,
    });

/// Decodes and verifies the two-file Bible Pedia runtime artifact contract.
///
/// Transport layers only need to obtain the manifest and bundle bytes. This
/// codec applies strict UTF-8/JSON decoding, schema validation, manifest
/// integrity verification, bundle decoding, and metadata consistency checks
/// identically on Flutter, the Dart VM, and the web.
final class BiblePediaArtifactCodec {
  const BiblePediaArtifactCodec({
    this.bundleCodec = const BiblePediaBundleCodec(),
  });

  static const String bundlePath = 'encyclopedia.bundle.json';

  final BiblePediaBundleCodec bundleCodec;

  /// Decodes a complete artifact from already loaded bytes.
  ///
  /// All content/schema failures implement [EncyclopediaLoadException]. I/O
  /// remains the responsibility of the transport that obtains these bytes.
  BiblePediaArtifact decode({
    required Uint8List manifestBytes,
    required Uint8List bundleBytes,
    required BiblePediaResourceRoot resourceRoot,
  }) {
    try {
      final manifestJson = _decodeManifest(manifestBytes);
      final schemaVersion = readRequiredInt(manifestJson, 'schemaVersion');
      if (schemaVersion != BiblePediaManifest.currentSchemaVersion) {
        throw UnsupportedEncyclopediaSchemaException(
          artifact: 'artifact manifest',
          actualVersion: schemaVersion,
          supportedVersion: BiblePediaManifest.currentSchemaVersion,
        );
      }

      final manifest = BiblePediaManifest.fromJson(manifestJson);
      for (final file in manifest.files) {
        if (!file.hasIntegrity) {
          throw FormatException(
            'artifact manifest file "${file.path}" must declare SHA-256 and '
            'byte-length integrity',
          );
        }
      }
      manifest.verifyPayload(bundlePath, bundleBytes);
      final dataset = bundleCodec.decodeUtf8(bundleBytes);
      return BiblePediaArtifact(
        dataset: dataset,
        manifest: manifest,
        resourceRoot: resourceRoot,
      );
    } on EncyclopediaLoadException {
      rethrow;
    } on FormatException catch (error) {
      throw InvalidEncyclopediaContentException(
        'invalid Bible Pedia runtime artifact: ${error.message}',
        artifact: 'runtime artifact',
        cause: error,
      );
    } on ArgumentError catch (error) {
      throw InvalidEncyclopediaContentException(
        'invalid Bible Pedia runtime artifact: ${error.message}',
        artifact: 'runtime artifact',
        cause: error,
      );
    }
  }

  /// Asynchronous decoding with an optional platform-provided isolate bridge.
  ///
  /// Without [delegate], decoding starts in a future on the current isolate.
  /// Supplying a delegate lets a platform move CPU-heavy UTF-8, JSON, hash,
  /// and index construction work off its UI isolate.
  Future<BiblePediaArtifact> decodeAsync({
    required Uint8List manifestBytes,
    required Uint8List bundleBytes,
    required BiblePediaResourceRoot resourceRoot,
    BiblePediaArtifactDecodeDelegate? delegate,
  }) {
    if (delegate != null) {
      return delegate(
        manifestBytes: manifestBytes,
        bundleBytes: bundleBytes,
        resourceRoot: resourceRoot,
      );
    }
    return Future.sync(
      () => decode(
        manifestBytes: manifestBytes,
        bundleBytes: bundleBytes,
        resourceRoot: resourceRoot,
      ),
    );
  }

  Map<String, Object?> _decodeManifest(Uint8List bytes) {
    final String source;
    try {
      source = utf8.decode(bytes, allowMalformed: false);
    } on FormatException catch (error) {
      throw InvalidEncyclopediaContentException(
        'artifact manifest must be valid UTF-8: ${error.message}',
        artifact: 'artifact manifest',
        cause: error,
      );
    }

    final Object? value;
    try {
      value = jsonDecode(source);
    } on FormatException catch (error) {
      throw InvalidEncyclopediaContentException(
        'invalid artifact manifest JSON: ${error.message}',
        artifact: 'artifact manifest',
        cause: error,
      );
    }
    try {
      return requireJsonObject(value, 'artifact manifest');
    } on FormatException catch (error) {
      throw InvalidEncyclopediaContentException(
        error.message,
        artifact: 'artifact manifest',
        cause: error,
      );
    }
  }
}

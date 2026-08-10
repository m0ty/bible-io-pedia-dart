import 'dart:convert';

import 'bible_pedia_dataset.dart';
import 'bundle_metadata.dart';
import 'category_descriptor.dart';
import 'editorial_coverage.dart';
import 'encyclopedia_bundle.dart';
import 'encyclopedia_entry.dart';
import 'encyclopedia_errors.dart';
import 'model_support.dart';
import 'relationship_kind_descriptor.dart';

/// Encodes and decodes the consolidated Bible Pedia bundle JSON contract.
///
/// Keeping serialization here lets [BiblePediaDataset] remain focused on
/// runtime queries and lets alternate artifact transports reuse one codec.
final class BiblePediaBundleCodec {
  const BiblePediaBundleCodec();

  /// Encodes [dataset] into the parsed JSON representation.
  Map<String, Object?> encode(BiblePediaDataset dataset) => {
    'schemaVersion': dataset.schemaVersion,
    'datasetId': dataset.datasetId,
    'languageCode': dataset.languageCode,
    'contentVersion': dataset.contentVersion,
    'coverage': dataset.coverage.toJson(),
    'categories': [
      for (final category in dataset.categories) category.toJson(),
    ],
    if (dataset.relationshipKinds.isNotEmpty)
      'relationshipKinds': [
        for (final descriptor in dataset.relationshipKinds) descriptor.toJson(),
      ],
    'provenance': dataset.provenance.toJson(),
    'rights': dataset.rights.toJson(),
    'entries': [for (final entry in dataset.entries) entry.toJson()],
  };

  /// Decodes an already parsed JSON object.
  BibleEncyclopediaBundle decode(Map<String, Object?> json) {
    try {
      final schemaVersion = readRequiredInt(json, 'schemaVersion');
      if (schemaVersion != BibleEncyclopediaBundle.currentSchemaVersion) {
        throw UnsupportedEncyclopediaSchemaException(
          artifact: 'bundle',
          actualVersion: schemaVersion,
          supportedVersion: BibleEncyclopediaBundle.currentSchemaVersion,
        );
      }

      return BibleEncyclopediaBundle(
        schemaVersion: schemaVersion,
        datasetId: json.containsKey('datasetId')
            ? readRequiredString(json, 'datasetId')
            : BibleEncyclopediaBundle.defaultDatasetId,
        languageCode: readRequiredString(json, 'languageCode'),
        contentVersion: readRequiredString(json, 'contentVersion'),
        entries: readObjectList(json, 'entries', EncyclopediaEntry.fromJson),
        coverage: json.containsKey('coverage')
            ? EditorialCoverage.fromJson(readRequiredObject(json, 'coverage'))
            : EditorialCoverage(),
        categories: json.containsKey('categories')
            ? readObjectList(json, 'categories', CategoryDescriptor.fromJson)
            : null,
        relationshipKinds: json.containsKey('relationshipKinds')
            ? readObjectList(
                json,
                'relationshipKinds',
                RelationshipKindDescriptor.fromJson,
              )
            : null,
        provenance: json.containsKey('provenance')
            ? BundleProvenance.fromJson(readRequiredObject(json, 'provenance'))
            : BundleProvenance.unspecified(),
        rights: json.containsKey('rights')
            ? ContentRights.fromJson(readRequiredObject(json, 'rights'))
            : ContentRights.unspecified(),
      );
    } on EncyclopediaLoadException {
      rethrow;
    } on FormatException catch (error) {
      throw InvalidEncyclopediaContentException(
        'invalid encyclopedia bundle: ${error.message}',
        artifact: 'bundle',
        cause: error,
      );
    } on ArgumentError catch (error) {
      throw InvalidEncyclopediaContentException(
        'invalid encyclopedia bundle: ${error.message}',
        artifact: 'bundle',
        cause: error,
      );
    }
  }

  /// Decodes any JSON value, requiring the bundle root to be an object.
  BibleEncyclopediaBundle decodeValue(Object? value) {
    try {
      return decode(requireJsonObject(value, 'encyclopedia bundle'));
    } on EncyclopediaLoadException {
      rethrow;
    } on FormatException catch (error) {
      throw InvalidEncyclopediaContentException(
        error.message,
        artifact: 'bundle',
        cause: error,
      );
    }
  }

  /// Encodes [dataset] as deterministic JSON for a fixed entry order.
  String encodeString(BiblePediaDataset dataset, {bool prettyPrint = false}) {
    final encoder = prettyPrint
        ? const JsonEncoder.withIndent('  ')
        : const JsonEncoder();
    return encoder.convert(encode(dataset));
  }

  /// Decodes a complete bundle from a JSON string.
  BibleEncyclopediaBundle decodeString(String source) {
    final Object? decoded;
    try {
      decoded = jsonDecode(source);
    } on FormatException catch (error) {
      throw InvalidEncyclopediaContentException(
        'invalid encyclopedia bundle JSON: ${error.message}',
        artifact: 'bundle',
        cause: error,
      );
    }
    return decodeValue(decoded);
  }

  /// Encodes [dataset] as UTF-8 JSON bytes.
  List<int> encodeUtf8(BiblePediaDataset dataset, {bool prettyPrint = false}) =>
      List<int>.unmodifiable(
        utf8.encode(encodeString(dataset, prettyPrint: prettyPrint)),
      );

  /// Decodes a complete bundle from strict UTF-8 bytes.
  BibleEncyclopediaBundle decodeUtf8(List<int> bytes) {
    final String source;
    try {
      source = utf8.decode(bytes);
    } on FormatException catch (error) {
      throw InvalidEncyclopediaContentException(
        'encyclopedia bundle must be valid UTF-8: ${error.message}',
        artifact: 'bundle',
        cause: error,
      );
    }
    return decodeString(source);
  }
}

import 'dart:convert';

import 'bible_encyclopedia.dart';
import 'encyclopedia_entry.dart';
import 'model_support.dart';

/// A self-contained, platform-neutral encyclopedia data bundle.
///
/// Unlike the manifest repository, a bundle needs only one JSON payload and
/// does not rely on `dart:io`. This makes it suitable for Flutter assets, web
/// responses, isolates, and in-memory tests.
final class BibleEncyclopediaBundle {
  factory BibleEncyclopediaBundle({
    int schemaVersion = currentSchemaVersion,
    required String languageCode,
    required String contentVersion,
    required Iterable<EncyclopediaEntry> entries,
  }) {
    if (schemaVersion != currentSchemaVersion) {
      throw ArgumentError.value(
        schemaVersion,
        'schemaVersion',
        'only bundle schema version $currentSchemaVersion is supported',
      );
    }

    final encyclopedia = BibleEncyclopedia(entries);
    _validateRelatedEntries(encyclopedia);
    return BibleEncyclopediaBundle._(
      schemaVersion: schemaVersion,
      languageCode: _normalizeLanguageCode(languageCode),
      contentVersion: _validateContentVersion(contentVersion),
      encyclopedia: encyclopedia,
    );
  }

  const BibleEncyclopediaBundle._({
    required this.schemaVersion,
    required this.languageCode,
    required this.contentVersion,
    required this.encyclopedia,
  });

  /// Decodes an already parsed JSON object.
  factory BibleEncyclopediaBundle.fromJson(Map<String, Object?> json) {
    final schemaVersion = readRequiredInt(json, 'schemaVersion');
    if (schemaVersion != currentSchemaVersion) {
      throw FormatException(
        'unsupported bundle "schemaVersion" $schemaVersion; '
        'expected $currentSchemaVersion',
      );
    }

    try {
      return BibleEncyclopediaBundle(
        schemaVersion: schemaVersion,
        languageCode: readRequiredString(json, 'languageCode'),
        contentVersion: readRequiredString(json, 'contentVersion'),
        entries: readObjectList(json, 'entries', EncyclopediaEntry.fromJson),
      );
    } on ArgumentError catch (error) {
      throw FormatException('invalid encyclopedia bundle: ${error.message}');
    }
  }

  /// Decodes any JSON value, requiring the bundle root to be an object.
  factory BibleEncyclopediaBundle.fromDecodedJson(Object? value) =>
      BibleEncyclopediaBundle.fromJson(
        requireJsonObject(value, 'encyclopedia bundle'),
      );

  /// Decodes a complete bundle from a JSON string.
  factory BibleEncyclopediaBundle.fromJsonString(String source) {
    final Object? decoded;
    try {
      decoded = jsonDecode(source);
    } on FormatException catch (error) {
      throw FormatException(
        'invalid encyclopedia bundle JSON: ${error.message}',
      );
    }
    return BibleEncyclopediaBundle.fromDecodedJson(decoded);
  }

  /// Decodes a complete bundle from strict UTF-8 bytes.
  factory BibleEncyclopediaBundle.fromUtf8Bytes(List<int> bytes) {
    final String source;
    try {
      source = utf8.decode(bytes);
    } on FormatException catch (error) {
      throw FormatException(
        'encyclopedia bundle must be valid UTF-8: ${error.message}',
      );
    }
    return BibleEncyclopediaBundle.fromJsonString(source);
  }

  /// Current version of the consolidated bundle JSON contract.
  static const int currentSchemaVersion = 1;

  /// Default content revision used by the Obsidian importer.
  static const String defaultContentVersion = '1.0.0';

  final int schemaVersion;

  /// Lowercase BCP-47-style content language, or `und` when unspecified.
  final String languageCode;

  /// Stable, caller-controlled revision identifier for the bundled content.
  final String contentVersion;

  /// The validated encyclopedia represented by this bundle.
  final BibleEncyclopedia encyclopedia;

  List<EncyclopediaEntry> get entries => encyclopedia.entries;

  int get length => encyclopedia.length;

  Map<String, Object?> toJson() => {
    'schemaVersion': schemaVersion,
    'languageCode': languageCode,
    'contentVersion': contentVersion,
    'entries': [for (final entry in entries) entry.toJson()],
  };

  /// Encodes the bundle as deterministic JSON for a fixed entry order.
  String toJsonString({bool prettyPrint = false}) {
    final encoder = prettyPrint
        ? const JsonEncoder.withIndent('  ')
        : const JsonEncoder();
    return encoder.convert(toJson());
  }

  /// Encodes the bundle as UTF-8 JSON bytes.
  List<int> toUtf8Bytes({bool prettyPrint = false}) => List<int>.unmodifiable(
    utf8.encode(toJsonString(prettyPrint: prettyPrint)),
  );

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is BibleEncyclopediaBundle &&
          schemaVersion == other.schemaVersion &&
          languageCode == other.languageCode &&
          contentVersion == other.contentVersion &&
          encyclopedia == other.encyclopedia;

  @override
  int get hashCode =>
      Object.hash(schemaVersion, languageCode, contentVersion, encyclopedia);
}

void _validateRelatedEntries(BibleEncyclopedia encyclopedia) {
  for (final entry in encyclopedia.entries) {
    for (var index = 0; index < entry.relatedEntries.length; index++) {
      final targetId = entry.relatedEntries[index].entryId;
      if (targetId != null && encyclopedia.entryById(targetId) == null) {
        throw ArgumentError.value(
          targetId,
          'entries',
          'entry "${entry.id}" relatedEntries[$index] points to unknown '
              'entry ID "$targetId"',
        );
      }
    }
  }
}

String _normalizeLanguageCode(String value) {
  final normalized = value.trim().toLowerCase();
  if (!_languageCodePattern.hasMatch(normalized)) {
    throw ArgumentError.value(
      value,
      'languageCode',
      'must be a BCP-47-style language code such as "en", "he", '
          '"en-us", or "und"',
    );
  }
  return normalized;
}

String _validateContentVersion(String value) {
  if (value != value.trim() || !_contentVersionPattern.hasMatch(value)) {
    throw ArgumentError.value(
      value,
      'contentVersion',
      'must be a non-blank version identifier containing only letters, '
          'numbers, dots, underscores, plus signs, and hyphens',
    );
  }
  return value;
}

final RegExp _languageCodePattern = RegExp(
  r'^(?:[a-z]{2,3}|und)(?:-[a-z0-9]{2,8})*$',
);
final RegExp _contentVersionPattern = RegExp(
  r'^[A-Za-z0-9]+(?:[._+-][A-Za-z0-9]+)*$',
);

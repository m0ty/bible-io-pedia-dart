import 'bible_citation.dart';
import 'encyclopedia_image.dart';
import 'encyclopedia_errors.dart';
import 'entry_link.dart';
import 'entry_type.dart';
import 'markdown.dart';
import 'markdown_document.dart';
import 'model_support.dart';
import 'pedia_entry_id.dart';

/// One versioned encyclopedia page and all of its structured metadata.
final class EncyclopediaEntry {
  EncyclopediaEntry({
    this.schemaVersion = currentSchemaVersion,
    required String id,
    Iterable<String> legacyIds = const [],
    required String title,
    required this.type,
    String? categoryId,
    required this.descriptionMarkdown,
    Iterable<String> aliases = const [],
    Iterable<EncyclopediaImage> images = const [],
    Iterable<BibleCitation> bibleReferences = const [],
    Iterable<EntryLink> relatedEntries = const [],
    Iterable<String> tags = const [],
    required String sourcePath,
  }) : document = BiblePediaMarkdown.parse(descriptionMarkdown),
       pediaId = _requireEntryId(id, 'id'),
       legacyIds = _immutableLegacyIds(id, legacyIds),
       title = requireNonBlankArgument(title, 'title'),
       pediaCategoryId = _requireCategoryId(
         categoryId ?? type.name,
         'categoryId',
       ),
       aliases = immutableNonBlankStrings(aliases, 'aliases'),
       images = immutableList(images),
       bibleReferences = immutableList(bibleReferences),
       relatedEntries = immutableList(relatedEntries),
       tags = immutableNonBlankStrings(tags, 'tags'),
       sourcePath = requireNonBlankArgument(sourcePath, 'sourcePath') {
    if (schemaVersion != currentSchemaVersion) {
      throw ArgumentError.value(
        schemaVersion,
        'schemaVersion',
        'only schema version $currentSchemaVersion is supported',
      );
    }
  }

  factory EncyclopediaEntry.fromJson(Map<String, Object?> json) {
    final schemaVersion = readRequiredInt(json, 'schemaVersion');
    if (schemaVersion != currentSchemaVersion) {
      throw UnsupportedEncyclopediaSchemaException(
        artifact: 'entry',
        actualVersion: schemaVersion,
        supportedVersion: currentSchemaVersion,
      );
    }

    try {
      return EncyclopediaEntry(
        schemaVersion: schemaVersion,
        id: readRequiredString(json, 'id'),
        legacyIds: json.containsKey('legacyIds')
            ? readStringList(json, 'legacyIds')
            : const [],
        title: readRequiredString(json, 'title'),
        type: EntryType.fromJson(json['type']),
        categoryId: json.containsKey('categoryId')
            ? readRequiredString(json, 'categoryId')
            : null,
        descriptionMarkdown: readRequiredString(
          json,
          'descriptionMarkdown',
          allowEmpty: true,
        ),
        aliases: readStringList(json, 'aliases'),
        images: readObjectList(json, 'images', EncyclopediaImage.fromJson),
        bibleReferences: readObjectList(
          json,
          'bibleReferences',
          BibleCitation.fromJson,
        ),
        relatedEntries: readObjectList(
          json,
          'relatedEntries',
          EntryLink.fromJson,
        ),
        tags: readStringList(json, 'tags'),
        sourcePath: readRequiredString(json, 'sourcePath'),
      );
    } on ArgumentError catch (error) {
      throw FormatException('invalid encyclopedia entry: ${error.message}');
    }
  }

  static const int currentSchemaVersion = 1;

  final int schemaVersion;
  final PediaEntryId pediaId;

  /// The canonical stable ID, retained as a string for API compatibility.
  String get id => pediaId.value;

  /// Previous canonical IDs that should continue resolving to this entry.
  final List<String> legacyIds;

  final String title;
  final EntryType type;
  final PediaCategoryId pediaCategoryId;

  /// The stable editorial category slug for data-driven presentation.
  String get categoryId => pediaCategoryId.value;

  final String descriptionMarkdown;

  /// The immutable description document compiled once with this entry.
  ///
  /// Search, linting, media discovery, and UI rendering should consume this
  /// instance instead of parsing [descriptionMarkdown] independently.
  final BiblePediaDocument document;
  final List<String> aliases;
  final List<EncyclopediaImage> images;
  final List<BibleCitation> bibleReferences;
  final List<EntryLink> relatedEntries;
  final List<String> tags;
  final String sourcePath;

  Map<String, Object?> toJson() => {
    'schemaVersion': schemaVersion,
    'id': id,
    'legacyIds': List<String>.of(legacyIds),
    'title': title,
    'type': type.toJson(),
    'categoryId': categoryId,
    'descriptionMarkdown': descriptionMarkdown,
    'aliases': List<String>.of(aliases),
    'images': [for (final image in images) image.toJson()],
    'bibleReferences': [
      for (final reference in bibleReferences) reference.toJson(),
    ],
    'relatedEntries': [
      for (final relatedEntry in relatedEntries) relatedEntry.toJson(),
    ],
    'tags': List<String>.of(tags),
    'sourcePath': sourcePath,
  };

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is EncyclopediaEntry &&
          schemaVersion == other.schemaVersion &&
          id == other.id &&
          listValuesEqual(legacyIds, other.legacyIds) &&
          title == other.title &&
          type == other.type &&
          categoryId == other.categoryId &&
          descriptionMarkdown == other.descriptionMarkdown &&
          listValuesEqual(aliases, other.aliases) &&
          listValuesEqual(images, other.images) &&
          listValuesEqual(bibleReferences, other.bibleReferences) &&
          listValuesEqual(relatedEntries, other.relatedEntries) &&
          listValuesEqual(tags, other.tags) &&
          sourcePath == other.sourcePath;

  @override
  int get hashCode => Object.hash(
    schemaVersion,
    id,
    Object.hashAll(legacyIds),
    title,
    type,
    categoryId,
    descriptionMarkdown,
    Object.hashAll(aliases),
    Object.hashAll(images),
    Object.hashAll(bibleReferences),
    Object.hashAll(relatedEntries),
    Object.hashAll(tags),
    sourcePath,
  );
}

PediaEntryId _requireEntryId(String value, String argumentName) {
  if (!PediaEntryId.isValid(value)) {
    throw ArgumentError.value(
      value,
      argumentName,
      PediaEntryId.grammarDescription,
    );
  }
  return PediaEntryId(value);
}

PediaCategoryId _requireCategoryId(String value, String argumentName) {
  if (!PediaCategoryId.isValid(value)) {
    throw ArgumentError.value(
      value,
      argumentName,
      PediaCategoryId.grammarDescription,
    );
  }
  return PediaCategoryId(value);
}

List<String> _immutableLegacyIds(String canonicalId, Iterable<String> values) {
  final result = List<String>.of(values);
  final seen = <String>{canonicalId};
  for (var index = 0; index < result.length; index++) {
    final value = result[index];
    if (!PediaEntryId.isValidLegacy(value)) {
      throw ArgumentError.value(
        value,
        'legacyIds[$index]',
        PediaEntryId.legacyGrammarDescription,
      );
    }
    if (!seen.add(value)) {
      throw ArgumentError.value(
        value,
        'legacyIds[$index]',
        value == canonicalId
            ? 'must differ from the canonical entry ID'
            : 'must not contain duplicate IDs',
      );
    }
  }
  return List<String>.unmodifiable(result);
}

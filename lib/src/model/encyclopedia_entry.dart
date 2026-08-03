import 'bible_citation.dart';
import 'encyclopedia_image.dart';
import 'entry_link.dart';
import 'entry_type.dart';
import 'model_support.dart';

/// One versioned encyclopedia page and all of its structured metadata.
final class EncyclopediaEntry {
  EncyclopediaEntry({
    this.schemaVersion = currentSchemaVersion,
    required String id,
    required String title,
    required this.type,
    required this.descriptionMarkdown,
    Iterable<String> aliases = const [],
    Iterable<EncyclopediaImage> images = const [],
    Iterable<BibleCitation> bibleReferences = const [],
    Iterable<EntryLink> relatedEntries = const [],
    Iterable<String> tags = const [],
    required String sourcePath,
  }) : id = requireNonBlankArgument(id, 'id'),
       title = requireNonBlankArgument(title, 'title'),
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
      throw FormatException(
        'unsupported "schemaVersion" $schemaVersion; '
        'expected $currentSchemaVersion',
      );
    }

    return EncyclopediaEntry(
      schemaVersion: schemaVersion,
      id: readRequiredString(json, 'id'),
      title: readRequiredString(json, 'title'),
      type: EntryType.fromJson(json['type']),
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
  }

  static const int currentSchemaVersion = 1;

  final int schemaVersion;
  final String id;
  final String title;
  final EntryType type;
  final String descriptionMarkdown;
  final List<String> aliases;
  final List<EncyclopediaImage> images;
  final List<BibleCitation> bibleReferences;
  final List<EntryLink> relatedEntries;
  final List<String> tags;
  final String sourcePath;

  Map<String, Object?> toJson() => {
    'schemaVersion': schemaVersion,
    'id': id,
    'title': title,
    'type': type.toJson(),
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
          title == other.title &&
          type == other.type &&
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
    title,
    type,
    descriptionMarkdown,
    Object.hashAll(aliases),
    Object.hashAll(images),
    Object.hashAll(bibleReferences),
    Object.hashAll(relatedEntries),
    Object.hashAll(tags),
    sourcePath,
  );
}

import 'package:bible_io_references/bible_io_references.dart';

import 'bible_encyclopedia.dart';
import 'bible_pedia_dataset.dart';
import 'bible_pedia_bundle_codec.dart';
import 'bundle_metadata.dart';
import 'category_descriptor.dart';
import 'chapter_entry_results.dart';
import 'editorial_coverage.dart';
import 'encyclopedia_entry.dart';
import 'encyclopedia_query.dart';
import 'entry_filter.dart';
import 'entry_relationship.dart';
import 'entry_resolution.dart';
import 'entry_type.dart';
import 'model_support.dart';
import 'passage_entry_results.dart';
import 'relationship_kind_descriptor.dart';
import 'search_result.dart';

/// A self-contained, platform-neutral encyclopedia data bundle.
///
/// Unlike the manifest repository, a bundle needs only one JSON payload and
/// does not rely on `dart:io`. This makes it suitable for Flutter assets, web
/// responses, isolates, and in-memory tests.
final class BibleEncyclopediaBundle implements BiblePediaDataset {
  factory BibleEncyclopediaBundle({
    int schemaVersion = currentSchemaVersion,
    String datasetId = defaultDatasetId,
    required String languageCode,
    required String contentVersion,
    required Iterable<EncyclopediaEntry> entries,
    EditorialCoverage? coverage,
    Iterable<CategoryDescriptor>? categories,
    Iterable<RelationshipKindDescriptor>? relationshipKinds,
    BundleProvenance? provenance,
    ContentRights? rights,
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
    final copiedCategories = immutableList(
      categories ?? _defaultCategoriesFor(encyclopedia),
    );
    final categoriesById = _validateCategories(copiedCategories, encyclopedia);
    final copiedRelationshipKinds = immutableList(
      relationshipKinds ?? const <RelationshipKindDescriptor>[],
    );
    final relationshipKindsById = _validateRelationshipKinds(
      copiedRelationshipKinds,
      encyclopedia,
      requireDeclaredKinds: relationshipKinds != null,
    );
    return BibleEncyclopediaBundle._(
      schemaVersion: schemaVersion,
      datasetId: _validateDatasetId(datasetId),
      languageCode: _normalizeLanguageCode(languageCode),
      contentVersion: _validateContentVersion(contentVersion),
      encyclopedia: encyclopedia,
      coverage: coverage ?? EditorialCoverage(),
      categories: copiedCategories,
      categoriesById: categoriesById,
      relationshipKinds: copiedRelationshipKinds,
      relationshipKindsById: relationshipKindsById,
      provenance: provenance ?? BundleProvenance.unspecified(),
      rights: rights ?? ContentRights.unspecified(),
    );
  }

  const BibleEncyclopediaBundle._({
    required this.schemaVersion,
    required this.datasetId,
    required this.languageCode,
    required this.contentVersion,
    required BibleEncyclopedia encyclopedia,
    required this.coverage,
    required this.categories,
    required Map<String, CategoryDescriptor> categoriesById,
    required this.relationshipKinds,
    required Map<String, RelationshipKindDescriptor> relationshipKindsById,
    required this.provenance,
    required this.rights,
  }) : _encyclopedia = encyclopedia,
       _categoriesById = categoriesById,
       _relationshipKindsById = relationshipKindsById;

  /// Migration bridge. Prefer [BiblePediaBundleCodec.decode].
  @Deprecated('Use BiblePediaBundleCodec.decode')
  factory BibleEncyclopediaBundle.fromJson(Map<String, Object?> json) =>
      const BiblePediaBundleCodec().decode(json);

  /// Migration bridge. Prefer [BiblePediaBundleCodec.decodeValue].
  @Deprecated('Use BiblePediaBundleCodec.decodeValue')
  factory BibleEncyclopediaBundle.fromDecodedJson(Object? value) =>
      const BiblePediaBundleCodec().decodeValue(value);

  /// Migration bridge. Prefer [BiblePediaBundleCodec.decodeString].
  @Deprecated('Use BiblePediaBundleCodec.decodeString')
  factory BibleEncyclopediaBundle.fromJsonString(String source) =>
      const BiblePediaBundleCodec().decodeString(source);

  /// Migration bridge. Prefer [BiblePediaBundleCodec.decodeUtf8].
  @Deprecated('Use BiblePediaBundleCodec.decodeUtf8')
  factory BibleEncyclopediaBundle.fromUtf8Bytes(List<int> bytes) =>
      const BiblePediaBundleCodec().decodeUtf8(bytes);

  /// Current version of the consolidated bundle JSON contract.
  static const int currentSchemaVersion = 1;

  /// Stable default dataset identity used when older bundles omit one.
  static const String defaultDatasetId = 'bible-pedia';

  /// Default content revision used by the Obsidian importer.
  static const String defaultContentVersion = '1.0.0';

  @override
  final int schemaVersion;

  /// Stable identity shared by releases and translations of this dataset.
  @override
  final String datasetId;

  /// Lowercase BCP-47-style content language, or `und` when unspecified.
  @override
  final String languageCode;

  /// Stable, caller-controlled revision identifier for the bundled content.
  @override
  final String contentVersion;

  final BibleEncyclopedia _encyclopedia;

  /// Explicit editorial coverage; never inferred from citations.
  @override
  final EditorialCoverage coverage;

  /// Content-defined categories used to build UI sections and filters.
  @override
  final List<CategoryDescriptor> categories;

  final Map<String, CategoryDescriptor> _categoriesById;

  /// Dataset-defined presentation metadata for relationship meanings.
  ///
  /// The list is empty when loading a legacy bundle that did not declare
  /// descriptors; its free-form relationship kinds remain usable.
  @override
  final List<RelationshipKindDescriptor> relationshipKinds;

  final Map<String, RelationshipKindDescriptor> _relationshipKindsById;

  /// Generator and source revision details for reproducibility.
  @override
  final BundleProvenance provenance;

  /// Content license and display attribution.
  @override
  final ContentRights rights;

  @override
  List<EncyclopediaEntry> get entries => _encyclopedia.entries;

  @override
  int get length => _encyclopedia.length;
  @override
  bool get isEmpty => _encyclopedia.isEmpty;
  @override
  bool get isNotEmpty => _encyclopedia.isNotEmpty;

  /// Cached entry totals by broad type.
  @override
  Map<EntryType, int> get typeCounts => _encyclopedia.typeCounts;

  /// Cached entry totals by stable, content-defined category ID.
  @override
  Map<String, int> get categoryCounts => _encyclopedia.categoryCounts;

  /// Cached entry totals by lowercase tag.
  @override
  Map<String, int> get tagCounts => _encyclopedia.tagCounts;

  /// Resolves a stable category descriptor, or `null` when it is unknown.
  @override
  CategoryDescriptor? categoryById(String id) => _categoriesById[id];

  /// Resolves presentation metadata for a stable relationship kind.
  @override
  RelationshipKindDescriptor? relationshipKindById(String id) =>
      _relationshipKindsById[id];

  /// Returns the declared editorial status for [book] and [chapter].
  @override
  CoverageStatus coverageStatus(BibleBookEnum book, int chapter) =>
      coverage.statusFor(book, chapter);

  /// Returns the entry matching a canonical or historical [id].
  @override
  EncyclopediaEntry? entryById(String id) => _encyclopedia.entryById(id);

  /// Resolves [id] and distinguishes canonical, redirect, and missing IDs.
  @override
  EntryResolution resolveEntry(String id) => _encyclopedia.resolveEntry(id);

  /// Returns entries of [type] in dataset order.
  @override
  List<EncyclopediaEntry> entriesOfType(EntryType type) =>
      _encyclopedia.entriesOfType(type);

  /// Performs a UI-facing search with totals, facets, and pagination.
  @override
  SearchResult searchResult(EncyclopediaQuery query) =>
      _encyclopedia.searchResult(query);

  /// Returns chapter matches together with their explicit editorial status.
  @override
  ChapterEntryResults entriesForChapter({
    required BibleBookEnum book,
    required int chapter,
    EntryType? type,
    EntryFilter? filter,
  }) => ChapterEntryResults(
    matches: _encyclopedia.entriesForChapter(
      book: book,
      chapter: chapter,
      type: type,
      filter: filter,
    ),
    coverageStatus: coverageStatus(book, chapter),
  );

  /// Returns entries whose citations overlap any part of [passage].
  @override
  PassageEntryResults entriesForPassage(
    Passage passage, {
    EntryType? type,
    EntryFilter? filter,
  }) => PassageEntryResults(
    matches: _encyclopedia.entriesForPassage(
      passage,
      type: type,
      filter: filter,
    ),
    coverageSummary: coverage.summaryFor(passage),
  );

  /// Returns entries whose citations include one exact verse.
  @override
  PassageEntryResults entriesForVerse({
    required BibleBookEnum book,
    required int chapter,
    required int verse,
    EntryType? type,
    EntryFilter? filter,
  }) => entriesForPassage(
    VersePassage([
      VerseRef.checked(book: book, chapter: chapter, verse: verse),
    ]),
    type: type,
    filter: filter,
  );

  /// Resolved relationship edges originating in [id].
  @override
  List<EntryRelationship> outgoingRelationshipsFrom(String id) =>
      _encyclopedia.outgoingRelationshipsFrom(id);

  /// Resolved relationship edges from other entries to [id].
  @override
  List<EntryRelationship> incomingRelationshipsTo(String id) =>
      _encyclopedia.incomingRelationshipsTo(id);

  /// All incoming and outgoing relationship edges for [id].
  @override
  List<EntryRelationship> relationshipsOf(String id) =>
      _encyclopedia.relationshipsOf(id);

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is BibleEncyclopediaBundle &&
          schemaVersion == other.schemaVersion &&
          datasetId == other.datasetId &&
          languageCode == other.languageCode &&
          contentVersion == other.contentVersion &&
          coverage == other.coverage &&
          listValuesEqual(categories, other.categories) &&
          listValuesEqual(relationshipKinds, other.relationshipKinds) &&
          provenance == other.provenance &&
          rights == other.rights &&
          _encyclopedia == other._encyclopedia;

  @override
  int get hashCode => Object.hash(
    schemaVersion,
    datasetId,
    languageCode,
    contentVersion,
    coverage,
    Object.hashAll(categories),
    Object.hashAll(relationshipKinds),
    provenance,
    rights,
    _encyclopedia,
  );
}

/// Deprecated instance encoding conveniences.
extension LegacyBibleEncyclopediaBundleCodecApi on BibleEncyclopediaBundle {
  @Deprecated('Use BiblePediaBundleCodec.encode')
  Map<String, Object?> toJson() => const BiblePediaBundleCodec().encode(this);

  @Deprecated('Use BiblePediaBundleCodec.encodeString')
  String toJsonString({bool prettyPrint = false}) =>
      const BiblePediaBundleCodec().encodeString(
        this,
        prettyPrint: prettyPrint,
      );

  @Deprecated('Use BiblePediaBundleCodec.encodeUtf8')
  List<int> toUtf8Bytes({bool prettyPrint = false}) =>
      const BiblePediaBundleCodec().encodeUtf8(this, prettyPrint: prettyPrint);
}

Map<String, CategoryDescriptor> _validateCategories(
  List<CategoryDescriptor> categories,
  BibleEncyclopedia encyclopedia,
) {
  final categoriesById = <String, CategoryDescriptor>{};
  for (final category in categories) {
    if (categoriesById.containsKey(category.id)) {
      throw ArgumentError.value(
        category.id,
        'categories',
        'contains a duplicate category ID',
      );
    }
    categoriesById[category.id] = category;
  }
  for (final entry in encyclopedia.entries) {
    final category = categoriesById[entry.categoryId];
    if (category == null) {
      throw ArgumentError.value(
        entry.categoryId,
        'categories',
        'entry "${entry.id}" uses an undeclared category ID',
      );
    }
    if (category.entryType != entry.type) {
      throw ArgumentError.value(
        entry.categoryId,
        'categories',
        'entry "${entry.id}" has broad type "${entry.type.name}" but its '
            'category declares "${category.entryType.name}"',
      );
    }
  }
  return Map<String, CategoryDescriptor>.unmodifiable(categoriesById);
}

Map<String, RelationshipKindDescriptor> _validateRelationshipKinds(
  List<RelationshipKindDescriptor> relationshipKinds,
  BibleEncyclopedia encyclopedia, {
  required bool requireDeclaredKinds,
}) {
  final descriptorsById = <String, RelationshipKindDescriptor>{};
  for (final descriptor in relationshipKinds) {
    if (descriptorsById.containsKey(descriptor.id)) {
      throw ArgumentError.value(
        descriptor.id,
        'relationshipKinds',
        'contains a duplicate relationship-kind ID',
      );
    }
    descriptorsById[descriptor.id] = descriptor;
  }

  for (final descriptor in relationshipKinds) {
    final inverseKindId = descriptor.inverseKindId;
    if (inverseKindId == null) continue;
    final inverse = descriptorsById[inverseKindId];
    if (inverse == null) {
      throw ArgumentError.value(
        inverseKindId,
        'relationshipKinds',
        'descriptor "${descriptor.id}" refers to an undeclared inverse kind',
      );
    }
    if (inverse.inverseKindId != null &&
        inverse.inverseKindId != descriptor.id) {
      throw ArgumentError.value(
        inverse.inverseKindId,
        'relationshipKinds',
        'descriptor "$inverseKindId" declares a conflicting inverse for '
            '"${descriptor.id}"',
      );
    }
  }

  if (requireDeclaredKinds) {
    for (final entry in encyclopedia.entries) {
      for (var index = 0; index < entry.relatedEntries.length; index++) {
        final kind = entry.relatedEntries[index].kind;
        if (kind != null && !descriptorsById.containsKey(kind)) {
          throw ArgumentError.value(
            kind,
            'relationshipKinds',
            'entry "${entry.id}" relatedEntries[$index] uses an undeclared '
                'relationship kind',
          );
        }
      }
    }
  }

  return Map<String, RelationshipKindDescriptor>.unmodifiable(descriptorsById);
}

List<CategoryDescriptor> _defaultCategoriesFor(BibleEncyclopedia encyclopedia) {
  final categories = <String, CategoryDescriptor>{
    for (final category in CategoryDescriptor.broadDefaults)
      category.id: category,
  };
  final customCategoryTypes = <String, EntryType>{};
  for (final entry in encyclopedia.entries) {
    final existing = categories[entry.categoryId];
    if (existing != null) {
      if (existing.entryType != entry.type) {
        throw ArgumentError.value(
          entry.categoryId,
          'entries',
          'is used with more than one broad entry type',
        );
      }
      continue;
    }
    final priorType = customCategoryTypes[entry.categoryId];
    if (priorType != null && priorType != entry.type) {
      throw ArgumentError.value(
        entry.categoryId,
        'entries',
        'is used with more than one broad entry type',
      );
    }
    customCategoryTypes[entry.categoryId] = entry.type;
  }
  final customIds = customCategoryTypes.keys.toList()..sort();
  for (final id in customIds) {
    categories[id] = CategoryDescriptor(
      id: id,
      label: _categoryLabel(id),
      entryType: customCategoryTypes[id]!,
    );
  }
  return List<CategoryDescriptor>.unmodifiable(categories.values);
}

String _categoryLabel(String categoryId) => categoryId
    .split('-')
    .map(
      (word) => word.isEmpty
          ? word
          : '${word.substring(0, 1).toUpperCase()}${word.substring(1)}',
    )
    .join(' ');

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

String _validateDatasetId(String value) {
  if (value != value.trim() || !_datasetIdPattern.hasMatch(value)) {
    throw ArgumentError.value(
      value,
      'datasetId',
      'must start with a lowercase letter or number and contain only '
          'lowercase letters, numbers, dots, underscores, and hyphens',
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
final RegExp _datasetIdPattern = RegExp(r'^[a-z0-9][a-z0-9._-]*$');

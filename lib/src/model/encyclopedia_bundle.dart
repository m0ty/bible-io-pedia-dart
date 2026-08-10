import 'dart:convert';

import 'package:bible_io_references/bible_io_references.dart';

import 'bible_encyclopedia.dart';
import 'bible_pedia_dataset.dart';
import 'bundle_metadata.dart';
import 'category_descriptor.dart';
import 'chapter_entry_results.dart';
import 'editorial_coverage.dart';
import 'encyclopedia_errors.dart';
import 'encyclopedia_entry.dart';
import 'encyclopedia_query.dart';
import 'entry_filter.dart';
import 'entry_relationship.dart';
import 'entry_resolution.dart';
import 'entry_type.dart';
import 'model_support.dart';
import 'passage_entry_match.dart';
import 'search_hit.dart';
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
    return BibleEncyclopediaBundle._(
      schemaVersion: schemaVersion,
      datasetId: _validateDatasetId(datasetId),
      languageCode: _normalizeLanguageCode(languageCode),
      contentVersion: _validateContentVersion(contentVersion),
      encyclopedia: encyclopedia,
      coverage: coverage ?? EditorialCoverage(),
      categories: copiedCategories,
      categoriesById: categoriesById,
      provenance: provenance ?? BundleProvenance.unspecified(),
      rights: rights ?? ContentRights.unspecified(),
    );
  }

  const BibleEncyclopediaBundle._({
    required this.schemaVersion,
    required this.datasetId,
    required this.languageCode,
    required this.contentVersion,
    required this.encyclopedia,
    required this.coverage,
    required this.categories,
    required Map<String, CategoryDescriptor> categoriesById,
    required this.provenance,
    required this.rights,
  }) : _categoriesById = categoriesById;

  /// Decodes an already parsed JSON object.
  factory BibleEncyclopediaBundle.fromJson(Map<String, Object?> json) {
    try {
      final schemaVersion = readRequiredInt(json, 'schemaVersion');
      if (schemaVersion != currentSchemaVersion) {
        throw UnsupportedEncyclopediaSchemaException(
          artifact: 'bundle',
          actualVersion: schemaVersion,
          supportedVersion: currentSchemaVersion,
        );
      }

      return BibleEncyclopediaBundle(
        schemaVersion: schemaVersion,
        datasetId: json.containsKey('datasetId')
            ? readRequiredString(json, 'datasetId')
            : defaultDatasetId,
        languageCode: readRequiredString(json, 'languageCode'),
        contentVersion: readRequiredString(json, 'contentVersion'),
        entries: readObjectList(json, 'entries', EncyclopediaEntry.fromJson),
        coverage: json.containsKey('coverage')
            ? EditorialCoverage.fromJson(readRequiredObject(json, 'coverage'))
            : EditorialCoverage(),
        categories: json.containsKey('categories')
            ? readObjectList(json, 'categories', CategoryDescriptor.fromJson)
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
  factory BibleEncyclopediaBundle.fromDecodedJson(Object? value) {
    try {
      return BibleEncyclopediaBundle.fromJson(
        requireJsonObject(value, 'encyclopedia bundle'),
      );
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

  /// Decodes a complete bundle from a JSON string.
  factory BibleEncyclopediaBundle.fromJsonString(String source) {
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
    return BibleEncyclopediaBundle.fromDecodedJson(decoded);
  }

  /// Decodes a complete bundle from strict UTF-8 bytes.
  factory BibleEncyclopediaBundle.fromUtf8Bytes(List<int> bytes) {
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
    return BibleEncyclopediaBundle.fromJsonString(source);
  }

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

  /// The validated encyclopedia represented by this bundle.
  @Deprecated('Use the lookup, search, query, and graph methods on the dataset')
  @override
  final BibleEncyclopedia encyclopedia;

  /// Explicit editorial coverage; never inferred from citations.
  @override
  final EditorialCoverage coverage;

  /// Content-defined categories used to build UI sections and filters.
  @override
  final List<CategoryDescriptor> categories;

  final Map<String, CategoryDescriptor> _categoriesById;

  /// Generator and source revision details for reproducibility.
  @override
  final BundleProvenance provenance;

  /// Content license and display attribution.
  @override
  final ContentRights rights;

  @override
  List<EncyclopediaEntry> get entries => encyclopedia.entries;

  @override
  int get length => encyclopedia.length;
  @override
  bool get isEmpty => encyclopedia.isEmpty;
  @override
  bool get isNotEmpty => encyclopedia.isNotEmpty;

  /// Cached entry totals by broad type.
  @override
  Map<EntryType, int> get typeCounts => encyclopedia.typeCounts;

  /// Cached entry totals by stable, content-defined category ID.
  @override
  Map<String, int> get categoryCounts => encyclopedia.categoryCounts;

  /// Cached entry totals by lowercase tag.
  @override
  Map<String, int> get tagCounts => encyclopedia.tagCounts;

  /// Resolves a stable category descriptor, or `null` when it is unknown.
  @override
  CategoryDescriptor? categoryById(String id) => _categoriesById[id];

  /// Returns the declared editorial status for [book] and [chapter].
  @override
  CoverageStatus coverageStatus(BibleBookEnum book, int chapter) =>
      coverage.statusFor(book, chapter);

  /// Returns the entry matching a canonical or historical [id].
  @override
  EncyclopediaEntry? entryById(String id) => encyclopedia.entryById(id);

  /// Alias for [entryById].
  @override
  EncyclopediaEntry? findById(String id) => entryById(id);

  /// Shorthand for [entryById].
  @override
  EncyclopediaEntry? operator [](String id) => entryById(id);

  /// Resolves [id] and distinguishes canonical, redirect, and missing IDs.
  @override
  EntryResolution resolveEntry(String id) => encyclopedia.resolveEntry(id);

  /// Returns entries of [type] in dataset order.
  @override
  List<EncyclopediaEntry> entriesOfType(EntryType type) =>
      encyclopedia.entriesOfType(type);

  /// Alias for [entriesOfType].
  @override
  List<EncyclopediaEntry> filterByType(EntryType type) => entriesOfType(type);

  /// Searches entries using the legacy plain-text convenience API.
  @override
  List<EncyclopediaEntry> search(String query) => encyclopedia.search(query);

  /// Performs ranked search with structured filters.
  @override
  List<SearchHit> searchHits(EncyclopediaQuery query) =>
      encyclopedia.searchHits(query);

  /// Performs a UI-facing search with totals, facets, and pagination.
  @override
  SearchResult searchResult(EncyclopediaQuery query) =>
      encyclopedia.searchResult(query);

  /// Plural alias for [searchResult].
  @override
  SearchResult searchResults(EncyclopediaQuery query) => searchResult(query);

  /// Concise alias for [searchHits].
  @override
  List<SearchHit> query(EncyclopediaQuery query) => searchHits(query);

  /// Returns chapter matches together with their explicit editorial status.
  @override
  ChapterEntryResults entriesForChapter({
    required BibleBookEnum book,
    required int chapter,
    EntryType? type,
    EntryFilter? filter,
  }) => ChapterEntryResults(
    matches: encyclopedia.entriesForChapter(
      book: book,
      chapter: chapter,
      type: type,
      filter: filter,
    ),
    coverageStatus: coverageStatus(book, chapter),
  );

  /// Alias for [entriesForChapter].
  @override
  ChapterEntryResults chapterEntries({
    required BibleBookEnum book,
    required int chapter,
    EntryType? type,
    EntryFilter? filter,
  }) => entriesForChapter(
    book: book,
    chapter: chapter,
    type: type,
    filter: filter,
  );

  /// Returns entries whose citations overlap any part of [passage].
  @override
  List<PassageEntryMatch> entriesForPassage(
    Passage passage, {
    EntryType? type,
    EntryFilter? filter,
  }) => encyclopedia.entriesForPassage(passage, type: type, filter: filter);

  /// Returns entries whose citations include one exact verse.
  @override
  List<PassageEntryMatch> entriesForVerse({
    required BibleBookEnum book,
    required int chapter,
    required int verse,
    EntryType? type,
    EntryFilter? filter,
  }) => encyclopedia.entriesForVerse(
    book: book,
    chapter: chapter,
    verse: verse,
    type: type,
    filter: filter,
  );

  /// [entriesForVerse] variant for an existing [VerseRef].
  @override
  List<PassageEntryMatch> entriesForVerseReference(
    VerseRef reference, {
    EntryType? type,
    EntryFilter? filter,
  }) => encyclopedia.entriesForVerseReference(
    reference,
    type: type,
    filter: filter,
  );

  /// Resolved entries linked from [id].
  @override
  List<EncyclopediaEntry> outgoingLinksFrom(String id) =>
      encyclopedia.outgoingLinksFrom(id);

  /// Entries that link to [id].
  @override
  List<EncyclopediaEntry> backlinksTo(String id) =>
      encyclopedia.backlinksTo(id);

  /// Unique incoming and outgoing neighbors of [id].
  @override
  List<EncyclopediaEntry> neighborsOf(String id) =>
      encyclopedia.neighborsOf(id);

  /// Resolved relationship edges originating in [id].
  @override
  List<EntryRelationship> outgoingRelationshipsFrom(String id) =>
      encyclopedia.outgoingRelationshipsFrom(id);

  /// Alias for [outgoingRelationshipsFrom].
  @override
  List<EntryRelationship> relationshipsFrom(String id) =>
      encyclopedia.relationshipsFrom(id);

  /// Resolved relationship edges from other entries to [id].
  @override
  List<EntryRelationship> incomingRelationshipsTo(String id) =>
      encyclopedia.incomingRelationshipsTo(id);

  /// Alias for [incomingRelationshipsTo].
  @override
  List<EntryRelationship> relationshipsTo(String id) =>
      encyclopedia.relationshipsTo(id);

  /// Backlink-oriented alias for [incomingRelationshipsTo].
  @override
  List<EntryRelationship> backlinkRelationshipsTo(String id) =>
      encyclopedia.backlinkRelationshipsTo(id);

  /// All incoming and outgoing relationship edges for [id].
  @override
  List<EntryRelationship> relationshipsOf(String id) =>
      encyclopedia.relationshipsOf(id);

  Map<String, Object?> toJson() => {
    'schemaVersion': schemaVersion,
    'datasetId': datasetId,
    'languageCode': languageCode,
    'contentVersion': contentVersion,
    'coverage': coverage.toJson(),
    'categories': [for (final category in categories) category.toJson()],
    'provenance': provenance.toJson(),
    'rights': rights.toJson(),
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
          datasetId == other.datasetId &&
          languageCode == other.languageCode &&
          contentVersion == other.contentVersion &&
          coverage == other.coverage &&
          listValuesEqual(categories, other.categories) &&
          provenance == other.provenance &&
          rights == other.rights &&
          encyclopedia == other.encyclopedia;

  @override
  int get hashCode => Object.hash(
    schemaVersion,
    datasetId,
    languageCode,
    contentVersion,
    coverage,
    Object.hashAll(categories),
    provenance,
    rights,
    encyclopedia,
  );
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

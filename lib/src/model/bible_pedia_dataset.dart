import 'package:bible_io_references/bible_io_references.dart';

import 'bible_encyclopedia.dart';
import 'bible_pedia_artifact.dart';
import 'bundle_metadata.dart';
import 'category_descriptor.dart';
import 'chapter_entry_results.dart';
import 'dataset_identity.dart';
import 'editorial_coverage.dart';
import 'encyclopedia_entry.dart';
import 'encyclopedia_query.dart';
import 'entry_filter.dart';
import 'entry_relationship.dart';
import 'entry_resolution.dart';
import 'entry_type.dart';
import 'passage_entry_match.dart';
import 'passage_entry_results.dart';
import 'relationship_kind_descriptor.dart';
import 'search_hit.dart';
import 'search_result.dart';

/// A complete, UI-facing Bible Pedia dataset.
///
/// A dataset keeps release metadata and editorial context together with all
/// lookup, search, passage, and relationship operations. Consumers should
/// pass this object between screens instead of extracting only its underlying
/// entry collection.
abstract interface class BiblePediaDataset {
  int get schemaVersion;
  DatasetIdentity get identity;
  String get datasetId;
  String get languageCode;
  String get contentVersion;
  EditorialCoverage get coverage;
  List<CategoryDescriptor> get categories;
  List<RelationshipKindDescriptor> get relationshipKinds;
  BundleProvenance get provenance;
  ContentRights get rights;

  List<EncyclopediaEntry> get entries;
  int get length;
  bool get isEmpty;
  bool get isNotEmpty;
  Map<EntryType, int> get typeCounts;
  Map<String, int> get categoryCounts;
  Map<String, int> get tagCounts;

  CategoryDescriptor? categoryById(String id);
  RelationshipKindDescriptor? relationshipKindById(String id);
  CoverageStatus coverageStatus(BibleBookEnum book, int chapter);

  EncyclopediaEntry? entryById(String id);
  EntryResolution resolveEntry(String id);

  List<EncyclopediaEntry> entriesOfType(EntryType type);

  SearchResult searchResult(EncyclopediaQuery query);

  ChapterEntryResults entriesForChapter({
    required BibleBookEnum book,
    required int chapter,
    EntryType? type,
    EntryFilter? filter,
  });

  PassageEntryResults entriesForPassage(
    Passage passage, {
    EntryType? type,
    EntryFilter? filter,
  });

  PassageEntryResults entriesForVerse({
    required BibleBookEnum book,
    required int chapter,
    required int verse,
    EntryType? type,
    EntryFilter? filter,
  });

  List<EntryRelationship> outgoingRelationshipsFrom(String id);
  List<EntryRelationship> incomingRelationshipsTo(String id);
  List<EntryRelationship> relationshipsOf(String id);
}

/// Deprecated conveniences from the original aggregate API.
///
/// New code should use the canonical members declared by [BiblePediaDataset].
/// Keeping migration-only names in an extension prevents every dataset
/// implementation from having to repeat the same forwarding methods.
extension LegacyBiblePediaDatasetApi on BiblePediaDataset {
  /// A reconstructed lower-level collection retained as a migration bridge.
  @Deprecated('Use the lookup, search, query, and graph methods on the dataset')
  BibleEncyclopedia get encyclopedia => BibleEncyclopedia(entries);

  /// Use [BiblePediaDataset.entryById].
  @Deprecated('Use entryById')
  EncyclopediaEntry? findById(String id) => entryById(id);

  /// Use [BiblePediaDataset.entryById].
  @Deprecated('Use entryById')
  EncyclopediaEntry? operator [](String id) => entryById(id);

  /// Use [BiblePediaDataset.entriesOfType].
  @Deprecated('Use entriesOfType')
  List<EncyclopediaEntry> filterByType(EntryType type) => entriesOfType(type);

  /// Legacy entry-only text search. Use [BiblePediaDataset.searchResult].
  @Deprecated('Use searchResult with an EncyclopediaQuery')
  List<EncyclopediaEntry> search(String text) => List.unmodifiable(
    searchResult(
      EncyclopediaQuery(text: text, sort: SearchSort.sourceOrder),
    ).hits.map((hit) => hit.entry),
  );

  /// Use [BiblePediaDataset.searchResult] and read `hits`.
  @Deprecated('Use searchResult(query).hits')
  List<SearchHit> searchHits(EncyclopediaQuery query) =>
      searchResult(query).hits;

  /// Use [BiblePediaDataset.searchResult].
  @Deprecated('Use searchResult')
  SearchResult searchResults(EncyclopediaQuery query) => searchResult(query);

  /// Use [BiblePediaDataset.searchResult] and read `hits`.
  @Deprecated('Use searchResult(query).hits')
  List<SearchHit> query(EncyclopediaQuery query) => searchResult(query).hits;

  /// Use [BiblePediaDataset.entriesForChapter].
  @Deprecated('Use entriesForChapter')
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

  /// Use [BiblePediaDataset.entriesForPassage] and read `matches`.
  @Deprecated('Use entriesForPassage(passage).matches')
  List<PassageEntryMatch> passageMatches(
    Passage passage, {
    EntryType? type,
    EntryFilter? filter,
  }) => entriesForPassage(passage, type: type, filter: filter).matches;

  /// Legacy list-only form of [BiblePediaDataset.entriesForVerse].
  @Deprecated('Use entriesForVerse(...).matches')
  List<PassageEntryMatch> verseMatches({
    required BibleBookEnum book,
    required int chapter,
    required int verse,
    EntryType? type,
    EntryFilter? filter,
  }) => entriesForVerse(
    book: book,
    chapter: chapter,
    verse: verse,
    type: type,
    filter: filter,
  ).matches;

  /// Coordinate convenience for callers that already hold a [VerseRef].
  @Deprecated('Use entriesForVerse with the reference coordinates')
  PassageEntryResults entriesForVerseReference(
    VerseRef reference, {
    EntryType? type,
    EntryFilter? filter,
  }) => entriesForVerse(
    book: reference.book,
    chapter: reference.chapter,
    verse: reference.verse,
    type: type,
    filter: filter,
  );

  /// Legacy entry-only view of [BiblePediaDataset.outgoingRelationshipsFrom].
  @Deprecated('Use outgoingRelationshipsFrom')
  List<EncyclopediaEntry> outgoingLinksFrom(String id) {
    final targetIds = {
      for (final edge in outgoingRelationshipsFrom(id)) edge.target.id,
    };
    return List.unmodifiable(
      entries.where((entry) => targetIds.contains(entry.id)),
    );
  }

  /// Legacy entry-only view of [BiblePediaDataset.incomingRelationshipsTo].
  @Deprecated('Use incomingRelationshipsTo')
  List<EncyclopediaEntry> backlinksTo(String id) {
    final sourceIds = {
      for (final edge in incomingRelationshipsTo(id)) edge.source.id,
    };
    return List.unmodifiable(
      entries.where((entry) => sourceIds.contains(entry.id)),
    );
  }

  /// Legacy entry-only view of [BiblePediaDataset.relationshipsOf].
  @Deprecated('Use relationshipsOf')
  List<EncyclopediaEntry> neighborsOf(String id) {
    final canonicalId = resolveEntry(id).entry?.id;
    if (canonicalId == null) return const [];
    final neighborIds = <String>{};
    for (final edge in relationshipsOf(canonicalId)) {
      final neighbor = edge.source.id == canonicalId
          ? edge.target
          : edge.source;
      if (neighbor.id != canonicalId) neighborIds.add(neighbor.id);
    }
    return List.unmodifiable(
      entries.where((entry) => neighborIds.contains(entry.id)),
    );
  }

  /// Use [BiblePediaDataset.outgoingRelationshipsFrom].
  @Deprecated('Use outgoingRelationshipsFrom')
  List<EntryRelationship> relationshipsFrom(String id) =>
      outgoingRelationshipsFrom(id);

  /// Use [BiblePediaDataset.incomingRelationshipsTo].
  @Deprecated('Use incomingRelationshipsTo')
  List<EntryRelationship> relationshipsTo(String id) =>
      incomingRelationshipsTo(id);

  /// Use [BiblePediaDataset.incomingRelationshipsTo].
  @Deprecated('Use incomingRelationshipsTo')
  List<EntryRelationship> backlinkRelationshipsTo(String id) =>
      incomingRelationshipsTo(id);
}

/// A source that asynchronously loads one complete Bible Pedia artifact.
abstract interface class BiblePediaSource {
  Future<BiblePediaArtifact> load();
}

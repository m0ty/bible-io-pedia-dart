import 'package:bible_io_references/bible_io_references.dart';

import 'bible_encyclopedia.dart';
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
import 'passage_entry_match.dart';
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
  String get datasetId;
  String get languageCode;
  String get contentVersion;
  EditorialCoverage get coverage;
  List<CategoryDescriptor> get categories;
  BundleProvenance get provenance;
  ContentRights get rights;

  /// The lower-level entry collection, retained as a migration bridge.
  @Deprecated('Use the lookup, search, query, and graph methods on the dataset')
  BibleEncyclopedia get encyclopedia;

  List<EncyclopediaEntry> get entries;
  int get length;
  bool get isEmpty;
  bool get isNotEmpty;
  Map<EntryType, int> get typeCounts;
  Map<String, int> get categoryCounts;
  Map<String, int> get tagCounts;

  CategoryDescriptor? categoryById(String id);
  CoverageStatus coverageStatus(BibleBookEnum book, int chapter);

  EncyclopediaEntry? entryById(String id);
  EncyclopediaEntry? findById(String id);
  EncyclopediaEntry? operator [](String id);
  EntryResolution resolveEntry(String id);

  List<EncyclopediaEntry> entriesOfType(EntryType type);
  List<EncyclopediaEntry> filterByType(EntryType type);

  List<EncyclopediaEntry> search(String query);
  List<SearchHit> searchHits(EncyclopediaQuery query);
  SearchResult searchResult(EncyclopediaQuery query);
  SearchResult searchResults(EncyclopediaQuery query);
  List<SearchHit> query(EncyclopediaQuery query);

  ChapterEntryResults entriesForChapter({
    required BibleBookEnum book,
    required int chapter,
    EntryType? type,
    EntryFilter? filter,
  });

  ChapterEntryResults chapterEntries({
    required BibleBookEnum book,
    required int chapter,
    EntryType? type,
    EntryFilter? filter,
  });

  List<PassageEntryMatch> entriesForPassage(
    Passage passage, {
    EntryType? type,
    EntryFilter? filter,
  });

  List<PassageEntryMatch> entriesForVerse({
    required BibleBookEnum book,
    required int chapter,
    required int verse,
    EntryType? type,
    EntryFilter? filter,
  });

  List<PassageEntryMatch> entriesForVerseReference(
    VerseRef reference, {
    EntryType? type,
    EntryFilter? filter,
  });

  List<EncyclopediaEntry> outgoingLinksFrom(String id);
  List<EncyclopediaEntry> backlinksTo(String id);
  List<EncyclopediaEntry> neighborsOf(String id);
  List<EntryRelationship> outgoingRelationshipsFrom(String id);
  List<EntryRelationship> relationshipsFrom(String id);
  List<EntryRelationship> incomingRelationshipsTo(String id);
  List<EntryRelationship> relationshipsTo(String id);
  List<EntryRelationship> backlinkRelationshipsTo(String id);
  List<EntryRelationship> relationshipsOf(String id);
}

/// A source that asynchronously loads one complete Bible Pedia dataset.
abstract interface class BiblePediaSource {
  Future<BiblePediaDataset> load();
}

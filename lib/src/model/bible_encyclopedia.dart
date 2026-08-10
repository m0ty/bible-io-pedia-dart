import 'package:bible_io_references/bible_io_references.dart';

import 'chapter_entry_match.dart';
import 'encyclopedia_entry.dart';
import 'encyclopedia_query.dart';
import 'encyclopedia_search_index.dart';
import 'entry_filter.dart';
import 'entry_relationship.dart';
import 'entry_resolution.dart';
import 'entry_type.dart';
import 'model_support.dart';
import 'passage_entry_match.dart';
import 'passage_traversal.dart';
import 'search_hit.dart';
import 'search_result.dart';

/// An immutable, searchable collection of encyclopedia entries.
final class BibleEncyclopedia {
  factory BibleEncyclopedia(Iterable<EncyclopediaEntry> entries) {
    final copiedEntries = immutableList(entries);
    final canonicalEntriesById = <String, EncyclopediaEntry>{};

    for (final entry in copiedEntries) {
      final previous = canonicalEntriesById[entry.id];
      if (previous != null) {
        throw ArgumentError.value(
          entry.id,
          'entries',
          'contains duplicate entry ID',
        );
      }
      canonicalEntriesById[entry.id] = entry;
    }

    final entriesById = <String, EncyclopediaEntry>{...canonicalEntriesById};
    for (final entry in copiedEntries) {
      for (final legacyId in entry.legacyIds) {
        final previous = entriesById[legacyId];
        if (previous != null) {
          throw ArgumentError.value(
            legacyId,
            'entries',
            'legacy entry ID collides with entry "${previous.id}"',
          );
        }
        entriesById[legacyId] = entry;
      }
    }

    final graph = _buildEntryGraph(copiedEntries, entriesById);

    return BibleEncyclopedia._(
      copiedEntries,
      Map<String, EncyclopediaEntry>.unmodifiable(entriesById),
      EncyclopediaSearchIndex(copiedEntries),
      graph.outgoingById,
      graph.backlinksById,
      graph.neighborsById,
      graph.outgoingRelationshipsById,
      graph.incomingRelationshipsById,
      graph.relationshipsById,
    );
  }

  BibleEncyclopedia._(
    this.entries,
    this._entriesById,
    this._searchIndex,
    this._outgoingById,
    this._backlinksById,
    this._neighborsById,
    this._outgoingRelationshipsById,
    this._incomingRelationshipsById,
    this._relationshipsById,
  );

  final List<EncyclopediaEntry> entries;
  final Map<String, EncyclopediaEntry> _entriesById;
  final EncyclopediaSearchIndex _searchIndex;
  final Map<String, List<EncyclopediaEntry>> _outgoingById;
  final Map<String, List<EncyclopediaEntry>> _backlinksById;
  final Map<String, List<EncyclopediaEntry>> _neighborsById;
  final Map<String, List<EntryRelationship>> _outgoingRelationshipsById;
  final Map<String, List<EntryRelationship>> _incomingRelationshipsById;
  final Map<String, List<EntryRelationship>> _relationshipsById;

  int get length => entries.length;
  bool get isEmpty => entries.isEmpty;
  bool get isNotEmpty => entries.isNotEmpty;

  /// Cached entry totals by broad type.
  Map<EntryType, int> get typeCounts => _searchIndex.typeCounts;

  /// Cached entry totals by stable, content-defined category ID.
  Map<String, int> get categoryCounts => _searchIndex.categoryCounts;

  /// Cached entry totals by lowercase tag.
  Map<String, int> get tagCounts => _searchIndex.tagCounts;

  /// Returns the entry matching a canonical or legacy [id].
  ///
  /// Returns `null` when neither kind of ID exists.
  EncyclopediaEntry? entryById(String id) => _entriesById[id];

  /// Resolves [id] while preserving whether it was canonical or historical.
  EntryResolution resolveEntry(String id) {
    final entry = _entriesById[id];
    if (entry == null) return EntryResolution.missing(id);
    return entry.id == id
        ? EntryResolution.canonical(requestedId: id, entry: entry)
        : EntryResolution.legacyRedirect(requestedId: id, entry: entry);
  }

  /// Alias for [entryById].
  EncyclopediaEntry? findById(String id) => entryById(id);

  /// Shorthand for [entryById].
  EncyclopediaEntry? operator [](String id) => entryById(id);

  /// Resolved entries linked from [id], in encyclopedia source order.
  List<EncyclopediaEntry> outgoingLinksFrom(String id) {
    final canonicalId = _entriesById[id]?.id;
    return canonicalId == null
        ? const <EncyclopediaEntry>[]
        : _outgoingById[canonicalId] ?? const <EncyclopediaEntry>[];
  }

  /// Entries that link to [id], in encyclopedia source order.
  List<EncyclopediaEntry> backlinksTo(String id) {
    final canonicalId = _entriesById[id]?.id;
    return canonicalId == null
        ? const <EncyclopediaEntry>[]
        : _backlinksById[canonicalId] ?? const <EncyclopediaEntry>[];
  }

  /// Unique outgoing and incoming graph neighbors for [id].
  List<EncyclopediaEntry> neighborsOf(String id) {
    final canonicalId = _entriesById[id]?.id;
    return canonicalId == null
        ? const <EncyclopediaEntry>[]
        : _neighborsById[canonicalId] ?? const <EncyclopediaEntry>[];
  }

  /// Resolved relationship edges originating in [id].
  ///
  /// Unlike [outgoingLinksFrom], this retains every original link's label and
  /// optional kind. Unresolved links are omitted.
  List<EntryRelationship> outgoingRelationshipsFrom(String id) {
    final canonicalId = _entriesById[id]?.id;
    return canonicalId == null
        ? const <EntryRelationship>[]
        : _outgoingRelationshipsById[canonicalId] ??
              const <EntryRelationship>[];
  }

  /// Alias for [outgoingRelationshipsFrom].
  List<EntryRelationship> relationshipsFrom(String id) =>
      outgoingRelationshipsFrom(id);

  /// Resolved relationship edges from other entries to [id].
  ///
  /// Each result retains the originating [EntryRelationship.source] and is
  /// marked [EntryRelationshipDirection.incoming] relative to [id].
  List<EntryRelationship> incomingRelationshipsTo(String id) {
    final canonicalId = _entriesById[id]?.id;
    return canonicalId == null
        ? const <EntryRelationship>[]
        : _incomingRelationshipsById[canonicalId] ??
              const <EntryRelationship>[];
  }

  /// Alias for [incomingRelationshipsTo].
  List<EntryRelationship> relationshipsTo(String id) =>
      incomingRelationshipsTo(id);

  /// Backlink-oriented alias for [incomingRelationshipsTo].
  List<EntryRelationship> backlinkRelationshipsTo(String id) =>
      incomingRelationshipsTo(id);

  /// All outgoing and incoming relationship edges for [id].
  List<EntryRelationship> relationshipsOf(String id) {
    final canonicalId = _entriesById[id]?.id;
    return canonicalId == null
        ? const <EntryRelationship>[]
        : _relationshipsById[canonicalId] ?? const <EntryRelationship>[];
  }

  /// Returns entries of [type] in their original manifest order.
  List<EncyclopediaEntry> entriesOfType(EntryType type) =>
      List<EncyclopediaEntry>.unmodifiable(
        entries.where((entry) => entry.type == type),
      );

  /// Alias for [entriesOfType].
  List<EncyclopediaEntry> filterByType(EntryType type) => entriesOfType(type);

  /// Returns entries whose citations overlap [chapter] in [book].
  ///
  /// Each entry appears at most once and remains in its original manifest
  /// order. Its [ChapterEntryMatch.matchingCitations] contains every matching
  /// citation in source order. When [type] is provided, entries of other types
  /// are excluded.
  List<ChapterEntryMatch> entriesForChapter({
    required BibleBookEnum book,
    required int chapter,
    EntryType? type,
    EntryFilter? filter,
  }) {
    RangeError.checkValueInInterval(
      chapter,
      1,
      maxReferenceChapterNumber,
      'chapter',
    );

    final matches = <ChapterEntryMatch>[];
    for (final entry in entries) {
      if (!_matchesFilter(entry, type: type, filter: filter)) continue;

      final matchingCitations = entry.bibleReferences.where(
        (citation) => citation.overlapsChapter(book: book, chapter: chapter),
      );
      if (matchingCitations.isEmpty) continue;

      matches.add(
        ChapterEntryMatch(entry: entry, matchingCitations: matchingCitations),
      );
    }

    return List<ChapterEntryMatch>.unmodifiable(matches);
  }

  /// Returns entries whose citations overlap any part of [passage].
  ///
  /// Entries and their citations preserve source order and appear only once.
  List<PassageEntryMatch> entriesForPassage(
    Passage passage, {
    EntryType? type,
    EntryFilter? filter,
  }) {
    final matches = <PassageEntryMatch>[];
    for (final entry in entries) {
      if (!_matchesFilter(entry, type: type, filter: filter)) continue;

      final matchingCitations = entry.bibleReferences.where(
        (citation) => citation.overlapsPassage(passage),
      );
      if (matchingCitations.isEmpty) continue;

      matches.add(
        PassageEntryMatch(entry: entry, matchingCitations: matchingCitations),
      );
    }
    return List<PassageEntryMatch>.unmodifiable(matches);
  }

  /// Returns entries whose citations include one exact verse.
  List<PassageEntryMatch> entriesForVerse({
    required BibleBookEnum book,
    required int chapter,
    required int verse,
    EntryType? type,
    EntryFilter? filter,
  }) => entriesForVerseReference(
    VerseRef.checked(book: book, chapter: chapter, verse: verse),
    type: type,
    filter: filter,
  );

  /// [entriesForVerse] variant for an existing [VerseRef].
  List<PassageEntryMatch> entriesForVerseReference(
    VerseRef reference, {
    EntryType? type,
    EntryFilter? filter,
  }) =>
      entriesForPassage(VersePassage([reference]), type: type, filter: filter);

  /// Searches IDs, titles, aliases, tags, and descriptions case-insensitively.
  ///
  /// An empty or whitespace-only query returns every entry.
  List<EncyclopediaEntry> search(String query) {
    final hits = searchHits(EncyclopediaQuery(text: query));
    if (query.trim().isEmpty) return entries;
    final matchingIds = {for (final hit in hits) hit.entry.id};
    return List<EncyclopediaEntry>.unmodifiable(
      entries.where((entry) => matchingIds.contains(entry.id)),
    );
  }

  /// Performs cached, plain-text, ranked search with structured filters.
  List<SearchHit> searchHits(EncyclopediaQuery query) =>
      _searchIndex.search(query);

  /// Performs a UI-facing search with total count, facets, and pagination.
  SearchResult searchResult(EncyclopediaQuery query) =>
      _searchIndex.searchResult(query);

  /// Plural alias for [searchResult].
  SearchResult searchResults(EncyclopediaQuery query) => searchResult(query);

  /// Concise alias for [searchHits].
  List<SearchHit> query(EncyclopediaQuery query) => searchHits(query);

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is BibleEncyclopedia && listValuesEqual(entries, other.entries);

  @override
  int get hashCode => Object.hashAll(entries);
}

bool _matchesFilter(
  EncyclopediaEntry entry, {
  required EntryType? type,
  required EntryFilter? filter,
}) => (type == null || entry.type == type) && (filter?.matches(entry) ?? true);

({
  Map<String, List<EncyclopediaEntry>> outgoingById,
  Map<String, List<EncyclopediaEntry>> backlinksById,
  Map<String, List<EncyclopediaEntry>> neighborsById,
  Map<String, List<EntryRelationship>> outgoingRelationshipsById,
  Map<String, List<EntryRelationship>> incomingRelationshipsById,
  Map<String, List<EntryRelationship>> relationshipsById,
})
_buildEntryGraph(
  List<EncyclopediaEntry> entries,
  Map<String, EncyclopediaEntry> entriesById,
) {
  final outgoingIds = <String, Set<String>>{};
  final backlinkIds = <String, Set<String>>{};
  final outgoingRelationships = <String, List<EntryRelationship>>{};
  final incomingRelationships = <String, List<EntryRelationship>>{};
  for (final source in entries) {
    final targets = outgoingIds.putIfAbsent(source.id, () => <String>{});
    for (final link in source.relatedEntries) {
      final targetId = link.entryId;
      if (targetId == null) continue;
      final target = entriesById[targetId];
      if (target == null) continue;

      final relationship = EntryRelationship(
        source: source,
        target: target,
        label: link.label,
        kind: link.kind,
        direction: EntryRelationshipDirection.outgoing,
      );
      outgoingRelationships
          .putIfAbsent(source.id, () => <EntryRelationship>[])
          .add(relationship);
      incomingRelationships
          .putIfAbsent(target.id, () => <EntryRelationship>[])
          .add(relationship.reversed());

      // Relationship queries retain resolved self-links because their label
      // and kind may carry useful semantics. The older entry-only graph keeps
      // excluding self-links so an entry is never its own neighbor/backlink.
      if (target.id == source.id) continue;

      if (targets.add(target.id)) {
        backlinkIds.putIfAbsent(target.id, () => <String>{}).add(source.id);
      }
    }
  }

  List<EncyclopediaEntry> select(Set<String> ids) =>
      List<EncyclopediaEntry>.unmodifiable(
        entries.where((entry) => ids.contains(entry.id)),
      );

  final outgoingById = <String, List<EncyclopediaEntry>>{};
  final backlinksById = <String, List<EncyclopediaEntry>>{};
  final neighborsById = <String, List<EncyclopediaEntry>>{};
  final outgoingRelationshipsById = <String, List<EntryRelationship>>{};
  final incomingRelationshipsById = <String, List<EntryRelationship>>{};
  final relationshipsById = <String, List<EntryRelationship>>{};
  for (final entry in entries) {
    final outgoing = outgoingIds[entry.id] ?? const <String>{};
    final backlinks = backlinkIds[entry.id] ?? const <String>{};
    outgoingById[entry.id] = select(outgoing);
    backlinksById[entry.id] = select(backlinks);
    neighborsById[entry.id] = select({...outgoing, ...backlinks});
    final outgoingEdges = List<EntryRelationship>.unmodifiable(
      outgoingRelationships[entry.id] ?? const <EntryRelationship>[],
    );
    final incomingEdges = List<EntryRelationship>.unmodifiable(
      incomingRelationships[entry.id] ?? const <EntryRelationship>[],
    );
    outgoingRelationshipsById[entry.id] = outgoingEdges;
    incomingRelationshipsById[entry.id] = incomingEdges;
    relationshipsById[entry.id] = List<EntryRelationship>.unmodifiable([
      ...outgoingEdges,
      ...incomingEdges,
    ]);
  }
  return (
    outgoingById: Map.unmodifiable(outgoingById),
    backlinksById: Map.unmodifiable(backlinksById),
    neighborsById: Map.unmodifiable(neighborsById),
    outgoingRelationshipsById: Map.unmodifiable(outgoingRelationshipsById),
    incomingRelationshipsById: Map.unmodifiable(incomingRelationshipsById),
    relationshipsById: Map.unmodifiable(relationshipsById),
  );
}

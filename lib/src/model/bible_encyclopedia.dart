import 'dart:convert';

import 'package:bible_io_references/bible_io_references.dart';
import 'package:crypto/crypto.dart';

import 'bible_citation.dart';
import 'dataset_identity.dart';
import 'encyclopedia_entry.dart';
import 'encyclopedia_query.dart';
import 'encyclopedia_search_index.dart';
import 'entry_filter.dart';
import 'entry_reference_match.dart';
import 'entry_relationship.dart';
import 'entry_resolution.dart';
import 'entry_type.dart';
import 'model_support.dart';
import 'passage_traversal.dart';
import 'search_hit.dart';
import 'search_result.dart';

/// Legacy low-level collection used internally by the aggregate dataset.
///
/// Applications should depend on the aggregate dataset API instead so entries
/// never become detached from metadata, coverage, and localized descriptors.
@Deprecated('Use BiblePediaDataset')
final class BibleEncyclopedia {
  factory BibleEncyclopedia(
    Iterable<EncyclopediaEntry> entries, {
    DatasetIdentity? identity,
  }) {
    final copiedEntries = immutableList(entries);
    final resolvedIdentity = identity ?? _legacyIdentity(copiedEntries);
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
    final passageIndex = _PassageCitationIndex(copiedEntries);

    return BibleEncyclopedia._(
      copiedEntries,
      Map<String, EncyclopediaEntry>.unmodifiable(entriesById),
      EncyclopediaSearchIndex(copiedEntries, identity: resolvedIdentity),
      graph.outgoingById,
      graph.backlinksById,
      graph.neighborsById,
      graph.outgoingRelationshipsById,
      graph.incomingRelationshipsById,
      graph.relationshipsById,
      passageIndex,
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
    this._passageIndex,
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
  final _PassageCitationIndex _passageIndex;

  int get length => entries.length;
  bool get isEmpty => entries.isEmpty;
  bool get isNotEmpty => entries.isNotEmpty;

  /// Identity used to bind continuation cursors.
  ///
  /// Aggregate datasets supply their declared identity. Direct legacy
  /// construction derives a deterministic identity from the entry content.
  DatasetIdentity get identity => _searchIndex.identity;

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

  /// Resolved relationship edges originating in [id].
  ///
  /// This retains every original link's label and optional kind. Unresolved
  /// links are omitted.
  List<EntryRelationship> outgoingRelationshipsFrom(String id) {
    final canonicalId = _entriesById[id]?.id;
    return canonicalId == null
        ? const <EntryRelationship>[]
        : _outgoingRelationshipsById[canonicalId] ??
              const <EntryRelationship>[];
  }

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

  /// Returns entries whose citations overlap [chapter] in [book].
  ///
  /// Each entry appears at most once and remains in its original manifest
  /// order. Its [EntryReferenceMatch.matchingCitations] contains every matching
  /// citation in source order. When [type] is provided, entries of other types
  /// are excluded.
  List<EntryReferenceMatch> entriesForChapter({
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

    return _passageIndex.forChapter(
      book: book,
      chapter: chapter,
      type: type,
      filter: filter,
    );
  }

  /// Returns entries whose citations overlap any part of [passage].
  ///
  /// Entries and their citations preserve source order and appear only once.
  List<EntryReferenceMatch> entriesForPassage(
    Passage passage, {
    EntryType? type,
    EntryFilter? filter,
  }) {
    return _passageIndex.forPassage(passage, type: type, filter: filter);
  }

  /// Returns entries whose citations include one exact verse.
  List<EntryReferenceMatch> entriesForVerse({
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
  List<EntryReferenceMatch> entriesForVerseReference(
    VerseRef reference, {
    EntryType? type,
    EntryFilter? filter,
  }) =>
      entriesForPassage(VersePassage([reference]), type: type, filter: filter);

  /// Performs a UI-facing search with total count, facets, and pagination.
  SearchResult searchResult(EncyclopediaQuery query) =>
      _searchIndex.searchResult(query);

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is BibleEncyclopedia && listValuesEqual(entries, other.entries);

  @override
  int get hashCode => Object.hashAll(entries);
}

/// Deprecated conveniences for the legacy [BibleEncyclopedia] type.
extension LegacyBibleEncyclopediaApi on BibleEncyclopedia {
  @Deprecated('Use entryById')
  EncyclopediaEntry? findById(String id) => entryById(id);

  @Deprecated('Use entryById')
  EncyclopediaEntry? operator [](String id) => entryById(id);

  @Deprecated('Use entriesOfType')
  List<EncyclopediaEntry> filterByType(EntryType type) => entriesOfType(type);

  @Deprecated('Use searchResult with an EncyclopediaQuery')
  List<EncyclopediaEntry> search(String text) => List.unmodifiable(
    searchResult(
      EncyclopediaQuery(text: text, sort: SearchSort.sourceOrder),
    ).hits.map((hit) => hit.entry),
  );

  @Deprecated('Use searchResult(query).hits')
  List<SearchHit> searchHits(EncyclopediaQuery query) =>
      searchResult(query).hits;

  @Deprecated('Use searchResult')
  SearchResult searchResults(EncyclopediaQuery query) => searchResult(query);

  @Deprecated('Use searchResult(query).hits')
  List<SearchHit> query(EncyclopediaQuery query) => searchResult(query).hits;

  @Deprecated('Use outgoingRelationshipsFrom')
  List<EncyclopediaEntry> outgoingLinksFrom(String id) {
    final canonicalId = _entriesById[id]?.id;
    return canonicalId == null
        ? const <EncyclopediaEntry>[]
        : _outgoingById[canonicalId] ?? const <EncyclopediaEntry>[];
  }

  @Deprecated('Use incomingRelationshipsTo')
  List<EncyclopediaEntry> backlinksTo(String id) {
    final canonicalId = _entriesById[id]?.id;
    return canonicalId == null
        ? const <EncyclopediaEntry>[]
        : _backlinksById[canonicalId] ?? const <EncyclopediaEntry>[];
  }

  @Deprecated('Use relationshipsOf')
  List<EncyclopediaEntry> neighborsOf(String id) {
    final canonicalId = _entriesById[id]?.id;
    return canonicalId == null
        ? const <EncyclopediaEntry>[]
        : _neighborsById[canonicalId] ?? const <EncyclopediaEntry>[];
  }

  @Deprecated('Use outgoingRelationshipsFrom')
  List<EntryRelationship> relationshipsFrom(String id) =>
      outgoingRelationshipsFrom(id);

  @Deprecated('Use incomingRelationshipsTo')
  List<EntryRelationship> relationshipsTo(String id) =>
      incomingRelationshipsTo(id);

  @Deprecated('Use incomingRelationshipsTo')
  List<EntryRelationship> backlinkRelationshipsTo(String id) =>
      incomingRelationshipsTo(id);
}

bool _matchesFilter(
  EncyclopediaEntry entry, {
  required EntryType? type,
  required EntryFilter? filter,
}) => (type == null || entry.type == type) && (filter?.matches(entry) ?? true);

/// Book-keyed citation candidates shared by chapter, passage, and verse
/// queries. Results are regrouped by source indexes to preserve deterministic
/// entry and citation order without scanning every dataset citation.
final class _PassageCitationIndex {
  _PassageCitationIndex(List<EncyclopediaEntry> entries)
    : _byBook = _build(entries);

  final Map<BibleBookEnum, List<_IndexedCitation>> _byBook;

  List<EntryReferenceMatch> forChapter({
    required BibleBookEnum book,
    required int chapter,
    EntryType? type,
    EntryFilter? filter,
  }) => _query(
    books: [book],
    matchesCitation: (citation) =>
        citation.overlapsChapter(book: book, chapter: chapter),
    type: type,
    filter: filter,
  );

  List<EntryReferenceMatch> forPassage(
    Passage passage, {
    EntryType? type,
    EntryFilter? filter,
  }) => _query(
    books: passage.books,
    matchesCitation: (citation) => citation.overlapsPassage(passage),
    type: type,
    filter: filter,
  );

  List<EntryReferenceMatch> _query({
    required Iterable<BibleBookEnum> books,
    required bool Function(BibleCitation citation) matchesCitation,
    required EntryType? type,
    required EntryFilter? filter,
  }) {
    final matchesByEntry = <int, Map<int, _IndexedCitation>>{};
    for (final book in books) {
      for (final indexed in _byBook[book] ?? const <_IndexedCitation>[]) {
        if (!_matchesFilter(indexed.entry, type: type, filter: filter) ||
            !matchesCitation(indexed.citation)) {
          continue;
        }
        matchesByEntry
            .putIfAbsent(indexed.entryIndex, () => <int, _IndexedCitation>{})
            .putIfAbsent(indexed.citationIndex, () => indexed);
      }
    }

    final entryIndexes = matchesByEntry.keys.toList()..sort();
    return List<EntryReferenceMatch>.unmodifiable([
      for (final entryIndex in entryIndexes)
        _matchFor(matchesByEntry[entryIndex]!),
    ]);
  }

  static EntryReferenceMatch _matchFor(
    Map<int, _IndexedCitation> indexedCitations,
  ) {
    final citationIndexes = indexedCitations.keys.toList()..sort();
    final first = indexedCitations[citationIndexes.first]!;
    return EntryReferenceMatch(
      entry: first.entry,
      matchingCitations: [
        for (final index in citationIndexes) indexedCitations[index]!.citation,
      ],
    );
  }

  static Map<BibleBookEnum, List<_IndexedCitation>> _build(
    List<EncyclopediaEntry> entries,
  ) {
    final mutable = <BibleBookEnum, List<_IndexedCitation>>{};
    for (var entryIndex = 0; entryIndex < entries.length; entryIndex++) {
      final entry = entries[entryIndex];
      for (
        var citationIndex = 0;
        citationIndex < entry.bibleReferences.length;
        citationIndex++
      ) {
        final citation = entry.bibleReferences[citationIndex];
        final indexed = _IndexedCitation(
          entryIndex: entryIndex,
          citationIndex: citationIndex,
          entry: entry,
          citation: citation,
        );
        for (final book in citation.books) {
          mutable.putIfAbsent(book, () => <_IndexedCitation>[]).add(indexed);
        }
      }
    }
    return Map<BibleBookEnum, List<_IndexedCitation>>.unmodifiable({
      for (final bucket in mutable.entries)
        bucket.key: List<_IndexedCitation>.unmodifiable(bucket.value),
    });
  }
}

final class _IndexedCitation {
  const _IndexedCitation({
    required this.entryIndex,
    required this.citationIndex,
    required this.entry,
    required this.citation,
  });

  final int entryIndex;
  final int citationIndex;
  final EncyclopediaEntry entry;
  final BibleCitation citation;
}

DatasetIdentity _legacyIdentity(List<EncyclopediaEntry> entries) {
  final digest = sha256.convert(
    utf8.encode(jsonEncode([for (final entry in entries) entry.toJson()])),
  );
  return DatasetIdentity(
    datasetId: 'legacy-bible-encyclopedia',
    languageCode: 'und',
    contentVersion: digest.toString(),
  );
}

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

  final entryOrder = <String, int>{
    for (var index = 0; index < entries.length; index++)
      entries[index].id: index,
  };
  List<EncyclopediaEntry> select(Set<String> ids) {
    final selected = <EncyclopediaEntry>[for (final id in ids) ?entriesById[id]]
      ..sort(
        (left, right) => entryOrder[left.id]!.compareTo(entryOrder[right.id]!),
      );
    return List<EncyclopediaEntry>.unmodifiable(selected);
  }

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

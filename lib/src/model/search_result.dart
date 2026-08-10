import 'entry_type.dart';
import 'encyclopedia_query.dart';
import 'model_support.dart';
import 'search_hit.dart';

/// Facet counts for all matching entries before pagination.
///
/// Counts reflect the text, Bible reference, and every active
/// [EncyclopediaQuery.filter] constraint. They therefore describe the same
/// filtered set as [SearchResult.totalCount], not the whole dataset or only
/// the current page.
final class SearchFacets {
  SearchFacets({
    required Map<EntryType, int> types,
    required Map<String, int> categories,
    required Map<String, int> tags,
  }) : types = Map<EntryType, int>.unmodifiable(types),
       categories = Map<String, int>.unmodifiable(categories),
       tags = Map<String, int>.unmodifiable(tags);

  /// Counts by broad entry type, including zero-count enum values.
  final Map<EntryType, int> types;

  /// Counts by stable category ID.
  final Map<String, int> categories;

  /// Counts by canonical lowercase tag.
  final Map<String, int> tags;

  Map<EntryType, int> get typeCounts => types;
  Map<String, int> get categoryCounts => categories;
  Map<String, int> get tagCounts => tags;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is SearchFacets &&
          _mapsEqual(types, other.types) &&
          _mapsEqual(categories, other.categories) &&
          _mapsEqual(tags, other.tags);

  @override
  int get hashCode =>
      Object.hash(_mapHash(types), _mapHash(categories), _mapHash(tags));
}

/// A complete UI-facing search page and metadata about the filtered result set.
final class SearchResult {
  SearchResult({
    required Iterable<SearchHit> hits,
    required this.totalCount,
    required this.facets,
    required this.offset,
    required this.sort,
    this.nextCursor,
  }) : hits = immutableList(hits) {
    RangeError.checkNotNegative(totalCount, 'totalCount');
    RangeError.checkNotNegative(offset, 'offset');
    if (this.hits.isNotEmpty && offset + this.hits.length > totalCount) {
      throw ArgumentError('the page extends beyond totalCount');
    }
  }

  /// This page of immutable search hits.
  final List<SearchHit> hits;

  /// Number of filtered matches before pagination.
  final int totalCount;

  /// Facets calculated over all [totalCount] matches.
  final SearchFacets facets;

  /// Zero-based offset of [hits] within the ordered matches.
  final int offset;

  /// Ordering applied to this page and its continuation cursor.
  final SearchSort sort;

  /// Opaque cursor for the next page, or `null` when this is the last page.
  final String? nextCursor;

  bool get isEmpty => hits.isEmpty;
  bool get isNotEmpty => hits.isNotEmpty;
  int get length => hits.length;
  bool get hasMore => nextCursor != null;

  Map<EntryType, int> get typeFacets => facets.types;
  Map<String, int> get categoryFacets => facets.categories;
  Map<String, int> get tagFacets => facets.tags;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is SearchResult &&
          listValuesEqual(hits, other.hits) &&
          totalCount == other.totalCount &&
          facets == other.facets &&
          offset == other.offset &&
          sort == other.sort &&
          nextCursor == other.nextCursor;

  @override
  int get hashCode => Object.hash(
    Object.hashAll(hits),
    totalCount,
    facets,
    offset,
    sort,
    nextCursor,
  );
}

int _mapHash<K, V>(Map<K, V> values) => Object.hashAllUnordered(
  values.entries.map((entry) => Object.hash(entry.key, entry.value)),
);

bool _mapsEqual<K, V>(Map<K, V> left, Map<K, V> right) {
  if (left.length != right.length) return false;
  for (final entry in left.entries) {
    if (!right.containsKey(entry.key) || right[entry.key] != entry.value) {
      return false;
    }
  }
  return true;
}

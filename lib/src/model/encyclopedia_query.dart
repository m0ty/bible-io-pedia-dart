import 'package:bible_io_references/bible_io_references.dart';

import 'entry_filter.dart';
import 'entry_type.dart';

/// Deterministic ordering for encyclopedia search results.
enum SearchSort {
  /// Relevance descending, with manifest order as the stable tiebreaker.
  relevance,

  /// Original dataset/manifest order.
  sourceOrder,

  /// Unicode-normalized title ascending.
  titleAscending,

  /// Unicode-normalized title descending.
  titleDescending,
}

/// Structured filters, pagination, and ordering for encyclopedia search.
final class EncyclopediaQuery {
  EncyclopediaQuery({
    String text = '',
    EntryFilter? filter,
    Iterable<EntryType> types = const [],
    Iterable<String> categories = const [],
    Iterable<String> categoryIds = const [],
    Iterable<String> tags = const [],
    TagMatch tagMatch = TagMatch.any,
    Passage? bibleReference,
    Passage? passage,
    this.limit,
    this.offset = 0,
    this.cursor,
    this.sort = SearchSort.relevance,
  }) : text = text.trim().replaceAll(RegExp(r'\s+'), ' '),
       filter = _selectFilter(
         filter,
         types: types,
         categories: categories,
         categoryIds: categoryIds,
         tags: tags,
         tagMatch: tagMatch,
       ),
       bibleReference = _selectBibleReference(bibleReference, passage) {
    final requestedLimit = limit;
    if (requestedLimit != null && requestedLimit <= 0) {
      throw RangeError.range(requestedLimit, 1, null, 'limit');
    }
    RangeError.checkNotNegative(offset, 'offset');
    if (cursor != null) {
      if (offset != 0) {
        throw ArgumentError('offset and cursor cannot both be provided');
      }
      _decodeCursor(cursor!);
    }
  }

  /// User-entered search text. Leading/trailing whitespace is ignored.
  final String text;

  /// Facet constraints shared with chapter and passage queries.
  final EntryFilter filter;

  /// Allowed broad entry types. An empty set allows every type.
  Set<EntryType> get types => filter.types;

  /// Allowed stable, content-defined category IDs.
  Set<String> get categories => filter.categories;

  /// Backward-compatible explicit name for [categories].
  Set<String> get categoryIds => categories;

  /// Normalized tags used to constrain entries.
  Set<String> get tags => filter.tags;

  /// How several [tags] are combined.
  TagMatch get tagMatch => filter.tagMatch;

  /// Optional structured Bible passage that citations must overlap.
  final Passage? bibleReference;

  /// Concise alias for [bibleReference].
  Passage? get passage => bibleReference;

  /// Maximum hits in this page, or `null` for all remaining hits.
  final int? limit;

  /// Zero-based result offset. Cannot be combined with [cursor].
  final int offset;

  /// Opaque continuation cursor returned by a previous search result.
  final String? cursor;

  /// Explicit result ordering.
  final SearchSort sort;

  /// Resolved zero-based start position after applying [cursor].
  int get resolvedOffset => cursor == null ? offset : _decodeCursor(cursor!);

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is EncyclopediaQuery &&
          text == other.text &&
          filter == other.filter &&
          bibleReference == other.bibleReference &&
          limit == other.limit &&
          offset == other.offset &&
          cursor == other.cursor &&
          sort == other.sort;

  @override
  int get hashCode =>
      Object.hash(text, filter, bibleReference, limit, offset, cursor, sort);
}

EntryFilter _selectFilter(
  EntryFilter? filter, {
  required Iterable<EntryType> types,
  required Iterable<String> categories,
  required Iterable<String> categoryIds,
  required Iterable<String> tags,
  required TagMatch tagMatch,
}) {
  final copiedTypes = List<EntryType>.of(types);
  final copiedCategories = List<String>.of(categories);
  final copiedCategoryIds = List<String>.of(categoryIds);
  final copiedTags = List<String>.of(tags);
  if (filter != null) {
    if (copiedTypes.isNotEmpty ||
        copiedCategories.isNotEmpty ||
        copiedCategoryIds.isNotEmpty ||
        copiedTags.isNotEmpty ||
        tagMatch != TagMatch.any) {
      throw ArgumentError(
        'filter cannot be combined with legacy facet parameters',
      );
    }
    return filter;
  }
  return EntryFilter(
    types: copiedTypes,
    categories: copiedCategories,
    categoryIds: copiedCategoryIds,
    tags: copiedTags,
    tagMatch: tagMatch,
  );
}

Passage? _selectBibleReference(Passage? bibleReference, Passage? passage) {
  if (bibleReference != null && passage != null) {
    throw ArgumentError('bibleReference and passage cannot both be provided');
  }
  return bibleReference ?? passage;
}

String encodeSearchCursor(int offset) {
  RangeError.checkNotNegative(offset, 'offset');
  return 'bible-pedia:$offset';
}

int _decodeCursor(String cursor) {
  const prefix = 'bible-pedia:';
  final value = cursor.startsWith(prefix)
      ? int.tryParse(cursor.substring(prefix.length))
      : null;
  if (value == null || value < 0) {
    throw FormatException('invalid encyclopedia search cursor');
  }
  return value;
}

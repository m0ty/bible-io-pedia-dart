import 'dart:convert';

import 'package:bible_io_references/bible_io_references.dart';
import 'package:crypto/crypto.dart';

import 'dataset_identity.dart';
import 'encyclopedia_errors.dart';
import 'entry_filter.dart';
import 'entry_type.dart';
import 'search_normalization.dart';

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

  /// Resolved offset without validating this query or a dataset identity.
  ///
  /// Search implementations must use [resolveOffset] instead. This property
  /// remains only as a compatibility aid for code that displayed page state.
  @Deprecated('Use offset, or let BiblePediaDataset validate the cursor')
  int get resolvedOffset =>
      cursor == null ? offset : _decodeCursor(cursor!).offset;

  /// Validates a continuation cursor against this query and [identity].
  ///
  /// A malformed, modified, or stale cursor throws
  /// [InvalidSearchCursorException].
  int resolveOffset(DatasetIdentity identity) {
    final value = cursor;
    if (value == null) return offset;
    final decoded = _decodeCursor(value);
    if (decoded.identityKey != _identityKey(identity)) {
      throw const InvalidSearchCursorException(
        'search cursor belongs to a different dataset or content release',
      );
    }
    if (decoded.queryKey != _cursorQueryKey) {
      throw const InvalidSearchCursorException(
        'search cursor does not match the current query, filters, or sort',
      );
    }
    return decoded.offset;
  }

  /// Creates an opaque continuation cursor bound to this query and dataset.
  String cursorForOffset(DatasetIdentity identity, int offset) {
    RangeError.checkNotNegative(offset, 'offset');
    final payload = utf8.encode(
      jsonEncode({
        'version': 1,
        'identity': [
          identity.datasetId,
          identity.languageCode,
          identity.contentVersion,
        ],
        'query': _cursorQuery,
        'offset': offset,
      }),
    );
    final digest = sha256.convert(payload).bytes;
    return '$_cursorPrefix${base64Url.encode(payload)}.'
        '${base64Url.encode(digest)}';
  }

  /// Returns a query with selected values replaced.
  ///
  /// Nullable values use explicit reset flags: [clearBibleReference],
  /// [clearLimit], and [clearCursor]. Supplying a new cursor resets the offset
  /// to zero; supplying an offset clears an inherited cursor. Other omitted
  /// values retain their current value.
  EncyclopediaQuery copyWith({
    String? text,
    EntryFilter? filter,
    Passage? bibleReference,
    bool clearBibleReference = false,
    int? limit,
    bool clearLimit = false,
    int? offset,
    String? cursor,
    bool clearCursor = false,
    SearchSort? sort,
  }) {
    if (clearBibleReference && bibleReference != null) {
      throw ArgumentError(
        'bibleReference and clearBibleReference cannot both be provided',
      );
    }
    if (clearLimit && limit != null) {
      throw ArgumentError('limit and clearLimit cannot both be provided');
    }
    if (clearCursor && cursor != null) {
      throw ArgumentError('cursor and clearCursor cannot both be provided');
    }

    final nextCursor = clearCursor
        ? null
        : cursor ?? (offset == null ? this.cursor : null);
    return EncyclopediaQuery(
      text: text ?? this.text,
      filter: filter ?? this.filter,
      bibleReference: clearBibleReference
          ? null
          : bibleReference ?? this.bibleReference,
      limit: clearLimit ? null : limit ?? this.limit,
      offset: cursor == null ? offset ?? this.offset : 0,
      cursor: nextCursor,
      sort: sort ?? this.sort,
    );
  }

  Map<String, Object?> get _cursorQuery => {
    'text': normalizeSearchText(text),
    'types': filter.types.map((value) => value.name).toList()..sort(),
    'categories': filter.categories.toList()..sort(),
    'tags': filter.tags.toList()..sort(),
    'tagMatch': filter.tagMatch.name,
    'bibleReference': bibleReference?.toJson(),
    'sort': sort.name,
  };

  String get _cursorQueryKey => jsonEncode(_cursorQuery);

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

/// Encodes a cursor for custom search implementations.
///
/// Most callers should use [SearchResult.nextCursor] instead.
String encodeSearchCursor(
  int offset, {
  required DatasetIdentity identity,
  required EncyclopediaQuery query,
}) => query.cursorForOffset(identity, offset);

const String _cursorPrefix = 'bible-pedia:v2:';
const int _maximumCursorLength = 16 * 1024;

({int offset, String identityKey, String queryKey}) _decodeCursor(
  String cursor,
) {
  try {
    if (cursor.length > _maximumCursorLength) {
      throw const FormatException('cursor exceeds the maximum encoded size');
    }
    if (!cursor.startsWith(_cursorPrefix)) {
      throw const FormatException('unsupported cursor prefix');
    }
    final encoded = cursor.substring(_cursorPrefix.length).split('.');
    if (encoded.length != 2 || encoded.any((part) => part.isEmpty)) {
      throw const FormatException('invalid cursor envelope');
    }
    final payload = base64Url.decode(base64Url.normalize(encoded[0]));
    final actualDigest = base64Url.decode(base64Url.normalize(encoded[1]));
    final expectedDigest = sha256.convert(payload).bytes;
    if (!_constantTimeEqual(actualDigest, expectedDigest)) {
      throw const FormatException('cursor integrity check failed');
    }

    final decoded = jsonDecode(utf8.decode(payload));
    if (decoded is! Map<String, Object?> || decoded['version'] != 1) {
      throw const FormatException('unsupported cursor payload');
    }
    final offset = decoded['offset'];
    final identity = decoded['identity'];
    final query = decoded['query'];
    if (offset is! int ||
        offset < 0 ||
        identity is! List<Object?> ||
        identity.length != 3 ||
        identity.any((value) => value is! String) ||
        query is! Map<String, Object?>) {
      throw const FormatException('invalid cursor payload');
    }
    return (
      offset: offset,
      identityKey: jsonEncode(identity),
      queryKey: jsonEncode(query),
    );
  } on InvalidSearchCursorException {
    rethrow;
  } on Object {
    throw const InvalidSearchCursorException(
      'search cursor is malformed or failed its integrity check',
    );
  }
}

String _identityKey(DatasetIdentity identity) => jsonEncode([
  identity.datasetId,
  identity.languageCode,
  identity.contentVersion,
]);

bool _constantTimeEqual(List<int> left, List<int> right) {
  if (left.length != right.length) return false;
  var difference = 0;
  for (var index = 0; index < left.length; index++) {
    difference |= left[index] ^ right[index];
  }
  return difference == 0;
}

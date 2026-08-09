import 'entry_type.dart';
import 'pedia_entry_id.dart';

/// Structured filters for a ranked encyclopedia search.
final class EncyclopediaQuery {
  EncyclopediaQuery({
    String text = '',
    Iterable<EntryType> types = const [],
    Iterable<String> categories = const [],
    Iterable<String> categoryIds = const [],
    Iterable<String> tags = const [],
    this.limit,
  }) : text = text.trim().replaceAll(RegExp(r'\s+'), ' '),
       types = Set<EntryType>.unmodifiable(types),
       categories = Set<String>.unmodifiable(
         _validateCategoryIds([...categories, ...categoryIds]),
       ),
       tags = Set<String>.unmodifiable(_normalizeTags(tags)) {
    final requestedLimit = limit;
    if (requestedLimit != null && requestedLimit <= 0) {
      throw RangeError.range(requestedLimit, 1, null, 'limit');
    }
  }

  /// User-entered search text. Leading and trailing whitespace is ignored.
  final String text;

  /// Allowed broad entry types. An empty set allows every type.
  final Set<EntryType> types;

  /// Allowed stable, content-defined category IDs.
  ///
  /// An empty set allows every category. When [types] is also non-empty, an
  /// entry must satisfy both filters.
  final Set<String> categories;

  /// Backward-compatible explicit name for the [categories] filter.
  Set<String> get categoryIds => categories;

  /// Allowed tags, matched case-insensitively. An empty set allows every tag.
  ///
  /// When several tags are supplied, matching any one of them is sufficient.
  final Set<String> tags;

  /// Maximum number of ranked hits, or `null` for every hit.
  final int? limit;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is EncyclopediaQuery &&
          text == other.text &&
          _setsEqual(types, other.types) &&
          _setsEqual(categories, other.categories) &&
          _setsEqual(tags, other.tags) &&
          limit == other.limit;

  @override
  int get hashCode => Object.hash(
    text,
    Object.hashAllUnordered(types),
    Object.hashAllUnordered(categories),
    Object.hashAllUnordered(tags),
    limit,
  );
}

Iterable<String> _validateCategoryIds(Iterable<String> values) sync* {
  for (final value in values) {
    if (!PediaCategoryId.isValid(value)) {
      throw ArgumentError.value(
        value,
        'categoryIds',
        PediaCategoryId.grammarDescription,
      );
    }
    yield value;
  }
}

Iterable<String> _normalizeTags(Iterable<String> values) sync* {
  for (final value in values) {
    final normalized = value.trim().toLowerCase();
    if (normalized.isEmpty) {
      throw ArgumentError.value(value, 'tags', 'must not contain blanks');
    }
    yield normalized;
  }
}

bool _setsEqual<T>(Set<T> left, Set<T> right) =>
    left.length == right.length && left.containsAll(right);

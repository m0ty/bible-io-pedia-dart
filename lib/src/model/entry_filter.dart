import 'encyclopedia_entry.dart';
import 'entry_type.dart';
import 'pedia_entry_id.dart';
import 'search_normalization.dart';

/// How multiple requested tags are combined.
enum TagMatch { any, all }

/// Backward-friendly descriptive alias for [TagMatch].
typedef TagMatchMode = TagMatch;

/// Reusable entry constraints shared by search and Bible-reference queries.
final class EntryFilter {
  EntryFilter({
    Iterable<EntryType> types = const [],
    Iterable<String> categories = const [],
    Iterable<String> categoryIds = const [],
    Iterable<String> tags = const [],
    this.tagMatch = TagMatch.any,
  }) : types = Set<EntryType>.unmodifiable(types),
       categories = Set<String>.unmodifiable(
         _validateCategoryIds([...categories, ...categoryIds]),
       ),
       tags = Set<String>.unmodifiable(_normalizeTags(tags));

  /// Allowed broad entry types. An empty set allows every type.
  final Set<EntryType> types;

  /// Allowed stable category IDs. An empty set allows every category.
  final Set<String> categories;

  /// Backward-compatible explicit name for [categories].
  Set<String> get categoryIds => categories;

  /// Normalized tags used to constrain entries.
  final Set<String> tags;

  /// Whether an entry must contain any or all requested [tags].
  final TagMatch tagMatch;

  /// Descriptive alias for [tagMatch].
  TagMatch get tagMatchMode => tagMatch;

  bool get isEmpty => types.isEmpty && categories.isEmpty && tags.isEmpty;

  /// Whether [entry] satisfies every configured facet constraint.
  bool matches(EncyclopediaEntry entry) {
    if (types.isNotEmpty && !types.contains(entry.type)) return false;
    if (categories.isNotEmpty && !categories.contains(entry.categoryId)) {
      return false;
    }
    if (tags.isEmpty) return true;

    final entryTags = {for (final tag in entry.tags) normalizeFacetText(tag)};
    return switch (tagMatch) {
      TagMatch.any => tags.any(entryTags.contains),
      TagMatch.all => tags.every(entryTags.contains),
    };
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is EntryFilter &&
          _setsEqual(types, other.types) &&
          _setsEqual(categories, other.categories) &&
          _setsEqual(tags, other.tags) &&
          tagMatch == other.tagMatch;

  @override
  int get hashCode => Object.hash(
    Object.hashAllUnordered(types),
    Object.hashAllUnordered(categories),
    Object.hashAllUnordered(tags),
    tagMatch,
  );
}

bool _setsEqual<T>(Set<T> left, Set<T> right) =>
    left.length == right.length && left.containsAll(right);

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
    final normalized = normalizeFacetText(value);
    if (normalized.isEmpty) {
      throw ArgumentError.value(value, 'tags', 'must not contain blanks');
    }
    yield normalized;
  }
}

import 'encyclopedia_entry.dart';

/// The entry field responsible for a text-search match.
enum SearchMatchedField { title, alias, tag, id, description }

/// One ranked result from an [EncyclopediaQuery].
final class SearchHit {
  const SearchHit({
    required this.entry,
    required this.score,
    required this.matchedField,
    required this.snippet,
  });

  final EncyclopediaEntry entry;

  /// Relative relevance score. Larger values rank before smaller values.
  final double score;

  /// Highest-ranking field that matched, or `null` for a filter-only query.
  final SearchMatchedField? matchedField;

  /// Plain-text context suitable for result-list display.
  final String snippet;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is SearchHit &&
          entry == other.entry &&
          score == other.score &&
          matchedField == other.matchedField &&
          snippet == other.snippet;

  @override
  int get hashCode => Object.hash(entry, score, matchedField, snippet);
}

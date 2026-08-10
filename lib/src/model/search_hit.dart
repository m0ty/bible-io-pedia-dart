import 'encyclopedia_entry.dart';
import 'encyclopedia_query.dart';
import 'model_support.dart';

/// The entry field responsible for the displayed text-search match.
enum SearchMatchedField { title, alias, tag, id, description }

/// A half-open UTF-16 range within [SearchHit.snippet].
///
/// These offsets can be passed directly to Dart's `String.substring` and are
/// suitable for splitting a snippet into highlighted Flutter `TextSpan`s.
final class SearchHighlightRange {
  const SearchHighlightRange({required this.start, required this.end})
    : assert(start >= 0),
      assert(end >= start);

  final int start;
  final int end;

  int get length => end - start;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is SearchHighlightRange && start == other.start && end == other.end;

  @override
  int get hashCode => Object.hash(start, end);
}

/// One ranked result from an [EncyclopediaQuery].
final class SearchHit {
  /// Creates a hit without highlight metadata.
  ///
  /// This preserves the original public const constructor. Search engines
  /// that provide ranges should use [SearchHit.highlighted].
  const SearchHit({
    required this.entry,
    required this.score,
    required this.matchedField,
    required this.snippet,
  }) : highlightRanges = const [];

  /// Creates a hit with defensively copied UI highlight ranges.
  SearchHit.highlighted({
    required this.entry,
    required this.score,
    required this.matchedField,
    required this.snippet,
    required Iterable<SearchHighlightRange> highlightRanges,
  }) : highlightRanges = immutableList(highlightRanges) {
    var previousEnd = 0;
    for (final range in this.highlightRanges) {
      if (range.start < 0 ||
          range.end < range.start ||
          range.end > snippet.length) {
        throw RangeError.range(
          range.end,
          range.start,
          snippet.length,
          'highlightRanges',
        );
      }
      if (range.start < previousEnd) {
        throw ArgumentError.value(
          this.highlightRanges,
          'highlightRanges',
          'must be ordered and non-overlapping',
        );
      }
      previousEnd = range.end;
    }
  }

  final EncyclopediaEntry entry;

  /// Relative relevance score. Larger values rank before smaller values.
  final double score;

  /// Highest-ranking displayed field, or `null` for a filter-only query.
  final SearchMatchedField? matchedField;

  /// Plain-text context suitable for result-list display.
  final String snippet;

  /// Non-overlapping match ranges in [snippet], ordered from left to right.
  final List<SearchHighlightRange> highlightRanges;

  /// Concise alias for [highlightRanges].
  List<SearchHighlightRange> get highlights => highlightRanges;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is SearchHit &&
          entry == other.entry &&
          score == other.score &&
          matchedField == other.matchedField &&
          snippet == other.snippet &&
          listValuesEqual(highlightRanges, other.highlightRanges);

  @override
  int get hashCode => Object.hash(
    entry,
    score,
    matchedField,
    snippet,
    Object.hashAll(highlightRanges),
  );
}

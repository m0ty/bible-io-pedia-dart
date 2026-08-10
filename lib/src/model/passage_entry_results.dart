import 'editorial_coverage.dart';
import 'model_support.dart';
import 'passage_entry_match.dart';

/// Passage matches paired with an editorial-coverage summary for the query.
///
/// [coverageSummary] is [CoverageStatus.covered] when every part of the
/// requested passage is declared covered, [CoverageStatus.notCovered] when
/// every part is not covered, and [CoverageStatus.partiallyCovered] for mixed
/// declarations or an explicitly partial declaration.
final class PassageEntryResults {
  PassageEntryResults({
    required Iterable<PassageEntryMatch> matches,
    required this.coverageSummary,
  }) : matches = immutableList(matches);

  final List<PassageEntryMatch> matches;
  final CoverageStatus coverageSummary;

  bool get isEmpty => matches.isEmpty;
  bool get isNotEmpty => matches.isNotEmpty;
  int get length => matches.length;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is PassageEntryResults &&
          coverageSummary == other.coverageSummary &&
          listValuesEqual(matches, other.matches);

  @override
  int get hashCode => Object.hash(coverageSummary, Object.hashAll(matches));
}

import 'editorial_coverage.dart';
import 'entry_reference_match.dart';
import 'model_support.dart';

/// Passage matches paired with an editorial-coverage summary for the query.
///
/// [coverage] is [CoverageStatus.covered] when every part of the
/// requested passage is declared covered, [CoverageStatus.notCovered] when
/// every part is not covered, and [CoverageStatus.partiallyCovered] for mixed
/// declarations or an explicitly partial declaration.
final class PassageEntryResults {
  factory PassageEntryResults({
    required Iterable<EntryReferenceMatch> matches,
    CoverageStatus? coverage,
    @Deprecated('Use coverage') CoverageStatus? coverageSummary,
  }) => PassageEntryResults._(
    matches: immutableList(matches),
    coverage: _resolveCoverage(coverage, coverageSummary),
  );

  const PassageEntryResults._({required this.matches, required this.coverage});

  final List<EntryReferenceMatch> matches;

  /// Editorial coverage summarized across the queried passage.
  final CoverageStatus coverage;

  @Deprecated('Use coverage')
  CoverageStatus get coverageSummary => coverage;

  bool get isEmpty => matches.isEmpty;
  bool get isNotEmpty => matches.isNotEmpty;
  int get length => matches.length;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is PassageEntryResults &&
          coverage == other.coverage &&
          listValuesEqual(matches, other.matches);

  @override
  int get hashCode => Object.hash(coverage, Object.hashAll(matches));
}

CoverageStatus _resolveCoverage(
  CoverageStatus? coverage,
  CoverageStatus? legacyCoverage,
) {
  if (coverage != null &&
      legacyCoverage != null &&
      coverage != legacyCoverage) {
    throw ArgumentError('coverage and coverageSummary must agree');
  }
  return coverage ??
      legacyCoverage ??
      (throw ArgumentError.notNull('coverage'));
}

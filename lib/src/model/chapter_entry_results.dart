import 'editorial_coverage.dart';
import 'entry_reference_match.dart';
import 'model_support.dart';

/// Chapter matches paired with the dataset's explicit editorial coverage.
final class ChapterEntryResults {
  factory ChapterEntryResults({
    required Iterable<EntryReferenceMatch> matches,
    CoverageStatus? coverage,
    @Deprecated('Use coverage') CoverageStatus? coverageStatus,
  }) => ChapterEntryResults._(
    matches: immutableList(matches),
    coverage: _resolveCoverage(coverage, coverageStatus),
  );

  const ChapterEntryResults._({required this.matches, required this.coverage});

  final List<EntryReferenceMatch> matches;

  /// Editorial coverage for the queried chapter.
  final CoverageStatus coverage;

  @Deprecated('Use coverage')
  CoverageStatus get coverageStatus => coverage;

  bool get isEmpty => matches.isEmpty;
  bool get isNotEmpty => matches.isNotEmpty;
  int get length => matches.length;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is ChapterEntryResults &&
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
    throw ArgumentError('coverage and coverageStatus must agree');
  }
  return coverage ??
      legacyCoverage ??
      (throw ArgumentError.notNull('coverage'));
}

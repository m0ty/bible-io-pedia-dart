import 'chapter_entry_match.dart';
import 'editorial_coverage.dart';
import 'model_support.dart';

/// Chapter matches paired with the dataset's explicit editorial coverage.
final class ChapterEntryResults {
  ChapterEntryResults({
    required Iterable<ChapterEntryMatch> matches,
    required this.coverageStatus,
  }) : matches = immutableList(matches);

  final List<ChapterEntryMatch> matches;
  final CoverageStatus coverageStatus;

  bool get isEmpty => matches.isEmpty;
  bool get isNotEmpty => matches.isNotEmpty;
  int get length => matches.length;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is ChapterEntryResults &&
          coverageStatus == other.coverageStatus &&
          listValuesEqual(matches, other.matches);

  @override
  int get hashCode => Object.hash(coverageStatus, Object.hashAll(matches));
}

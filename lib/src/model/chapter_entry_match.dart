import 'bible_citation.dart';
import 'encyclopedia_entry.dart';
import 'model_support.dart';

/// An encyclopedia entry together with the citations that match one chapter.
final class ChapterEntryMatch {
  ChapterEntryMatch({
    required this.entry,
    required Iterable<BibleCitation> matchingCitations,
  }) : matchingCitations = immutableList(matchingCitations) {
    if (this.matchingCitations.isEmpty) {
      throw ArgumentError.value(
        matchingCitations,
        'matchingCitations',
        'must contain at least one citation',
      );
    }
  }

  final EncyclopediaEntry entry;

  /// Citations from [entry], in source order, that overlap the queried chapter.
  final List<BibleCitation> matchingCitations;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is ChapterEntryMatch &&
          entry == other.entry &&
          listValuesEqual(matchingCitations, other.matchingCitations);

  @override
  int get hashCode => Object.hash(entry, Object.hashAll(matchingCitations));
}

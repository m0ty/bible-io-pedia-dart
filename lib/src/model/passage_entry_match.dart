import 'bible_citation.dart';
import 'encyclopedia_entry.dart';
import 'model_support.dart';

/// An entry together with the citations that overlap a queried passage.
final class PassageEntryMatch {
  PassageEntryMatch({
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

  /// Matching citations from [entry], in their original source order.
  final List<BibleCitation> matchingCitations;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is PassageEntryMatch &&
          entry == other.entry &&
          listValuesEqual(matchingCitations, other.matchingCitations);

  @override
  int get hashCode => Object.hash(entry, Object.hashAll(matchingCitations));
}

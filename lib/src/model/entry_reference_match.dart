import 'bible_citation.dart';
import 'encyclopedia_entry.dart';
import 'model_support.dart';

/// An encyclopedia entry and the citations that overlap a reference query.
///
/// Chapter, passage, and verse queries share this result type so consumers can
/// render their evidence without query-specific adapters.
final class EntryReferenceMatch {
  EntryReferenceMatch({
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
      other is EntryReferenceMatch &&
          entry == other.entry &&
          listValuesEqual(matchingCitations, other.matchingCitations);

  @override
  int get hashCode => Object.hash(entry, Object.hashAll(matchingCitations));
}

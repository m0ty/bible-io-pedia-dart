import 'package:bible_io_references/bible_io_references.dart';

import 'model_support.dart';

/// A Bible passage together with the exact text used in the source note.
final class BibleCitation {
  BibleCitation({required String sourceText, required this.passage})
    : sourceText = requireNonBlankArgument(sourceText, 'sourceText');

  /// Parses [sourceText] while preserving it verbatim for display and auditing.
  factory BibleCitation.parse(String sourceText) =>
      BibleCitation(sourceText: sourceText, passage: Passage.parse(sourceText));

  factory BibleCitation.fromJson(Map<String, Object?> json) {
    final sourceText = readRequiredString(json, 'sourceText');
    final passageJson = readRequiredObject(json, 'passage');

    try {
      return BibleCitation(
        sourceText: sourceText,
        passage: Passage.fromJson(passageJson),
      );
    } on FormatException catch (error) {
      throw FormatException('"passage" is invalid: ${error.message}');
    } on ArgumentError catch (error) {
      throw FormatException('"passage" is invalid: ${error.message}');
    }
  }

  /// Original display/audit text. [passage] is the authoritative structure.
  final String sourceText;

  /// Authoritative parsed value used for navigation and serialization.
  final Passage passage;

  Map<String, Object?> toJson() => {
    'sourceText': sourceText,
    'passage': passage.toJson(),
  };

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is BibleCitation &&
          sourceText == other.sourceText &&
          passage == other.passage;

  @override
  int get hashCode => Object.hash(sourceText, passage);

  @override
  String toString() => sourceText;
}

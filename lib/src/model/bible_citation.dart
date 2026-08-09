import 'package:bible_io_references/bible_io_references.dart';

import 'model_support.dart';

/// Editorial significance of a citation within an encyclopedia entry.
enum CitationRole {
  /// A curated passage that is central to the entry.
  keyPassage,

  /// An ordinary occurrence or mention.
  mention,

  /// A passage that defines or directly explains the subject.
  definition,

  /// Supporting historical or literary context.
  background;

  static CitationRole fromJson(Object? value) {
    if (value is! String || value.trim().isEmpty) {
      throw const FormatException('citation role must be a non-empty string');
    }
    for (final role in values) {
      if (role.name == value) return role;
    }
    throw FormatException(
      'unsupported citation role "$value"; expected one of '
      '${values.map((role) => role.name).join(', ')}',
    );
  }

  String toJson() => name;
}

/// A Bible passage together with the exact text used in the source note.
final class BibleCitation {
  BibleCitation({
    required String sourceText,
    required this.passage,
    this.role = CitationRole.mention,
  }) : sourceText = requireNonBlankArgument(sourceText, 'sourceText');

  /// Parses [sourceText] while preserving it verbatim for display and auditing.
  factory BibleCitation.parse(String sourceText) =>
      BibleCitation(sourceText: sourceText, passage: Passage.parse(sourceText));

  factory BibleCitation.fromJson(Map<String, Object?> json) {
    final sourceText = readRequiredString(json, 'sourceText');
    final passageJson = readRequiredObject(json, 'passage');
    final Passage passage;
    try {
      passage = Passage.fromJson(passageJson);
    } on FormatException catch (error) {
      throw FormatException('"passage" is invalid: ${error.message}');
    } on ArgumentError catch (error) {
      throw FormatException('"passage" is invalid: ${error.message}');
    }

    final CitationRole role;
    try {
      role = json.containsKey('role')
          ? CitationRole.fromJson(json['role'])
          : CitationRole.mention;
    } on FormatException catch (error) {
      throw FormatException('"role" is invalid: ${error.message}');
    }
    return BibleCitation(sourceText: sourceText, passage: passage, role: role);
  }

  /// Original display/audit text. [passage] is the authoritative structure.
  final String sourceText;

  /// Authoritative parsed value used for navigation and serialization.
  final Passage passage;

  /// Editorial significance used to rank and group references.
  final CitationRole role;

  Map<String, Object?> toJson() => {
    'sourceText': sourceText,
    'passage': passage.toJson(),
    'role': role.toJson(),
  };

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is BibleCitation &&
          sourceText == other.sourceText &&
          passage == other.passage &&
          role == other.role;

  @override
  int get hashCode => Object.hash(sourceText, passage, role);

  @override
  String toString() => sourceText;
}

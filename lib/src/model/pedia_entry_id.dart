/// A stable, URL-safe identifier for an encyclopedia entry.
///
/// IDs are lowercase ASCII path segments separated by `/`. Each segment may
/// contain letters, numbers, and single hyphens, but must start and end with a
/// letter or number. Examples include `person/abraham` and `twelve-tribes`.
final class PediaEntryId implements Comparable<PediaEntryId> {
  factory PediaEntryId(String value) {
    if (!isValid(value)) {
      throw ArgumentError.value(value, 'value', grammarDescription);
    }
    return PediaEntryId._(value);
  }

  const PediaEntryId._(this.value);

  /// A short description of the accepted ID grammar.
  static const String grammarDescription =
      'must contain lowercase ASCII letters or numbers in hyphen-separated '
      'segments, optionally separated by forward slashes';

  /// Description of the broader lookup-key grammar accepted for old IDs.
  static const String legacyGrammarDescription =
      'must be a trimmed, non-empty historical ID without control characters '
      'and no longer than 512 characters';

  static final RegExp _pattern = RegExp(
    r'^[a-z0-9]+(?:-[a-z0-9]+)*(?:/[a-z0-9]+(?:-[a-z0-9]+)*)*$',
  );

  /// Whether [value] uses the canonical entry-ID grammar.
  static bool isValid(String value) => _pattern.hasMatch(value);

  /// Whether [value] is safe to retain as a redirect from an older schema.
  ///
  /// Historical versions accepted arbitrary non-blank strings. Redirects use
  /// this broader grammar because they are lookup keys only, never paths.
  static bool isValidLegacy(String value) =>
      value.isNotEmpty &&
      value.length <= 512 &&
      value == value.trim() &&
      !_controlCharacters.hasMatch(value);

  static final RegExp _controlCharacters = RegExp(r'[\x00-\x1f\x7f]');

  final String value;

  String toJson() => value;

  @override
  int compareTo(PediaEntryId other) => value.compareTo(other.value);

  @override
  String toString() => value;

  @override
  bool operator ==(Object other) =>
      identical(this, other) || other is PediaEntryId && value == other.value;

  @override
  int get hashCode => value.hashCode;
}

/// A stable slug used to group entries into an editorial category.
final class PediaCategoryId implements Comparable<PediaCategoryId> {
  factory PediaCategoryId(String value) {
    if (!isValid(value)) {
      throw ArgumentError.value(value, 'value', grammarDescription);
    }
    return PediaCategoryId._(value);
  }

  const PediaCategoryId._(this.value);

  static const String grammarDescription =
      'must contain lowercase ASCII letters or numbers separated by single '
      'hyphens';

  static final RegExp _pattern = RegExp(r'^[a-z0-9]+(?:-[a-z0-9]+)*$');

  static bool isValid(String value) => _pattern.hasMatch(value);

  final String value;

  String toJson() => value;

  @override
  int compareTo(PediaCategoryId other) => value.compareTo(other.value);

  @override
  String toString() => value;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is PediaCategoryId && value == other.value;

  @override
  int get hashCode => value.hashCode;
}

/// A stable slug identifying one dataset-defined relationship meaning.
///
/// Relationship-kind IDs deliberately use the same URL-safe slug grammar as
/// category IDs, while remaining a distinct type so the two namespaces cannot
/// be mixed accidentally.
final class PediaRelationshipKindId
    implements Comparable<PediaRelationshipKindId> {
  factory PediaRelationshipKindId(String value) {
    if (!isValid(value)) {
      throw ArgumentError.value(value, 'value', grammarDescription);
    }
    return PediaRelationshipKindId._(value);
  }

  const PediaRelationshipKindId._(this.value);

  static const String grammarDescription =
      'must contain lowercase ASCII letters or numbers separated by single '
      'hyphens';

  static final RegExp _pattern = RegExp(r'^[a-z0-9]+(?:-[a-z0-9]+)*$');

  static bool isValid(String value) => _pattern.hasMatch(value);

  final String value;

  String toJson() => value;

  @override
  int compareTo(PediaRelationshipKindId other) => value.compareTo(other.value);

  @override
  String toString() => value;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is PediaRelationshipKindId && value == other.value;

  @override
  int get hashCode => value.hashCode;
}

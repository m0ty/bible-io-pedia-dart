import 'entry_relationship.dart';
import 'model_support.dart';
import 'pedia_entry_id.dart';

/// Localized presentation metadata for one stable relationship meaning.
///
/// An authored relationship keeps its original [id] regardless of which end
/// is being viewed. [outgoingLabel] describes its target from the source
/// entry, while [incomingLabel] describes its source from the target entry.
/// [inverseKindId] optionally identifies the semantic kind used for that
/// reverse view (for example, `parent` may have inverse kind `child`).
final class RelationshipKindDescriptor {
  RelationshipKindDescriptor({
    required String id,
    required String outgoingLabel,
    required String incomingLabel,
    String? inverseKindId,
    this.description,
  }) : pediaRelationshipKindId = _requireRelationshipKindId(id, 'id'),
       outgoingLabel = requireNonBlankArgument(outgoingLabel, 'outgoingLabel'),
       incomingLabel = requireNonBlankArgument(incomingLabel, 'incomingLabel'),
       inversePediaRelationshipKindId = inverseKindId == null
           ? null
           : _requireRelationshipKindId(inverseKindId, 'inverseKindId') {
    if (description != null && description!.trim().isEmpty) {
      throw ArgumentError.value(
        description,
        'description',
        'must not be blank when provided',
      );
    }
  }

  factory RelationshipKindDescriptor.fromJson(Map<String, Object?> json) {
    try {
      return RelationshipKindDescriptor(
        id: readRequiredString(json, 'id'),
        outgoingLabel: readRequiredString(json, 'outgoingLabel'),
        incomingLabel: readRequiredString(json, 'incomingLabel'),
        inverseKindId: readOptionalString(json, 'inverseKindId'),
        description: readOptionalString(json, 'description'),
      );
    } on ArgumentError catch (error) {
      throw FormatException(
        'invalid relationship-kind descriptor: ${error.message}',
      );
    }
  }

  final PediaRelationshipKindId pediaRelationshipKindId;

  /// Stable relationship-kind ID retained as a string for JSON and UI use.
  String get id => pediaRelationshipKindId.value;

  /// Localized label shown for a relationship viewed from its source.
  final String outgoingLabel;

  /// Localized label shown for a relationship viewed from its target.
  final String incomingLabel;

  /// Typed inverse-kind identity, when the reverse relationship has one.
  final PediaRelationshipKindId? inversePediaRelationshipKindId;

  /// Stable kind ID used when this relationship is viewed in reverse.
  String? get inverseKindId => inversePediaRelationshipKindId?.value;

  /// Optional localized explanation for authoring tools and rich UIs.
  final String? description;

  /// Returns the localized label appropriate for [direction].
  String labelForDirection(EntryRelationshipDirection direction) =>
      direction == EntryRelationshipDirection.outgoing
      ? outgoingLabel
      : incomingLabel;

  /// Returns the semantic kind appropriate for [direction].
  ///
  /// The authored [id] remains the fallback when no inverse kind is declared.
  String kindForDirection(EntryRelationshipDirection direction) =>
      direction == EntryRelationshipDirection.incoming
      ? inverseKindId ?? id
      : id;

  Map<String, Object?> toJson() => {
    'id': id,
    'outgoingLabel': outgoingLabel,
    'incomingLabel': incomingLabel,
    if (inverseKindId != null) 'inverseKindId': inverseKindId,
    if (description != null) 'description': description,
  };

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is RelationshipKindDescriptor &&
          id == other.id &&
          outgoingLabel == other.outgoingLabel &&
          incomingLabel == other.incomingLabel &&
          inverseKindId == other.inverseKindId &&
          description == other.description;

  @override
  int get hashCode =>
      Object.hash(id, outgoingLabel, incomingLabel, inverseKindId, description);
}

PediaRelationshipKindId _requireRelationshipKindId(
  String value,
  String argumentName,
) {
  if (!PediaRelationshipKindId.isValid(value)) {
    throw ArgumentError.value(
      value,
      argumentName,
      PediaRelationshipKindId.grammarDescription,
    );
  }
  return PediaRelationshipKindId(value);
}

import 'encyclopedia_entry.dart';
import 'model_support.dart';

/// The direction of a relationship relative to the entry being queried.
enum EntryRelationshipDirection {
  /// The queried entry contains the originating link.
  outgoing,

  /// Another entry contains a link to the queried entry.
  incoming,
}

/// A resolved relationship edge between two encyclopedia entries.
///
/// [source] is always the entry that contains the original structured link,
/// and [target] is its resolved destination. [direction] describes the edge
/// relative to the entry passed to the relationship query.
final class EntryRelationship {
  EntryRelationship({
    required this.source,
    required this.target,
    required String label,
    String? kind,
    required this.direction,
  }) : label = requireNonBlankArgument(label, 'label'),
       kind = kind == null ? null : requireNonBlankArgument(kind, 'kind');

  /// The entry containing the original link.
  final EncyclopediaEntry source;

  /// The resolved destination of the original link.
  final EncyclopediaEntry target;

  /// The content-defined display label from the original link.
  final String label;

  /// An optional content-defined relationship kind, such as `parent`.
  final String? kind;

  /// The edge direction relative to the entry being queried.
  final EntryRelationshipDirection direction;

  /// The entry on the other end of the edge relative to the query.
  EncyclopediaEntry get relatedEntry =>
      direction == EntryRelationshipDirection.outgoing ? target : source;

  /// Returns the same edge viewed from the other endpoint.
  EntryRelationship reversed() => EntryRelationship(
    source: source,
    target: target,
    label: label,
    kind: kind,
    direction: direction == EntryRelationshipDirection.outgoing
        ? EntryRelationshipDirection.incoming
        : EntryRelationshipDirection.outgoing,
  );

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is EntryRelationship &&
          source == other.source &&
          target == other.target &&
          label == other.label &&
          kind == other.kind &&
          direction == other.direction;

  @override
  int get hashCode => Object.hash(source, target, label, kind, direction);
}

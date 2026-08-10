import 'encyclopedia_entry.dart';

/// Describes how an encyclopedia entry ID was resolved.
enum EntryResolutionKind {
  /// [EntryResolution.requestedId] is the entry's current canonical ID.
  canonical,

  /// [EntryResolution.requestedId] is a historical ID for the entry.
  legacyRedirect,

  /// No canonical or historical ID matched [EntryResolution.requestedId].
  missing,
}

/// The result of resolving a canonical or historical encyclopedia entry ID.
///
/// Callers can use [kind] to distinguish a direct match from a redirect and
/// migrate stored history or deep links to [canonicalId]. A missing result
/// keeps the original [requestedId] but has no [entry] or [canonicalId].
final class EntryResolution {
  const EntryResolution._({
    required this.requestedId,
    required this.kind,
    required this.entry,
  });

  /// Creates a result for a current canonical ID.
  factory EntryResolution.canonical({
    required String requestedId,
    required EncyclopediaEntry entry,
  }) => EntryResolution._(
    requestedId: requestedId,
    kind: EntryResolutionKind.canonical,
    entry: entry,
  );

  /// Creates a result for a historical ID that redirects to [entry].
  factory EntryResolution.legacyRedirect({
    required String requestedId,
    required EncyclopediaEntry entry,
  }) => EntryResolution._(
    requestedId: requestedId,
    kind: EntryResolutionKind.legacyRedirect,
    entry: entry,
  );

  /// Creates a result for an ID that is not present in the dataset.
  factory EntryResolution.missing(String requestedId) => EntryResolution._(
    requestedId: requestedId,
    kind: EntryResolutionKind.missing,
    entry: null,
  );

  /// The ID supplied by the caller, retained exactly as provided.
  final String requestedId;

  /// Whether the ID was canonical, historical, or absent.
  final EntryResolutionKind kind;

  /// The resolved entry, or `null` when [kind] is
  /// [EntryResolutionKind.missing].
  final EncyclopediaEntry? entry;

  /// The current canonical ID, or `null` when no entry was found.
  String? get canonicalId => entry?.id;

  /// Whether [entry] was found.
  bool get isResolved => entry != null;

  /// Whether the caller should replace [requestedId] with [canonicalId].
  bool get isRedirect => kind == EntryResolutionKind.legacyRedirect;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is EntryResolution &&
          requestedId == other.requestedId &&
          kind == other.kind &&
          entry == other.entry;

  @override
  int get hashCode => Object.hash(requestedId, kind, entry);
}

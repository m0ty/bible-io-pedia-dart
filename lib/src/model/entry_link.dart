import 'model_support.dart';
import 'pedia_entry_id.dart';

/// A link found in an entry, optionally resolved to another encyclopedia item.
final class EntryLink {
  EntryLink({
    required String target,
    required String label,
    String? entryId,
    String? kind,
  }) : target = requireNonBlankArgument(target, 'target'),
       label = requireNonBlankArgument(label, 'label'),
       entryId = entryId == null ? null : _requireLookupId(entryId, 'entryId'),
       kind = kind == null ? null : requireNonBlankArgument(kind, 'kind');

  factory EntryLink.fromJson(Map<String, Object?> json) {
    final entryId = readOptionalString(json, 'entryId');
    if (entryId != null && !PediaEntryId.isValidLegacy(entryId)) {
      throw FormatException(
        '"entryId" ${PediaEntryId.legacyGrammarDescription}',
      );
    }
    return EntryLink(
      target: readRequiredString(json, 'target'),
      label: readRequiredString(json, 'label'),
      entryId: entryId,
      kind: readOptionalString(json, 'kind'),
    );
  }

  final String target;
  final String label;
  final String? entryId;

  /// Optional content-defined relationship semantics, such as `parent`.
  final String? kind;

  Map<String, Object?> toJson() => {
    'target': target,
    'label': label,
    'entryId': ?entryId,
    'kind': ?kind,
  };

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is EntryLink &&
          target == other.target &&
          label == other.label &&
          entryId == other.entryId &&
          kind == other.kind;

  @override
  int get hashCode => Object.hash(target, label, entryId, kind);
}

String _requireLookupId(String value, String argumentName) {
  if (!PediaEntryId.isValidLegacy(value)) {
    throw ArgumentError.value(
      value,
      argumentName,
      PediaEntryId.legacyGrammarDescription,
    );
  }
  return value;
}

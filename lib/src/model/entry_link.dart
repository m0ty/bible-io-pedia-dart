import 'model_support.dart';

/// A link found in an entry, optionally resolved to another encyclopedia item.
final class EntryLink {
  EntryLink({required String target, required String label, String? entryId})
    : target = requireNonBlankArgument(target, 'target'),
      label = requireNonBlankArgument(label, 'label'),
      entryId = entryId == null
          ? null
          : requireNonBlankArgument(entryId, 'entryId');

  factory EntryLink.fromJson(Map<String, Object?> json) => EntryLink(
    target: readRequiredString(json, 'target'),
    label: readRequiredString(json, 'label'),
    entryId: readOptionalString(json, 'entryId'),
  );

  final String target;
  final String label;
  final String? entryId;

  Map<String, Object?> toJson() => {
    'target': target,
    'label': label,
    'entryId': ?entryId,
  };

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is EntryLink &&
          target == other.target &&
          label == other.label &&
          entryId == other.entryId;

  @override
  int get hashCode => Object.hash(target, label, entryId);
}

import 'bible_pedia_dataset.dart';
import 'entry_resolution.dart';
import 'pedia_entry_id.dart';

/// A validated canonical `entry://` deep link.
///
/// The URI payload must be a canonical [PediaEntryId]. Encoded separators,
/// query parameters, fragments, credentials, and legacy free-form IDs are
/// deliberately rejected. Legacy IDs can still be resolved directly through
/// [BiblePediaDataset.resolveEntry] during history migration.
final class PediaEntryUri {
  /// Creates a deep link for a canonical encyclopedia [entryId].
  factory PediaEntryUri.fromEntryId(String entryId) =>
      PediaEntryUri._(PediaEntryId(entryId));

  const PediaEntryUri._(this.pediaId);

  /// Parses the package's exact, safe `entry://<canonical-id>` spelling.
  factory PediaEntryUri.parse(String source) {
    const prefix = 'entry://';
    if (!source.startsWith(prefix)) {
      throw FormatException('entry URI must start with "$prefix"', source);
    }
    final entryId = source.substring(prefix.length);
    if (!PediaEntryId.isValid(entryId)) {
      throw FormatException(
        'entry URI payload ${PediaEntryId.grammarDescription}',
        source,
        prefix.length,
      );
    }
    return PediaEntryUri.fromEntryId(entryId);
  }

  /// Parses an already structured URI using the same strict contract.
  factory PediaEntryUri.fromUri(Uri uri) => PediaEntryUri.parse(uri.toString());

  /// Parses a String or [Uri], returning `null` for malformed or unsafe input.
  static PediaEntryUri? tryParse(Object? source) {
    try {
      return switch (source) {
        String value => PediaEntryUri.parse(value),
        Uri value => PediaEntryUri.fromUri(value),
        _ => null,
      };
    } on FormatException {
      return null;
    } on ArgumentError {
      return null;
    }
  }

  final PediaEntryId pediaId;

  String get entryId => pediaId.value;

  Uri get uri => Uri.parse(toString());

  /// Resolves this deep link against the same dataset used by the UI.
  EntryResolution resolve(BiblePediaDataset dataset) =>
      dataset.resolveEntry(entryId);

  @override
  String toString() => 'entry://$entryId';

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is PediaEntryUri && pediaId == other.pediaId;

  @override
  int get hashCode => pediaId.hashCode;
}

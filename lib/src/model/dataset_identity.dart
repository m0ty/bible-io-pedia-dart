/// Stable identity for one concrete Bible Pedia content release.
///
/// Search cursors bind to this value so a continuation from one dataset,
/// language, or content version cannot be reused against another.
final class DatasetIdentity {
  DatasetIdentity({
    required String datasetId,
    required String languageCode,
    required String contentVersion,
  }) : datasetId = _validateDatasetId(datasetId),
       languageCode = _normalizeLanguageCode(languageCode),
       contentVersion = _validateContentVersion(contentVersion);

  /// Stable identity shared by releases and translations of the dataset.
  final String datasetId;

  /// Lowercase content language code.
  final String languageCode;

  /// Caller-controlled content revision identifier.
  final String contentVersion;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is DatasetIdentity &&
          datasetId == other.datasetId &&
          languageCode == other.languageCode &&
          contentVersion == other.contentVersion;

  @override
  int get hashCode => Object.hash(datasetId, languageCode, contentVersion);

  @override
  String toString() => '$datasetId/$languageCode@$contentVersion';
}

String _normalizeLanguageCode(String value) {
  final normalized = value.trim().toLowerCase();
  if (!_languageCodePattern.hasMatch(normalized)) {
    throw ArgumentError.value(
      value,
      'languageCode',
      'must be a BCP-47-style language code such as "en", "he", '
          '"en-us", or "und"',
    );
  }
  return normalized;
}

String _validateContentVersion(String value) {
  if (value != value.trim() || !_contentVersionPattern.hasMatch(value)) {
    throw ArgumentError.value(
      value,
      'contentVersion',
      'must be a non-blank version identifier containing only letters, '
          'numbers, dots, underscores, plus signs, and hyphens',
    );
  }
  return value;
}

String _validateDatasetId(String value) {
  if (value != value.trim() || !_datasetIdPattern.hasMatch(value)) {
    throw ArgumentError.value(
      value,
      'datasetId',
      'must start with a lowercase letter or number and contain only '
          'lowercase letters, numbers, dots, underscores, and hyphens',
    );
  }
  return value;
}

final RegExp _languageCodePattern = RegExp(
  r'^(?:[a-z]{2,3}|und)(?:-[a-z0-9]{2,8})*$',
);
final RegExp _contentVersionPattern = RegExp(
  r'^[A-Za-z0-9]+(?:[._+-][A-Za-z0-9]+)*$',
);
final RegExp _datasetIdPattern = RegExp(r'^[a-z0-9][a-z0-9._-]*$');

import 'model_support.dart';

/// Identifies the generator and source revisions used to build a bundle.
final class BundleProvenance {
  BundleProvenance({
    required String generatorName,
    required String generatorVersion,
    this.generatorRevision,
    this.sourceRevision,
  }) : generatorName = requireNonBlankArgument(generatorName, 'generatorName'),
       generatorVersion = requireNonBlankArgument(
         generatorVersion,
         'generatorVersion',
       ) {
    _validateOptional(generatorRevision, 'generatorRevision');
    _validateOptional(sourceRevision, 'sourceRevision');
  }

  factory BundleProvenance.fromJson(Map<String, Object?> json) {
    try {
      return BundleProvenance(
        generatorName: readRequiredString(json, 'generatorName'),
        generatorVersion: readRequiredString(json, 'generatorVersion'),
        generatorRevision: readOptionalString(json, 'generatorRevision'),
        sourceRevision: readOptionalString(json, 'sourceRevision'),
      );
    } on ArgumentError catch (error) {
      throw FormatException('invalid bundle provenance: ${error.message}');
    }
  }

  factory BundleProvenance.unspecified() => BundleProvenance(
    generatorName: 'bible_pedia_dart',
    generatorVersion: 'unspecified',
  );

  final String generatorName;
  final String generatorVersion;
  final String? generatorRevision;
  final String? sourceRevision;

  Map<String, Object?> toJson() => {
    'generatorName': generatorName,
    'generatorVersion': generatorVersion,
    if (generatorRevision != null) 'generatorRevision': generatorRevision,
    if (sourceRevision != null) 'sourceRevision': sourceRevision,
  };

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is BundleProvenance &&
          generatorName == other.generatorName &&
          generatorVersion == other.generatorVersion &&
          generatorRevision == other.generatorRevision &&
          sourceRevision == other.sourceRevision;

  @override
  int get hashCode => Object.hash(
    generatorName,
    generatorVersion,
    generatorRevision,
    sourceRevision,
  );
}

/// Licensing and display attribution carried with runtime content.
final class ContentRights {
  ContentRights({required String license, required String attribution})
    : license = requireNonBlankArgument(license, 'license'),
      attribution = requireNonBlankArgument(attribution, 'attribution');

  factory ContentRights.fromJson(Map<String, Object?> json) {
    try {
      return ContentRights(
        license: readRequiredString(json, 'license'),
        attribution: readRequiredString(json, 'attribution'),
      );
    } on ArgumentError catch (error) {
      throw FormatException('invalid content rights: ${error.message}');
    }
  }

  factory ContentRights.unspecified() => ContentRights(
    license: 'NOASSERTION',
    attribution: 'Attribution not supplied',
  );

  final String license;
  final String attribution;

  Map<String, Object?> toJson() => {
    'license': license,
    'attribution': attribution,
  };

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is ContentRights &&
          license == other.license &&
          attribution == other.attribution;

  @override
  int get hashCode => Object.hash(license, attribution);
}

void _validateOptional(String? value, String argumentName) {
  if (value != null && value.trim().isEmpty) {
    throw ArgumentError.value(
      value,
      argumentName,
      'must not be blank when provided',
    );
  }
}

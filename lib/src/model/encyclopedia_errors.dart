/// Common contract for typed bundle and repository load failures.
abstract interface class EncyclopediaLoadException implements Exception {
  String get message;

  /// Whether retrying the same operation could reasonably succeed.
  bool get isRetryable;
}

/// A bundle, manifest, or entry uses a schema this package cannot read.
final class UnsupportedEncyclopediaSchemaException extends FormatException
    implements EncyclopediaLoadException {
  UnsupportedEncyclopediaSchemaException({
    required this.artifact,
    required this.actualVersion,
    required this.supportedVersion,
  }) : super(
         'unsupported $artifact "schemaVersion" $actualVersion; '
         'expected $supportedVersion',
       );

  final String artifact;
  final int actualVersion;
  final int supportedVersion;

  @override
  bool get isRetryable => false;
}

/// Structurally invalid or corrupt encyclopedia content.
final class InvalidEncyclopediaContentException extends FormatException
    implements EncyclopediaLoadException {
  InvalidEncyclopediaContentException(
    String message, {
    this.artifact,
    this.cause,
    Object? source,
    int? offset,
  }) : super(message, source, offset);

  final String? artifact;
  final Object? cause;

  @override
  bool get isRetryable => false;
}

/// An I/O failure while accessing an encyclopedia repository.
final class EncyclopediaRepositoryException
    implements EncyclopediaLoadException {
  const EncyclopediaRepositoryException({
    required this.message,
    required this.operation,
    this.path,
    this.cause,
  });

  @override
  final String message;

  final String operation;
  final String? path;
  final Object? cause;

  @override
  bool get isRetryable => true;

  @override
  String toString() => 'EncyclopediaRepositoryException: $message';
}

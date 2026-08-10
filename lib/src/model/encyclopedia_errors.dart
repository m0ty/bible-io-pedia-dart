/// Stable, machine-readable failure classifications for consumers.
///
/// Enum names are part of the public API and may be persisted in telemetry or
/// mapped to localized UI messages. Human-readable exception messages remain
/// diagnostic details rather than control-flow contracts.
enum BiblePediaErrorCode {
  unsupportedSchema,
  invalidContent,
  repositoryNotFound,
  repositoryPermissionDenied,
  repositoryIo,
  invalidSearchCursor,
  resourceNotFound,
  resourceIo,
  resourceIntegrity,
  resourceTooLarge,
  resourcePolicy,
}

/// A malformed, modified, or context-incompatible search continuation.
///
/// This is deliberately non-retryable: consumers should restart pagination
/// from offset zero with the current query instead of retrying the cursor.
final class InvalidSearchCursorException implements Exception {
  const InvalidSearchCursorException(this.message);

  final String message;

  BiblePediaErrorCode get code => BiblePediaErrorCode.invalidSearchCursor;

  bool get isRetryable => false;

  @override
  String toString() => 'InvalidSearchCursorException: $message';
}

/// Common contract for typed bundle and repository load failures.
abstract interface class EncyclopediaLoadException implements Exception {
  BiblePediaErrorCode get code;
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
  BiblePediaErrorCode get code => BiblePediaErrorCode.unsupportedSchema;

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
  BiblePediaErrorCode get code => BiblePediaErrorCode.invalidContent;

  @override
  bool get isRetryable => false;
}

/// An I/O failure while accessing an encyclopedia repository.
final class EncyclopediaRepositoryException
    implements EncyclopediaLoadException {
  const EncyclopediaRepositoryException({
    required this.message,
    required this.operation,
    this.code = BiblePediaErrorCode.repositoryIo,
    this.path,
    this.cause,
  }) : assert(
         code == BiblePediaErrorCode.repositoryNotFound ||
             code == BiblePediaErrorCode.repositoryPermissionDenied ||
             code == BiblePediaErrorCode.repositoryIo,
       );

  /// Converts a platform OS error number into a stable repository category.
  factory EncyclopediaRepositoryException.fromOsError({
    required String message,
    required String operation,
    required int? osErrorCode,
    String? path,
    Object? cause,
  }) => EncyclopediaRepositoryException(
    message: message,
    operation: operation,
    code: _repositoryCode(osErrorCode),
    path: path,
    cause: cause,
  );

  @override
  final String message;

  final String operation;
  @override
  final BiblePediaErrorCode code;
  final String? path;
  final Object? cause;

  @override
  bool get isRetryable => code == BiblePediaErrorCode.repositoryIo;

  @override
  String toString() => 'EncyclopediaRepositoryException: $message';
}

/// A declared artifact resource could not be loaded under its safety policy.
final class BiblePediaResourceException implements EncyclopediaLoadException {
  const BiblePediaResourceException({
    required this.code,
    required this.message,
    this.uri,
    this.cause,
    this.isRetryable = false,
  }) : assert(
         code == BiblePediaErrorCode.resourceNotFound ||
             code == BiblePediaErrorCode.resourceIo ||
             code == BiblePediaErrorCode.resourceIntegrity ||
             code == BiblePediaErrorCode.resourceTooLarge ||
             code == BiblePediaErrorCode.resourcePolicy,
       );

  @override
  final BiblePediaErrorCode code;

  @override
  final String message;

  /// Logical resource URI, when resolution reached that stage.
  final Uri? uri;

  final Object? cause;

  /// Transport adapters may mark transient fetch failures retryable.
  @override
  final bool isRetryable;

  @override
  String toString() => 'BiblePediaResourceException($code): $message';
}

BiblePediaErrorCode _repositoryCode(int? osErrorCode) => switch (osErrorCode) {
  // POSIX ENOENT and Windows ERROR_FILE_NOT_FOUND/ERROR_PATH_NOT_FOUND.
  2 || 3 => BiblePediaErrorCode.repositoryNotFound,
  // Windows ERROR_ACCESS_DENIED and POSIX EACCES.
  5 || 13 => BiblePediaErrorCode.repositoryPermissionDenied,
  _ => BiblePediaErrorCode.repositoryIo,
};

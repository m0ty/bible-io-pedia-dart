import 'package:path/path.dart' as p;

import 'model_support.dart';

/// The supported transport for an encyclopedia image.
enum EncyclopediaImageSourceKind { local, remote, data }

/// A validated, platform-neutral image source.
///
/// Use [parse] at the application boundary, then switch on the concrete
/// [LocalImageSource], [RemoteImageSource], or [DataImageSource] subtype. This
/// avoids guessing from string prefixes in Flutter and server consumers.
sealed class EncyclopediaImageSource {
  const EncyclopediaImageSource._(this.value);

  /// Parses a safe relative path, an HTTP(S) URL, or an image data URI.
  factory EncyclopediaImageSource.parse(String source) {
    requireNonBlankArgument(source, 'source');
    if (source != source.trim()) {
      throw ArgumentError.value(
        source,
        'source',
        'must not have leading or trailing whitespace',
      );
    }
    if (_controlCharacterPattern.hasMatch(source)) {
      throw ArgumentError.value(
        source,
        'source',
        'must not contain control characters',
      );
    }

    final schemeMatch = RegExp(
      r'^([A-Za-z][A-Za-z0-9+.-]*):',
    ).firstMatch(source);
    if (schemeMatch != null) {
      if (_asciiWhitespacePattern.hasMatch(source)) {
        throw ArgumentError.value(
          source,
          'source',
          'URI image sources must not contain raw ASCII whitespace',
        );
      }
      final scheme = schemeMatch.group(1)!.toLowerCase();
      switch (scheme) {
        case 'http':
        case 'https':
          final uri = Uri.tryParse(source);
          if (uri == null ||
              uri.scheme.toLowerCase() != scheme ||
              !uri.hasAuthority ||
              uri.host.isEmpty) {
            throw ArgumentError.value(
              source,
              'source',
              'must be a valid $scheme URL with a host',
            );
          }
          return RemoteImageSource._(source, uri);
        case 'data':
          try {
            final data = UriData.fromUri(Uri.parse(source));
            if (!_imageMimeTypePattern.hasMatch(data.mimeType)) {
              throw ArgumentError.value(
                source,
                'source',
                'data URIs must use an image/* media type',
              );
            }
            return DataImageSource._(source, data);
          } on FormatException catch (error) {
            throw ArgumentError.value(
              source,
              'source',
              'must be a valid data URI: ${error.message}',
            );
          }
        default:
          throw ArgumentError.value(
            source,
            'source',
            'URI scheme "$scheme" is not supported',
          );
      }
    }

    var candidate = source;
    final decodedCandidates = <String>{};
    while (decodedCandidates.add(candidate)) {
      _rejectUnsafeLocalPath(candidate, originalSource: source);
      try {
        final decoded = Uri.decodeComponent(candidate);
        if (decoded == candidate) break;
        candidate = decoded;
      } on FormatException {
        break;
      } on ArgumentError {
        break;
      }
    }
    return LocalImageSource._(source);
  }

  /// Parses [source], returning `null` for an unsupported or unsafe value.
  static EncyclopediaImageSource? tryParse(String source) {
    try {
      return EncyclopediaImageSource.parse(source);
    } on ArgumentError {
      return null;
    }
  }

  /// The unchanged source value used in JSON and Markdown.
  final String value;

  EncyclopediaImageSourceKind get kind;

  bool get isLocal => kind == EncyclopediaImageSourceKind.local;
  bool get isRemote => kind == EncyclopediaImageSourceKind.remote;
  bool get isData => kind == EncyclopediaImageSourceKind.data;

  @override
  String toString() => value;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is EncyclopediaImageSource &&
          runtimeType == other.runtimeType &&
          value == other.value;

  @override
  int get hashCode => Object.hash(runtimeType, value);
}

/// A safe relative local image path.
///
/// The path's base is chosen by the producer. Copied runtime assets use the
/// bundle/runtime root; an importer running with `copyImages: false` emits a
/// vault-relative path and therefore does not produce a self-contained bundle.
final class LocalImageSource extends EncyclopediaImageSource {
  const LocalImageSource._(super.value) : super._();

  /// A forward-slash spelling suitable for portable artifact lookup.
  String get portablePath => value.replaceAll('\\', '/');

  @override
  EncyclopediaImageSourceKind get kind => EncyclopediaImageSourceKind.local;
}

/// An HTTP or HTTPS image URL.
final class RemoteImageSource extends EncyclopediaImageSource {
  const RemoteImageSource._(super.value, this.uri) : super._();

  final Uri uri;

  @override
  EncyclopediaImageSourceKind get kind => EncyclopediaImageSourceKind.remote;
}

/// An inline `data:image/*` source.
final class DataImageSource extends EncyclopediaImageSource {
  const DataImageSource._(super.value, this.data) : super._();

  final UriData data;

  String get mimeType => data.mimeType;

  @override
  EncyclopediaImageSourceKind get kind => EncyclopediaImageSourceKind.data;
}

void _rejectUnsafeLocalPath(
  String candidate, {
  required String originalSource,
}) {
  final portableSource = candidate.replaceAll('\\', '/');
  if (RegExp(r'[\x00-\x1f\x7f]').hasMatch(candidate)) {
    throw ArgumentError.value(
      originalSource,
      'source',
      'local image paths must not contain control characters',
    );
  }
  if (p.posix.isAbsolute(portableSource) ||
      p.windows.rootPrefix(candidate).isNotEmpty) {
    throw ArgumentError.value(
      originalSource,
      'source',
      'local image paths must be relative',
    );
  }
  final segments = portableSource.split('/');
  if (segments.any((segment) => segment.isEmpty || segment == '.')) {
    throw ArgumentError.value(
      originalSource,
      'source',
      'local image paths must not contain empty or "." segments',
    );
  }
  if (segments.contains('..')) {
    throw ArgumentError.value(
      originalSource,
      'source',
      'local image paths must not contain ".." traversal segments',
    );
  }
  if (RegExp(r'^[A-Za-z][A-Za-z0-9+.-]*:').hasMatch(candidate)) {
    throw ArgumentError.value(
      originalSource,
      'source',
      'encoded URI schemes are not allowed in local image paths',
    );
  }
  for (final segment in segments) {
    if (RegExp(r'[<>:"|?*]').hasMatch(segment) ||
        segment.endsWith(' ') ||
        segment.endsWith('.')) {
      throw ArgumentError.value(
        originalSource,
        'source',
        'local image paths must be portable across supported platforms',
      );
    }
    final windowsStem = segment.split('.').first.toUpperCase();
    if (_windowsReservedNames.hasMatch(windowsStem)) {
      throw ArgumentError.value(
        originalSource,
        'source',
        'local image paths must not use reserved Windows device names',
      );
    }
  }
}

final RegExp _windowsReservedNames = RegExp(
  r'^(?:CON|PRN|AUX|NUL|COM[1-9]|LPT[1-9])$',
);

final RegExp _imageMimeTypePattern = RegExp(
  r'^image\/[a-z0-9][a-z0-9!#$&^_.+-]*$',
  caseSensitive: false,
);

final RegExp _controlCharacterPattern = RegExp(r'[\x00-\x1f\x7f]');
final RegExp _asciiWhitespacePattern = RegExp(r'[\x09-\x0d\x20]');

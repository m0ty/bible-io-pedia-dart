import 'package:path/path.dart' as p;

import 'model_support.dart';

/// An image referenced by an encyclopedia entry.
final class EncyclopediaImage {
  EncyclopediaImage({required String source, required this.altText})
    : source = _validateImageSource(source);

  factory EncyclopediaImage.fromJson(Map<String, Object?> json) {
    final source = readRequiredString(json, 'source');
    try {
      return EncyclopediaImage(
        source: source,
        altText: readRequiredString(json, 'altText', allowEmpty: true),
      );
    } on ArgumentError catch (error) {
      throw FormatException('"source" is invalid: ${error.message}');
    }
  }

  /// A relative path, data identifier, or URL for the image.
  final String source;

  /// Alternative text. An empty value denotes a decorative image.
  final String altText;

  Map<String, Object?> toJson() => {'source': source, 'altText': altText};

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is EncyclopediaImage &&
          source == other.source &&
          altText == other.altText;

  @override
  int get hashCode => Object.hash(source, altText);
}

String _validateImageSource(String source) {
  requireNonBlankArgument(source, 'source');
  if (source != source.trim()) {
    throw ArgumentError.value(
      source,
      'source',
      'must not have leading or trailing whitespace',
    );
  }

  final schemeMatch = RegExp(r'^([A-Za-z][A-Za-z0-9+.-]*):').firstMatch(source);
  if (schemeMatch != null) {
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
        return source;
      case 'data':
        try {
          final data = UriData.fromUri(Uri.parse(source));
          if (!data.mimeType.toLowerCase().startsWith('image/')) {
            throw ArgumentError.value(
              source,
              'source',
              'data URIs must use an image/* media type',
            );
          }
        } on FormatException catch (error) {
          throw ArgumentError.value(
            source,
            'source',
            'must be a valid data URI: ${error.message}',
          );
        }
        return source;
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

  return source;
}

void _rejectUnsafeLocalPath(
  String candidate, {
  required String originalSource,
}) {
  final portableSource = candidate.replaceAll('\\', '/');
  if (p.posix.isAbsolute(portableSource) ||
      p.windows.rootPrefix(candidate).isNotEmpty) {
    throw ArgumentError.value(
      originalSource,
      'source',
      'local image paths must be relative',
    );
  }
  if (portableSource.split('/').contains('..')) {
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
}

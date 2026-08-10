import 'package:crypto/crypto.dart' as crypto;

import 'image_source.dart';
import 'model_support.dart';

/// An image referenced by an encyclopedia entry.
final class EncyclopediaImage {
  EncyclopediaImage({
    required String source,
    required this.altText,
    String? caption,
    String? credit,
    String? license,
    String? mimeType,
    double? aspectRatio,
    String? sha256,
  }) : source = EncyclopediaImageSource.parse(source).value,
       caption = _validateOptionalMetadata(caption, 'caption'),
       credit = _validateOptionalMetadata(credit, 'credit'),
       license = _validateOptionalMetadata(license, 'license'),
       mimeType = _validateMimeType(mimeType),
       aspectRatio = _validateAspectRatio(aspectRatio),
       sha256 = _validateSha256(sha256) {
    final parsedSource = EncyclopediaImageSource.parse(this.source);
    if (parsedSource is DataImageSource &&
        this.mimeType != null &&
        this.mimeType != parsedSource.mimeType.toLowerCase()) {
      throw ArgumentError.value(
        this.mimeType,
        'mimeType',
        'must match the data image source media type '
            '"${parsedSource.mimeType}"',
      );
    }
    if (parsedSource is DataImageSource && this.sha256 != null) {
      final actualSha256 = crypto.sha256
          .convert(parsedSource.data.contentAsBytes())
          .toString();
      if (this.sha256 != actualSha256) {
        throw ArgumentError.value(
          this.sha256,
          'sha256',
          'must match the decoded data image bytes',
        );
      }
    }
  }

  factory EncyclopediaImage.fromJson(Map<String, Object?> json) {
    final source = readRequiredString(json, 'source');
    try {
      return EncyclopediaImage(
        source: source,
        altText: readRequiredString(json, 'altText', allowEmpty: true),
        caption: readOptionalString(json, 'caption'),
        credit: readOptionalString(json, 'credit'),
        license: readOptionalString(json, 'license'),
        mimeType: readOptionalString(json, 'mimeType'),
        aspectRatio: _readOptionalAspectRatio(json),
        sha256: readOptionalString(json, 'sha256'),
      );
    } on ArgumentError catch (error) {
      throw FormatException('"${error.name}" is invalid: ${error.message}');
    }
  }

  /// A relative path, data identifier, or URL for the image.
  final String source;

  /// The parsed local, remote, or data source for safe consumer dispatch.
  EncyclopediaImageSource get imageSource =>
      EncyclopediaImageSource.parse(source);

  /// Alternative text. An empty value denotes a decorative image.
  final String altText;

  /// Optional visible caption supplied by the content author.
  final String? caption;

  /// Optional creator, provider, or other display credit.
  final String? credit;

  /// Optional license identifier applying specifically to this image.
  final String? license;

  /// Optional declared image media type, such as `image/jpeg`.
  final String? mimeType;

  /// Optional intrinsic width divided by intrinsic height.
  final double? aspectRatio;

  /// Optional lowercase SHA-256 digest of the image bytes.
  final String? sha256;

  Map<String, Object?> toJson() => {
    'source': source,
    'altText': altText,
    if (caption != null) 'caption': caption,
    if (credit != null) 'credit': credit,
    if (license != null) 'license': license,
    if (mimeType != null) 'mimeType': mimeType,
    if (aspectRatio != null) 'aspectRatio': aspectRatio,
    if (sha256 != null) 'sha256': sha256,
  };

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is EncyclopediaImage &&
          source == other.source &&
          altText == other.altText &&
          caption == other.caption &&
          credit == other.credit &&
          license == other.license &&
          mimeType == other.mimeType &&
          aspectRatio == other.aspectRatio &&
          sha256 == other.sha256;

  @override
  int get hashCode => Object.hash(
    source,
    altText,
    caption,
    credit,
    license,
    mimeType,
    aspectRatio,
    sha256,
  );
}

String? _validateOptionalMetadata(String? value, String argumentName) {
  if (value != null && value.trim().isEmpty) {
    throw ArgumentError.value(
      value,
      argumentName,
      'must not be blank when provided',
    );
  }
  return value;
}

String? _validateMimeType(String? value) {
  _validateOptionalMetadata(value, 'mimeType');
  if (value == null) return null;
  if (value != value.trim() ||
      !RegExp(
        r'^image\/[a-z0-9][a-z0-9!#$&^_.+-]*$',
        caseSensitive: false,
      ).hasMatch(value)) {
    throw ArgumentError.value(
      value,
      'mimeType',
      'must be an image/* media type without parameters',
    );
  }
  return value.toLowerCase();
}

double? _validateAspectRatio(double? value) {
  if (value != null && (!value.isFinite || value <= 0)) {
    throw ArgumentError.value(
      value,
      'aspectRatio',
      'must be a finite number greater than zero',
    );
  }
  return value;
}

double? _readOptionalAspectRatio(Map<String, Object?> json) {
  final value = json['aspectRatio'];
  if (value == null) return null;
  if (value is! num) {
    throw const FormatException('"aspectRatio" must be a number or null');
  }
  return value.toDouble();
}

String? _validateSha256(String? value) {
  _validateOptionalMetadata(value, 'sha256');
  if (value == null) return null;
  if (!RegExp(r'^[a-fA-F0-9]{64}$').hasMatch(value)) {
    throw ArgumentError.value(
      value,
      'sha256',
      'must contain exactly 64 hexadecimal characters',
    );
  }
  return value.toLowerCase();
}

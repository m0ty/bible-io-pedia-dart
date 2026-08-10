import 'dart:typed_data';

import 'package:unorm_dart/unorm_dart.dart' as unicode;

/// Canonical, compatibility-aware text used by filters and facets.
String normalizeFacetText(String value) =>
    unicode.nfkc(value.trim()).toLowerCase();

/// Search text normalized for canonically equivalent Unicode and whitespace.
String normalizeSearchText(String value) =>
    NormalizedSearchText(value).value.trim();

/// A normalized string that can translate matches back to UTF-16 source
/// offsets.
///
/// Search uses NFKD so composed and decomposed Unicode spellings compare
/// equally. Each normalized code unit retains the source span that produced
/// it, allowing UI highlights to address the original display text.
final class NormalizedSearchText {
  factory NormalizedSearchText(String source) {
    final uncollapsedStarts = <int>[];
    final uncollapsedEnds = <int>[];
    var sourceOffset = 0;

    for (final rune in source.runes) {
      final original = String.fromCharCode(rune);
      final sourceEnd = sourceOffset + original.length;
      final decomposed = unicode.nfkd(original).toLowerCase();
      for (var index = 0; index < decomposed.length; index++) {
        uncollapsedStarts.add(sourceOffset);
        uncollapsedEnds.add(sourceEnd);
      }
      sourceOffset = sourceEnd;
    }

    // Normalize the complete string so canonical combining-mark reordering and
    // context-sensitive lowercase behavior are honored. NFKD preserves the
    // number of decomposed code units produced above; the parallel source maps
    // therefore remain usable even when marks exchange positions.
    final fullyNormalized = unicode.nfkd(source).toLowerCase();
    assert(fullyNormalized.length == uncollapsedStarts.length);
    final normalized = StringBuffer();
    final sourceStarts = <int>[];
    final sourceEnds = <int>[];
    var previousWasWhitespace = false;
    for (var index = 0; index < fullyNormalized.length; index++) {
      final character = String.fromCharCode(fullyNormalized.codeUnitAt(index));
      final isWhitespace = character.trim().isEmpty;
      if (isWhitespace) {
        if (!previousWasWhitespace) {
          normalized.write(' ');
          sourceStarts.add(uncollapsedStarts[index]);
          sourceEnds.add(uncollapsedEnds[index]);
        } else {
          sourceStarts[sourceStarts.length - 1] = _min(
            sourceStarts.last,
            uncollapsedStarts[index],
          );
          sourceEnds[sourceEnds.length - 1] = _max(
            sourceEnds.last,
            uncollapsedEnds[index],
          );
        }
      } else {
        normalized.writeCharCode(fullyNormalized.codeUnitAt(index));
        sourceStarts.add(uncollapsedStarts[index]);
        sourceEnds.add(uncollapsedEnds[index]);
      }
      previousWasWhitespace = isWhitespace;
    }

    return NormalizedSearchText._(
      source,
      normalized.toString(),
      Uint32List.fromList(sourceStarts),
      Uint32List.fromList(sourceEnds),
    );
  }

  NormalizedSearchText._(
    this.source,
    this.value,
    this._sourceStarts,
    this._sourceEnds,
  );

  final String source;
  final String value;
  // Compact integer storage matters here because a cached search index keeps
  // two offsets for every normalized UTF-16 code unit in every indexed field.
  final Uint32List _sourceStarts;
  final Uint32List _sourceEnds;

  /// Maps a half-open normalized match to a half-open range in [source].
  ({int start, int end}) sourceRange(int start, int end) {
    RangeError.checkValueInInterval(start, 0, value.length, 'start');
    RangeError.checkValueInInterval(end, start, value.length, 'end');
    if (start == end) {
      if (start == value.length) {
        return (start: source.length, end: source.length);
      }
      return (start: _sourceStarts[start], end: _sourceStarts[start]);
    }
    var sourceStart = _sourceStarts[start];
    var sourceEnd = _sourceEnds[start];
    for (var index = start + 1; index < end; index++) {
      sourceStart = _min(sourceStart, _sourceStarts[index]);
      sourceEnd = _max(sourceEnd, _sourceEnds[index]);
    }
    return (start: sourceStart, end: sourceEnd);
  }
}

int _min(int left, int right) => left < right ? left : right;

int _max(int left, int right) => left > right ? left : right;

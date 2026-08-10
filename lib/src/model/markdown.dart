/// The platform-neutral Markdown contract used by encyclopedia descriptions.
///
/// The supported dialect intentionally stays small so a Flutter application
/// can choose its own renderer without changing the meaning of the content:
///
/// * paragraphs, line breaks, ATX headings, block quotes, and lists;
/// * emphasis, strong emphasis, strikethrough, inline code, and fenced code;
/// * inline and reference links, including canonical `entry://` links;
/// * Markdown images (their alternative text is visible plain text);
/// * simple inline HTML (tags are ignored, while their text is retained).
///
/// Angle-bracket HTTP(S) and `entry://` autolinks are treated as destinations,
/// not searchable prose, and are omitted from canonical plain text.
///
/// Link and image destinations, reference definitions, HTML tags, and Markdown
/// formatting punctuation are never part of the canonical plain text. Escaped
/// punctuation and punctuation inside code are visible text and are retained.
/// This is the behavior used for search indexing and snippets.
abstract final class BiblePediaMarkdown {
  /// Converts supported encyclopedia Markdown to canonical visible plain text.
  static String toPlainText(String markdown) {
    var value = markdown.replaceAll('\r\n', '\n').replaceAll('\r', '\n');
    final protected = _ProtectedMarkdownText(_decodeCharacterReferences(value));

    // Code and backslash escapes are literal text, so protect them before
    // interpreting any surrounding Markdown punctuation.
    value = _protectFencedCode(value, protected);
    value = _protectInlineCode(value, protected);
    value = _protectBackslashEscapes(value, protected);

    final referenceIds = <String>{};
    value = value.replaceAllMapped(
      RegExp(r'^\s{0,3}\[([^\]\r\n]+)\]:\s*\S+.*$', multiLine: true),
      (match) {
        referenceIds.add(_normalizeReferenceId(match.group(1)!));
        return ' ';
      },
    );
    value = value.replaceAll(RegExp(r'<!--[\s\S]*?-->'), ' ');

    // Retain visible labels/alternative text and discard destinations.
    while (true) {
      final stripped = _stripInlineLinkDestinations(
        _stripReferenceLinks(value, referenceIds),
      );
      if (stripped == value) break;
      value = stripped;
    }

    // Autolink targets and raw HTML are not visible prose in this dialect.
    value = value.replaceAll(
      RegExp(r'<(?:https?://|entry://)[^>]+>', caseSensitive: false),
      ' ',
    );
    value = value.replaceAll(RegExp(r'<[^>]+>'), ' ');

    // Remove block and inline formatting while retaining prose content.
    value = value.replaceAll(
      RegExp(
        r'^\s{0,3}(?:#{1,6}\s*|>\s?|[-+*]\s+|\d+[.)]\s+)',
        multiLine: true,
      ),
      '',
    );
    value = _stripInlineFormatting(value);
    value = _decodeCharacterReferences(value);
    value = value.replaceAll(RegExp(r'\s+'), ' ').trim();
    return protected.restore(value);
  }
}

/// Converts the supported encyclopedia Markdown dialect to visible plain text.
///
/// This top-level spelling is retained for source compatibility with the
/// original search helper. New code may prefer [BiblePediaMarkdown.toPlainText].
String markdownToPlainText(String markdown) =>
    BiblePediaMarkdown.toPlainText(markdown);

String _protectFencedCode(String source, _ProtectedMarkdownText protected) {
  final openingPattern = RegExp(
    r'^ {0,3}(`{3,}|~{3,})[^\r\n]*(?:\r?\n|$)',
    multiLine: true,
  );
  final output = StringBuffer();
  var cursor = 0;
  while (cursor < source.length) {
    final opening = _firstRegExpMatchFrom(openingPattern, source, cursor);
    if (opening == null) {
      output.write(source.substring(cursor));
      break;
    }
    output.write(source.substring(cursor, opening.start));
    final marker = opening.group(1)!;
    final markerCharacter = RegExp.escape(marker[0]);
    final closingPattern = RegExp(
      '^ {0,3}$markerCharacter{${marker.length},}[ \\t]*\r?\$',
      multiLine: true,
    );
    final closing = _firstRegExpMatchFrom(closingPattern, source, opening.end);
    final contentEnd = closing?.start ?? source.length;
    output.write(
      ' ${protected.protect(_normalizeCode(source.substring(opening.end, contentEnd)))} ',
    );
    cursor = closing?.end ?? source.length;
  }
  return output.toString();
}

String _protectInlineCode(String source, _ProtectedMarkdownText protected) {
  final output = StringBuffer();
  var cursor = 0;
  while (cursor < source.length) {
    if (source.codeUnitAt(cursor) != 0x60) {
      output.writeCharCode(source.codeUnitAt(cursor++));
      continue;
    }

    var runEnd = cursor + 1;
    while (runEnd < source.length && source.codeUnitAt(runEnd) == 0x60) {
      runEnd++;
    }
    final delimiterLength = runEnd - cursor;
    final closing = _findClosingBacktickRun(source, runEnd, delimiterLength);
    if (closing < 0) {
      output.write(source.substring(cursor, runEnd));
      cursor = runEnd;
      continue;
    }

    output.write(
      protected.protect(_normalizeCode(source.substring(runEnd, closing))),
    );
    cursor = closing + delimiterLength;
  }
  return output.toString();
}

int _findClosingBacktickRun(String source, int start, int delimiterLength) {
  var cursor = start;
  while (cursor < source.length) {
    if (source.codeUnitAt(cursor) != 0x60) {
      cursor++;
      continue;
    }
    var runEnd = cursor + 1;
    while (runEnd < source.length && source.codeUnitAt(runEnd) == 0x60) {
      runEnd++;
    }
    if (runEnd - cursor == delimiterLength) return cursor;
    cursor = runEnd;
  }
  return -1;
}

RegExpMatch? _firstRegExpMatchFrom(RegExp pattern, String source, int start) {
  for (final match in pattern.allMatches(source, start)) {
    return match;
  }
  return null;
}

String _normalizeCode(String source) {
  return source.replaceAll(RegExp(r'\s+'), ' ').trim();
}

String _protectBackslashEscapes(
  String source,
  _ProtectedMarkdownText protected,
) {
  final output = StringBuffer();
  var cursor = 0;
  while (cursor < source.length) {
    final code = source.codeUnitAt(cursor);
    if (code == 0x5c && cursor + 1 < source.length) {
      final escaped = source.codeUnitAt(cursor + 1);
      if (_isAsciiPunctuation(escaped)) {
        output.write(protected.protect(String.fromCharCode(escaped)));
        cursor += 2;
        continue;
      }
    }
    output.writeCharCode(code);
    cursor++;
  }
  return output.toString();
}

bool _isAsciiPunctuation(int code) =>
    (code >= 0x21 && code <= 0x2f) ||
    (code >= 0x3a && code <= 0x40) ||
    (code >= 0x5b && code <= 0x60) ||
    (code >= 0x7b && code <= 0x7e);

String _stripReferenceLinks(String source, Set<String> referenceIds) {
  if (referenceIds.isEmpty) return source;
  final output = StringBuffer();
  var cursor = 0;
  while (cursor < source.length) {
    final image =
        source.codeUnitAt(cursor) == 0x21 &&
        cursor + 1 < source.length &&
        source.codeUnitAt(cursor + 1) == 0x5b;
    final link = source.codeUnitAt(cursor) == 0x5b;
    if (!image && !link) {
      output.writeCharCode(source.codeUnitAt(cursor++));
      continue;
    }

    final labelStart = cursor + (image ? 2 : 1);
    final labelEnd = _findClosingBracket(source, labelStart);
    if (labelEnd < 0) {
      output.writeCharCode(source.codeUnitAt(cursor++));
      continue;
    }
    final label = source.substring(labelStart, labelEnd);
    var end = labelEnd + 1;
    String identifier;
    if (end < source.length && source.codeUnitAt(end) == 0x5b) {
      final identifierEnd = _findClosingBracket(source, end + 1);
      if (identifierEnd < 0) {
        output.writeCharCode(source.codeUnitAt(cursor++));
        continue;
      }
      identifier = source.substring(end + 1, identifierEnd);
      if (identifier.isEmpty) identifier = label;
      end = identifierEnd + 1;
    } else {
      // Inline links/images take precedence over shortcut references.
      if (end < source.length && source.codeUnitAt(end) == 0x28) {
        output.writeCharCode(source.codeUnitAt(cursor++));
        continue;
      }
      identifier = label;
    }

    if (!referenceIds.contains(_normalizeReferenceId(identifier))) {
      output.writeCharCode(source.codeUnitAt(cursor++));
      continue;
    }
    output.write(label);
    cursor = end;
  }
  return output.toString();
}

String _normalizeReferenceId(String source) =>
    source.trim().replaceAll(RegExp(r'\s+'), ' ').toLowerCase();

String _stripInlineFormatting(String source) {
  var value = source;
  String previous;
  do {
    previous = value;
    value = value.replaceAllMapped(
      RegExp(r'\*\*([^*\r\n]+)\*\*'),
      (match) => match.group(1)!,
    );
    value = value.replaceAllMapped(
      RegExp(r'__([^_\r\n]+)__'),
      (match) => match.group(1)!,
    );
    value = value.replaceAllMapped(
      RegExp(r'~~([^~\r\n]+)~~'),
      (match) => match.group(1)!,
    );
    value = value.replaceAllMapped(
      RegExp(r'\*([^*\r\n]+)\*'),
      (match) => match.group(1)!,
    );
    value = value.replaceAllMapped(
      RegExp(r'(^|[^A-Za-z0-9])_([^_\r\n]+)_(?![A-Za-z0-9])'),
      (match) => '${match.group(1)!}${match.group(2)!}',
    );
  } while (value != previous);
  return value;
}

String _stripInlineLinkDestinations(String source) {
  final output = StringBuffer();
  var cursor = 0;
  while (cursor < source.length) {
    final image =
        source.codeUnitAt(cursor) == 0x21 &&
        cursor + 1 < source.length &&
        source.codeUnitAt(cursor + 1) == 0x5b;
    final link = source.codeUnitAt(cursor) == 0x5b;
    if (!image && !link) {
      output.writeCharCode(source.codeUnitAt(cursor));
      cursor++;
      continue;
    }

    final labelStart = cursor + (image ? 2 : 1);
    final labelEnd = _findClosingBracket(source, labelStart);
    if (labelEnd < 0 ||
        labelEnd + 1 >= source.length ||
        source.codeUnitAt(labelEnd + 1) != 0x28) {
      output.writeCharCode(source.codeUnitAt(cursor));
      cursor++;
      continue;
    }

    final destinationStart = labelEnd + 2;
    if (destinationStart < source.length &&
        source.codeUnitAt(destinationStart) == 0x3c) {
      final angleEnd = source.indexOf('>', destinationStart + 1);
      if (angleEnd >= 0 &&
          angleEnd + 1 < source.length &&
          source.codeUnitAt(angleEnd + 1) == 0x29) {
        output.write(source.substring(labelStart, labelEnd));
        cursor = angleEnd + 2;
        continue;
      }
    }

    var depth = 1;
    var end = destinationStart;
    var escaped = false;
    while (end < source.length && depth > 0) {
      final code = source.codeUnitAt(end);
      if (escaped) {
        escaped = false;
      } else if (code == 0x5c) {
        escaped = true;
      } else if (code == 0x28) {
        depth++;
      } else if (code == 0x29) {
        depth--;
      }
      end++;
    }
    if (depth != 0) {
      output.writeCharCode(source.codeUnitAt(cursor));
      cursor++;
      continue;
    }

    output.write(source.substring(labelStart, labelEnd));
    cursor = end;
  }
  return output.toString();
}

int _findClosingBracket(String source, int labelStart) {
  var depth = 1;
  for (var cursor = labelStart; cursor < source.length; cursor++) {
    final code = source.codeUnitAt(cursor);
    if (code == 0x5b) {
      depth++;
    } else if (code == 0x5d && --depth == 0) {
      return cursor;
    }
  }
  return -1;
}

final class _ProtectedMarkdownText {
  _ProtectedMarkdownText(String source) : _marker = _unusedMarker(source);

  final String _marker;
  final List<String> _values = [];
  final Map<String, int> _indices = {};

  String protect(String value) {
    final index = _indices.putIfAbsent(value, () {
      _values.add(value);
      return _values.length - 1;
    });
    return '$_marker$index\u{e001}';
  }

  String restore(String source) => source.replaceAllMapped(
    RegExp('${RegExp.escape(_marker)}(\\d+)\u{e001}'),
    (match) {
      final index = int.parse(match.group(1)!);
      return index < _values.length ? _values[index] : match.group(0)!;
    },
  );
}

String _unusedMarker(String source) {
  final markerCount =
      source.codeUnits.where((codeUnit) => codeUnit == 0xe000).length + 1;
  return List<String>.filled(markerCount, '\u{e000}').join();
}

String _decodeCharacterReferences(String source) {
  const named = <String, String>{
    'amp': '&',
    'apos': "'",
    'gt': '>',
    'lt': '<',
    'nbsp': ' ',
    'quot': '"',
  };
  return source.replaceAllMapped(
    RegExp(r'&(?:#(\d+)|#x([0-9a-f]+)|([a-z]+));', caseSensitive: false),
    (match) {
      final decimal = match.group(1);
      final hexadecimal = match.group(2);
      if (decimal != null || hexadecimal != null) {
        final value = int.tryParse(
          decimal ?? hexadecimal!,
          radix: decimal == null ? 16 : 10,
        );
        if (value != null && value >= 0 && value <= 0x10ffff) {
          return String.fromCharCode(value);
        }
        return match.group(0)!;
      }
      return named[match.group(3)!.toLowerCase()] ?? match.group(0)!;
    },
  );
}

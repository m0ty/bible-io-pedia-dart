import 'package:markdown/markdown.dart' as md;

import 'markdown_document.dart';

const _rawHtmlMarkerTag = 'bible-pedia-raw-html';
const _autolinkMarkerTag = 'bible-pedia-autolink';
const _sourceLexemeAttribute = 'bible-pedia-source-lexeme';
const _sourceContextAttribute = 'bible-pedia-source-context';
const _sourceStartAttribute = 'bible-pedia-source-start';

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
/// Parsing, link extraction, search text, and UI rendering therefore share one
/// syntax tree and cannot drift into separate Markdown dialects.
abstract final class BiblePediaMarkdown {
  /// Parses supported Markdown into immutable, platform-neutral block and
  /// inline nodes.
  static BiblePediaDocument parse(String markdown) {
    final source = _NormalizedMarkdownSource(markdown);
    final normalized = _separateReferenceDefinitions(source.text);
    final parser = md.Document(
      blockSyntaxes: const [_MarkedHtmlCommentBlockSyntax()],
      inlineSyntaxes: [
        _SpannedLinkSyntax(),
        _SpannedImageSyntax(),
        md.StrikethroughSyntax(),
        _MarkedAutolinkSyntax(),
        _MarkedRawHtmlSyntax(),
      ],
      encodeHtml: false,
    );
    final blocks = _documentBlocks(
      parser.parse(normalized),
      _SourceSpanLocator(source),
    );
    return BiblePediaDocument(
      source: markdown,
      plainText: _documentPlainText(blocks),
      blocks: blocks,
    );
  }

  /// Extracts every parsed link without requiring a consumer to walk the
  /// document tree.
  static List<MarkdownLink> extractLinks(String markdown) =>
      parse(markdown).links;

  /// Converts supported encyclopedia Markdown to canonical visible plain text.
  static String toPlainText(String markdown) => parse(markdown).plainText;
}

/// Converts the supported encyclopedia Markdown dialect to visible plain text.
///
/// This top-level spelling is retained for source compatibility with the
/// original search helper. New code may prefer [BiblePediaMarkdown.toPlainText].
String markdownToPlainText(String markdown) =>
    BiblePediaMarkdown.toPlainText(markdown);

String _separateReferenceDefinitions(String source) {
  final lines = source.split('\n');
  final output = <String>[];
  final definition = RegExp(r'^ {0,3}\[(?:\\.|[^\]\\\r\n])+\]:\s*\S+');
  _MarkdownFence? activeFence;
  for (final line in lines) {
    final fence = activeFence;
    if (fence != null) {
      output.add(line);
      if (fence.closes(line)) activeFence = null;
      continue;
    }

    final openingFence = _MarkdownFence.tryOpen(line);
    if (openingFence != null) {
      activeFence = openingFence;
      output.add(line);
      continue;
    }

    if (definition.hasMatch(line) &&
        output.isNotEmpty &&
        output.last.trim().isNotEmpty) {
      output.add('');
    }
    output.add(line);
  }
  return output.join('\n');
}

List<MarkdownBlock> _documentBlocks(
  Iterable<md.Node> nodes,
  _SourceSpanLocator sourceSpans,
) {
  final blocks = <MarkdownBlock>[];
  final pendingInlines = <md.Node>[];

  void flushInlines() {
    final inlines = _documentInlines(pendingInlines, sourceSpans);
    pendingInlines.clear();
    if (inlines.isNotEmpty) blocks.add(MarkdownParagraph(inlines));
  }

  for (final node in nodes) {
    if (node is md.Element && _isBlockElement(node.tag)) {
      flushInlines();
      blocks.addAll(_documentBlock(node, sourceSpans));
    } else {
      pendingInlines.add(node);
    }
  }
  flushInlines();
  return List.unmodifiable(blocks);
}

bool _isBlockElement(String tag) =>
    tag == 'p' ||
    tag == 'blockquote' ||
    tag == 'ul' ||
    tag == 'ol' ||
    tag == 'pre' ||
    tag == 'hr' ||
    RegExp(r'^h[1-6]$').hasMatch(tag);

List<MarkdownBlock> _documentBlock(
  md.Element element,
  _SourceSpanLocator sourceSpans,
) {
  final children = element.children ?? const <md.Node>[];
  switch (element.tag) {
    case 'p':
      final inlines = _documentInlines(children, sourceSpans);
      return inlines.isEmpty ? const [] : [MarkdownParagraph(inlines)];
    case final heading when RegExp(r'^h[1-6]$').hasMatch(heading):
      return [
        MarkdownHeading(
          level: int.parse(heading.substring(1)),
          children: _documentInlines(children, sourceSpans),
        ),
      ];
    case 'blockquote':
      return [MarkdownBlockQuote(_documentBlocks(children, sourceSpans))];
    case 'ul':
    case 'ol':
      final items = <MarkdownListItem>[];
      for (final child in children.whereType<md.Element>()) {
        if (child.tag != 'li') continue;
        items.add(
          MarkdownListItem(
            _documentBlocks(child.children ?? const [], sourceSpans),
          ),
        );
      }
      return [
        MarkdownList(
          ordered: element.tag == 'ol',
          start: int.tryParse(element.attributes['start'] ?? '') ?? 1,
          items: items,
        ),
      ];
    case 'pre':
      final codeElement = children
          .whereType<md.Element>()
          .where((child) => child.tag == 'code')
          .firstOrNull;
      var code = codeElement?.textContent ?? element.textContent;
      if (code.endsWith('\n')) code = code.substring(0, code.length - 1);
      final codeClass = codeElement?.attributes['class'];
      final language = codeClass?.startsWith('language-') == true
          ? codeClass!.substring('language-'.length)
          : null;
      return [MarkdownCodeBlock(code: code, language: language)];
    case 'hr':
      return const [MarkdownThematicBreak()];
    default:
      return _documentBlocks(children, sourceSpans);
  }
}

List<MarkdownInline> _documentInlines(
  Iterable<md.Node> nodes,
  _SourceSpanLocator sourceSpans,
) {
  final inlines = <MarkdownInline>[];
  var nextLinkIsAutolink = false;
  MarkdownSourceSpan? nextAutolinkSpan;
  for (final node in nodes) {
    if (node is md.Element && node.tag == _autolinkMarkerTag) {
      nextLinkIsAutolink = true;
      nextAutolinkSpan = sourceSpans.linkSpan(node);
      continue;
    }
    final converted = _documentInline(
      node,
      sourceSpans,
      isAutolink: nextLinkIsAutolink,
      forcedSourceSpan: nextAutolinkSpan,
    );
    nextLinkIsAutolink = false;
    nextAutolinkSpan = null;
    for (final inline in converted) {
      if (inline is MarkdownText &&
          inlines.isNotEmpty &&
          inlines.last is MarkdownText) {
        final previous = inlines.removeLast() as MarkdownText;
        inlines.add(MarkdownText('${previous.text}${inline.text}'));
      } else {
        inlines.add(inline);
      }
    }
  }
  return List.unmodifiable(inlines);
}

List<MarkdownInline> _documentInline(
  md.Node node,
  _SourceSpanLocator sourceSpans, {
  bool isAutolink = false,
  MarkdownSourceSpan? forcedSourceSpan,
}) {
  if (node is md.Text) {
    final text = node.text.replaceAll('\n', ' ');
    return text.isEmpty ? const [] : [MarkdownText(text)];
  }
  if (node is! md.Element) return const [];

  final nodeSpan =
      forcedSourceSpan ??
      switch (node.tag) {
        'a' => sourceSpans.linkSpan(node),
        'img' => sourceSpans.imageSpan(node),
        _ => null,
      };
  final children = _documentInlines(
    node.children ?? const <md.Node>[],
    sourceSpans,
  );
  switch (node.tag) {
    case 'em':
      return [MarkdownEmphasis(children)];
    case 'strong':
      return [MarkdownStrong(children)];
    case 'del':
      return [MarkdownStrikethrough(children)];
    case 'code':
      return [MarkdownCode(node.textContent)];
    case 'a':
      final destination = node.attributes['href'];
      if (destination == null || destination.isEmpty) return children;
      return [
        MarkdownLink(
          destination: destination,
          title: node.attributes['title'],
          children: children,
          isAutolink: isAutolink,
          sourceSpan: nodeSpan,
        ),
      ];
    case 'img':
      final parsedSource = node.attributes['src'];
      if (parsedSource == null || parsedSource.isEmpty) return const [];
      final source = _logicalMarkdownImageSource(parsedSource);
      return [
        MarkdownImage(
          source: source,
          altText: node.attributes['alt'] ?? '',
          title: node.attributes['title'],
          sourceSpan: nodeSpan,
        ),
      ];
    case 'br':
      return const [MarkdownLineBreak(hard: true)];
    case _rawHtmlMarkerTag:
      return const [];
    default:
      return children;
  }
}

String _documentPlainText(Iterable<MarkdownBlock> blocks) => blocks
    .map(_blockPlainText)
    .where((text) => text.isNotEmpty)
    .join(' ')
    .replaceAll(RegExp(r'\s+'), ' ')
    .trim();

String _blockPlainText(MarkdownBlock block) => switch (block) {
  MarkdownParagraph(:final children) ||
  MarkdownHeading(:final children) => _inlinePlainText(children),
  MarkdownBlockQuote(:final blocks) => _documentPlainText(blocks),
  MarkdownList(:final items) =>
    items
        .map((item) => _documentPlainText(item.blocks))
        .where((text) => text.isNotEmpty)
        .join(' '),
  MarkdownCodeBlock(:final code) => code,
  MarkdownThematicBreak() => '',
};

String _inlinePlainText(Iterable<MarkdownInline> inlines) =>
    inlines.map(_inlineNodePlainText).join();

String _inlineNodePlainText(MarkdownInline inline) => switch (inline) {
  MarkdownText(:final text) => text,
  MarkdownEmphasis(:final children) ||
  MarkdownStrong(:final children) ||
  MarkdownStrikethrough(:final children) => _inlinePlainText(children),
  MarkdownCode(:final code) => code,
  MarkdownLink(:final destination, :final children, :final isAutolink) =>
    isAutolink && _omitAutolinkFromPlainText(destination)
        ? ''
        : _inlinePlainText(children),
  MarkdownImage(:final altText) => altText,
  MarkdownLineBreak() => ' ',
};

bool _omitAutolinkFromPlainText(String destination) {
  final normalized = destination.toLowerCase();
  return normalized.startsWith('http://') ||
      normalized.startsWith('https://') ||
      normalized.startsWith('entry://');
}

final class _MarkedAutolinkSyntax extends md.AutolinkSyntax {
  @override
  bool onMatch(md.InlineParser parser, Match match) {
    final marker = md.Element.empty(_autolinkMarkerTag);
    _recordSourceLexeme(marker, parser, start: match.start, end: match.end);
    parser.addNode(marker);
    return super.onMatch(parser, match);
  }
}

final class _SpannedLinkSyntax extends md.LinkSyntax {
  @override
  Iterable<md.Node>? close(
    md.InlineParser parser,
    covariant md.SimpleDelimiter opener,
    md.Delimiter? closer, {
    String? tag,
    required List<md.Node> Function() getChildren,
  }) {
    final start = opener.endPos - opener.length;
    final nodes = super.close(
      parser,
      opener,
      closer,
      tag: tag,
      getChildren: getChildren,
    );
    if (nodes == null) return null;
    final end = (parser.pos + 1).clamp(start, parser.source.length);
    for (final element in nodes.whereType<md.Element>()) {
      if (element.tag == 'a') {
        _recordSourceLexeme(element, parser, start: start, end: end);
      }
    }
    return nodes;
  }
}

final class _SpannedImageSyntax extends md.ImageSyntax {
  @override
  Iterable<md.Node>? close(
    md.InlineParser parser,
    covariant md.SimpleDelimiter opener,
    md.Delimiter? closer, {
    String? tag,
    required List<md.Node> Function() getChildren,
  }) {
    final start = opener.endPos - opener.length;
    final nodes = super.close(
      parser,
      opener,
      closer,
      tag: tag,
      getChildren: getChildren,
    );
    if (nodes == null) return null;
    final end = (parser.pos + 1).clamp(start, parser.source.length);
    for (final element in nodes.whereType<md.Element>()) {
      if (element.tag == 'img') {
        _recordSourceLexeme(element, parser, start: start, end: end);
      }
    }
    return nodes;
  }
}

void _recordSourceLexeme(
  md.Element element,
  md.InlineParser parser, {
  required int start,
  required int end,
}) {
  if (start < 0 || end < start || end > parser.source.length) return;
  element.attributes[_sourceLexemeAttribute] = parser.source.substring(
    start,
    end,
  );
  element.attributes[_sourceContextAttribute] = parser.source;
  element.attributes[_sourceStartAttribute] = '$start';
}

final class _MarkedRawHtmlSyntax extends md.InlineHtmlSyntax {
  @override
  bool onMatch(md.InlineParser parser, Match match) {
    parser.addNode(md.Element.empty(_rawHtmlMarkerTag));
    return true;
  }
}

/// Hides CommonMark HTML comments that begin at block scope.
///
/// The upstream parser otherwise returns an HTML block as a raw text node,
/// which would make a comment-only description appear visible to search and
/// content-completeness checks even though every renderer hides it.
final class _MarkedHtmlCommentBlockSyntax extends md.BlockSyntax {
  const _MarkedHtmlCommentBlockSyntax();

  @override
  RegExp get pattern => RegExp(r'^ {0,3}<!--');

  @override
  bool canEndBlock(md.BlockParser parser) => true;

  @override
  md.Node parse(md.BlockParser parser) {
    var trailingText = '';
    while (!parser.isDone) {
      final line = parser.current.content;
      final closingOffset = line.indexOf('-->');
      parser.advance();
      if (closingOffset >= 0) {
        trailingText = _removeHtmlComments(line.substring(closingOffset + 3));
        break;
      }
    }
    return trailingText.isEmpty
        ? md.Element.empty(_rawHtmlMarkerTag)
        : md.Text(trailingText);
  }
}

String _removeHtmlComments(String source) {
  final visible = StringBuffer();
  var cursor = 0;
  while (cursor < source.length) {
    final opening = source.indexOf('<!--', cursor);
    if (opening < 0) {
      visible.write(source.substring(cursor));
      break;
    }
    visible.write(source.substring(cursor, opening));
    final closing = source.indexOf('-->', opening + 4);
    if (closing < 0) break;
    cursor = closing + 3;
  }
  return visible.toString();
}

final class _SourceSpanLocator {
  _SourceSpanLocator(this.source)
    : _excludedStarts = _excludedMarkdownStarts(source.text);

  final _NormalizedMarkdownSource source;
  final List<bool> _excludedStarts;
  int _nextLinkOffset = 0;
  int _nextImageOffset = 0;

  MarkdownSourceSpan? linkSpan(md.Element element) =>
      _spanFor(element, isImage: false);

  MarkdownSourceSpan? imageSpan(md.Element element) =>
      _spanFor(element, isImage: true);

  MarkdownSourceSpan? _spanFor(md.Element element, {required bool isImage}) {
    final lexeme = element.attributes[_sourceLexemeAttribute];
    if (lexeme == null || lexeme.isEmpty) return null;
    final cursor = isImage ? _nextImageOffset : _nextLinkOffset;
    var candidate = -1;

    final context = element.attributes[_sourceContextAttribute];
    final localStart = int.tryParse(
      element.attributes[_sourceStartAttribute] ?? '',
    );
    if (context != null && localStart != null) {
      var contextSearch = cursor;
      while (contextSearch <= source.text.length) {
        final contextStart = source.text.indexOf(context, contextSearch);
        if (contextStart < 0) break;
        final possible = contextStart + localStart;
        if (possible >= cursor &&
            possible + lexeme.length <= source.text.length &&
            source.text.startsWith(lexeme, possible) &&
            !_isExcludedStart(possible)) {
          candidate = possible;
          break;
        }
        contextSearch = contextStart + 1;
      }
    }

    var rawSearch = cursor;
    while (candidate < 0 && rawSearch <= source.text.length) {
      final possible = source.text.indexOf(lexeme, rawSearch);
      if (possible < 0) break;
      if (!_isExcludedStart(possible)) {
        candidate = possible;
        break;
      }
      rawSearch = possible + 1;
    }
    if (candidate < 0) return null;

    final end = candidate + lexeme.length;
    if (isImage) {
      _nextImageOffset = end;
    } else {
      _nextLinkOffset = end;
    }
    return source.span(candidate, end);
  }

  bool _isExcludedStart(int offset) =>
      offset >= 0 && offset < _excludedStarts.length && _excludedStarts[offset];
}

String _logicalMarkdownImageSource(String parsedSource) {
  if (RegExp(r'^[A-Za-z][A-Za-z0-9+.-]*:').hasMatch(parsedSource)) {
    return parsedSource;
  }
  try {
    return Uri.decodeFull(parsedSource);
  } on FormatException {
    return parsedSource;
  } on ArgumentError {
    return parsedSource;
  }
}

final class _NormalizedMarkdownSource {
  factory _NormalizedMarkdownSource(String original) {
    final normalized = _normalize(original);
    return _NormalizedMarkdownSource._(
      original,
      normalized.text,
      normalized.originalOffsets,
    );
  }

  const _NormalizedMarkdownSource._(
    this.original,
    this.text,
    this._originalOffsets,
  );

  final String original;
  final String text;
  final List<int> _originalOffsets;

  static ({String text, List<int> originalOffsets}) _normalize(String source) {
    final output = StringBuffer();
    final offsets = <int>[0];
    var index = 0;
    while (index < source.length) {
      if (source.codeUnitAt(index) == 0x0d) {
        output.write('\n');
        index++;
        if (index < source.length && source.codeUnitAt(index) == 0x0a) {
          index++;
        }
      } else {
        output.writeCharCode(source.codeUnitAt(index));
        index++;
      }
      offsets.add(index);
    }
    return (text: output.toString(), originalOffsets: offsets);
  }

  MarkdownSourceSpan span(int normalizedStart, int normalizedEnd) {
    final start = _originalOffsets[normalizedStart];
    final end = _originalOffsets[normalizedEnd];
    final startLocation = _sourceLocation(original, start);
    final endLocation = _sourceLocation(original, end);
    return MarkdownSourceSpan(
      startOffset: start,
      endOffset: end,
      startLine: startLocation.line,
      startColumn: startLocation.column,
      endLine: endLocation.line,
      endColumn: endLocation.column,
    );
  }
}

({int line, int column}) _sourceLocation(String source, int offset) {
  var line = 1;
  var column = 1;
  var index = 0;
  while (index < offset) {
    final code = source.codeUnitAt(index);
    if (code == 0x0d) {
      index++;
      if (index < offset &&
          index < source.length &&
          source.codeUnitAt(index) == 0x0a) {
        index++;
      }
      line++;
      column = 1;
    } else if (code == 0x0a) {
      index++;
      line++;
      column = 1;
    } else {
      index++;
      column++;
    }
  }
  return (line: line, column: column);
}

List<bool> _excludedMarkdownStarts(String source) {
  final result = List<bool>.filled(source.length, false);

  void mark(int start, int end) {
    for (var index = start; index < end && index < result.length; index++) {
      result[index] = true;
    }
  }

  final lines = RegExp(r'.*(?:\n|$)').allMatches(source);
  _MarkdownFence? fence;
  for (final match in lines) {
    if (match.start == match.end) continue;
    final line = match.group(0)!.replaceFirst(RegExp(r'\n$'), '');
    if (fence != null) {
      mark(match.start, match.end);
      if (fence.closes(line)) fence = null;
      continue;
    }
    final opening = _MarkdownFence.tryOpen(line);
    if (opening != null) {
      fence = opening;
      mark(match.start, match.end);
      continue;
    }
    if (RegExp(r'^ {0,3}\[(?:\\.|[^\]\\\n])+\]:\s*\S+').hasMatch(line) ||
        RegExp(r'^(?: {4}|\t)').hasMatch(line)) {
      mark(match.start, match.end);
    }
  }

  var cursor = 0;
  while (cursor < source.length) {
    if (result[cursor] || source.codeUnitAt(cursor) != 0x60) {
      cursor++;
      continue;
    }
    var openingEnd = cursor;
    while (openingEnd < source.length &&
        !result[openingEnd] &&
        source.codeUnitAt(openingEnd) == 0x60) {
      openingEnd++;
    }
    final length = openingEnd - cursor;
    var search = openingEnd;
    var closingEnd = -1;
    while (search < source.length) {
      if (result[search] || source.codeUnitAt(search) != 0x60) {
        search++;
        continue;
      }
      var runEnd = search;
      while (runEnd < source.length &&
          !result[runEnd] &&
          source.codeUnitAt(runEnd) == 0x60) {
        runEnd++;
      }
      if (runEnd - search == length) {
        closingEnd = runEnd;
        break;
      }
      search = runEnd;
    }
    if (closingEnd < 0) {
      cursor = openingEnd;
    } else {
      mark(cursor, closingEnd);
      cursor = closingEnd;
    }
  }
  return result;
}

final class _MarkdownFence {
  const _MarkdownFence(this.marker, this.length);

  final String marker;
  final int length;

  static final RegExp _openingPattern = RegExp(r'^ {0,3}(`{3,}|~{3,})(.*)$');

  static _MarkdownFence? tryOpen(String line) {
    final match = _openingPattern.firstMatch(line);
    if (match == null) return null;
    final run = match.group(1)!;
    final remainder = match.group(2)!;
    if (run.startsWith('`') && remainder.contains('`')) return null;
    return _MarkdownFence(run[0], run.length);
  }

  bool closes(String line) {
    var index = 0;
    while (index < line.length && index < 3 && line.codeUnitAt(index) == 0x20) {
      index++;
    }
    final runStart = index;
    while (index < line.length && line[index] == marker) {
      index++;
    }
    if (index - runStart < length) return false;
    return line.substring(index).trim().isEmpty;
  }
}

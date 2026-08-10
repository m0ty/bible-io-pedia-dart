import 'package:markdown/markdown.dart' as md;

import 'markdown_document.dart';

const _rawHtmlMarkerTag = 'bible-pedia-raw-html';
const _autolinkMarkerTag = 'bible-pedia-autolink';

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
    final normalized = _separateReferenceDefinitions(
      markdown.replaceAll('\r\n', '\n').replaceAll('\r', '\n'),
    );
    final parser = md.Document(
      inlineSyntaxes: [
        md.StrikethroughSyntax(),
        _MarkedAutolinkSyntax(),
        _MarkedRawHtmlSyntax(),
      ],
      encodeHtml: false,
    );
    final blocks = _documentBlocks(parser.parse(normalized));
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
  final definition = RegExp(r'^ {0,3}\[[^\]\r\n]+\]:\s*\S+');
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

List<MarkdownBlock> _documentBlocks(Iterable<md.Node> nodes) {
  final blocks = <MarkdownBlock>[];
  final pendingInlines = <md.Node>[];

  void flushInlines() {
    final inlines = _documentInlines(pendingInlines);
    pendingInlines.clear();
    if (inlines.isNotEmpty) blocks.add(MarkdownParagraph(inlines));
  }

  for (final node in nodes) {
    if (node is md.Element && _isBlockElement(node.tag)) {
      flushInlines();
      blocks.addAll(_documentBlock(node));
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

List<MarkdownBlock> _documentBlock(md.Element element) {
  final children = element.children ?? const <md.Node>[];
  switch (element.tag) {
    case 'p':
      final inlines = _documentInlines(children);
      return inlines.isEmpty ? const [] : [MarkdownParagraph(inlines)];
    case final heading when RegExp(r'^h[1-6]$').hasMatch(heading):
      return [
        MarkdownHeading(
          level: int.parse(heading.substring(1)),
          children: _documentInlines(children),
        ),
      ];
    case 'blockquote':
      return [MarkdownBlockQuote(_documentBlocks(children))];
    case 'ul':
    case 'ol':
      final items = <MarkdownListItem>[];
      for (final child in children.whereType<md.Element>()) {
        if (child.tag != 'li') continue;
        items.add(
          MarkdownListItem(_documentBlocks(child.children ?? const [])),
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
      return _documentBlocks(children);
  }
}

List<MarkdownInline> _documentInlines(Iterable<md.Node> nodes) {
  final inlines = <MarkdownInline>[];
  var nextLinkIsAutolink = false;
  for (final node in nodes) {
    if (node is md.Element && node.tag == _autolinkMarkerTag) {
      nextLinkIsAutolink = true;
      continue;
    }
    final converted = _documentInline(node, isAutolink: nextLinkIsAutolink);
    nextLinkIsAutolink = false;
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

List<MarkdownInline> _documentInline(md.Node node, {bool isAutolink = false}) {
  if (node is md.Text) {
    final text = node.text.replaceAll('\n', ' ');
    return text.isEmpty ? const [] : [MarkdownText(text)];
  }
  if (node is! md.Element) return const [];

  final children = _documentInlines(node.children ?? const <md.Node>[]);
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
        ),
      ];
    case 'img':
      final source = node.attributes['src'];
      if (source == null || source.isEmpty) return const [];
      return [
        MarkdownImage(
          source: source,
          altText: node.attributes['alt'] ?? '',
          title: node.attributes['title'],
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

bool _omitAutolinkFromPlainText(String destination) =>
    destination.startsWith('http://') ||
    destination.startsWith('https://') ||
    destination.startsWith('entry://');

final class _MarkedAutolinkSyntax extends md.AutolinkSyntax {
  @override
  bool onMatch(md.InlineParser parser, Match match) {
    parser.addNode(md.Element.empty(_autolinkMarkerTag));
    return super.onMatch(parser, match);
  }
}

final class _MarkedRawHtmlSyntax extends md.InlineHtmlSyntax {
  @override
  bool onMatch(md.InlineParser parser, Match match) {
    parser.addNode(md.Element.empty(_rawHtmlMarkerTag));
    return true;
  }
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

import 'entry_uri.dart';
import 'image_source.dart';

/// A platform-neutral, parsed representation of Bible Pedia Markdown.
///
/// The package owns these types so consumers do not depend on a particular
/// Markdown parser or UI framework. All collections are immutable.
final class BiblePediaDocument {
  BiblePediaDocument({
    required this.source,
    required this.plainText,
    required Iterable<MarkdownBlock> blocks,
  }) : blocks = List.unmodifiable(blocks);

  /// The Markdown source used to build this document.
  final String source;

  /// Canonical visible text using [BiblePediaMarkdown]'s search contract.
  final String plainText;

  /// Parsed block-level structure in source order.
  final List<MarkdownBlock> blocks;

  /// Every link in the document, including links nested in formatted text.
  List<MarkdownLink> get links =>
      List.unmodifiable(blocks.expand(_linksInBlock));

  /// Every Markdown image in the document, in source order.
  List<MarkdownImage> get images =>
      List.unmodifiable(blocks.expand(_imagesInBlock));
}

/// Base type for supported block-level Markdown constructs.
sealed class MarkdownBlock {
  const MarkdownBlock();
}

final class MarkdownParagraph extends MarkdownBlock {
  MarkdownParagraph(Iterable<MarkdownInline> children)
    : children = List.unmodifiable(children);

  final List<MarkdownInline> children;
}

final class MarkdownHeading extends MarkdownBlock {
  MarkdownHeading({
    required this.level,
    required Iterable<MarkdownInline> children,
  }) : assert(level >= 1 && level <= 6),
       children = List.unmodifiable(children);

  final int level;
  final List<MarkdownInline> children;
}

final class MarkdownBlockQuote extends MarkdownBlock {
  MarkdownBlockQuote(Iterable<MarkdownBlock> blocks)
    : blocks = List.unmodifiable(blocks);

  final List<MarkdownBlock> blocks;
}

final class MarkdownList extends MarkdownBlock {
  MarkdownList({
    required this.ordered,
    required Iterable<MarkdownListItem> items,
    this.start = 1,
  }) : assert(start >= 0),
       items = List.unmodifiable(items);

  final bool ordered;
  final int start;
  final List<MarkdownListItem> items;
}

final class MarkdownListItem {
  MarkdownListItem(Iterable<MarkdownBlock> blocks)
    : blocks = List.unmodifiable(blocks);

  final List<MarkdownBlock> blocks;
}

final class MarkdownCodeBlock extends MarkdownBlock {
  const MarkdownCodeBlock({required this.code, this.language});

  final String code;
  final String? language;
}

final class MarkdownThematicBreak extends MarkdownBlock {
  const MarkdownThematicBreak();
}

/// Base type for supported inline Markdown constructs.
sealed class MarkdownInline {
  const MarkdownInline();
}

final class MarkdownText extends MarkdownInline {
  const MarkdownText(this.text);

  final String text;
}

final class MarkdownEmphasis extends MarkdownInline {
  MarkdownEmphasis(Iterable<MarkdownInline> children)
    : children = List.unmodifiable(children);

  final List<MarkdownInline> children;
}

final class MarkdownStrong extends MarkdownInline {
  MarkdownStrong(Iterable<MarkdownInline> children)
    : children = List.unmodifiable(children);

  final List<MarkdownInline> children;
}

final class MarkdownStrikethrough extends MarkdownInline {
  MarkdownStrikethrough(Iterable<MarkdownInline> children)
    : children = List.unmodifiable(children);

  final List<MarkdownInline> children;
}

final class MarkdownCode extends MarkdownInline {
  const MarkdownCode(this.code);

  final String code;
}

final class MarkdownLink extends MarkdownInline {
  MarkdownLink({
    required this.destination,
    required Iterable<MarkdownInline> children,
    this.title,
    this.isAutolink = false,
  }) : children = List.unmodifiable(children);

  final String destination;
  final String? title;
  final List<MarkdownInline> children;

  /// Whether this link was authored with angle-bracket autolink syntax.
  ///
  /// This is syntactic information: an explicit link whose visible label
  /// happens to equal its destination is not an autolink.
  final bool isAutolink;

  /// A validated semantic entry link, or `null` for any other destination.
  PediaEntryUri? get entryUri => PediaEntryUri.tryParse(destination);

  /// The parsed destination when it is syntactically a URI.
  Uri? get uri => Uri.tryParse(destination);
}

final class MarkdownImage extends MarkdownInline {
  const MarkdownImage({
    required this.source,
    required this.altText,
    this.title,
  });

  final String source;
  final String altText;
  final String? title;

  /// A typed image source when the destination satisfies the media contract.
  EncyclopediaImageSource? get imageSource =>
      EncyclopediaImageSource.tryParse(source);
}

final class MarkdownLineBreak extends MarkdownInline {
  const MarkdownLineBreak({required this.hard});

  final bool hard;
}

Iterable<MarkdownLink> _linksInBlock(MarkdownBlock block) sync* {
  switch (block) {
    case MarkdownParagraph(:final children):
    case MarkdownHeading(:final children):
      yield* children.expand(_linksInInline);
    case MarkdownBlockQuote(:final blocks):
      yield* blocks.expand(_linksInBlock);
    case MarkdownList(:final items):
      for (final item in items) {
        yield* item.blocks.expand(_linksInBlock);
      }
    case MarkdownCodeBlock() || MarkdownThematicBreak():
      return;
  }
}

Iterable<MarkdownLink> _linksInInline(MarkdownInline inline) sync* {
  switch (inline) {
    case MarkdownLink(:final children):
      yield inline;
      yield* children.expand(_linksInInline);
    case MarkdownEmphasis(:final children):
    case MarkdownStrong(:final children):
    case MarkdownStrikethrough(:final children):
      yield* children.expand(_linksInInline);
    case MarkdownText() ||
        MarkdownCode() ||
        MarkdownImage() ||
        MarkdownLineBreak():
      return;
  }
}

Iterable<MarkdownImage> _imagesInBlock(MarkdownBlock block) sync* {
  switch (block) {
    case MarkdownParagraph(:final children):
    case MarkdownHeading(:final children):
      yield* children.expand(_imagesInInline);
    case MarkdownBlockQuote(:final blocks):
      yield* blocks.expand(_imagesInBlock);
    case MarkdownList(:final items):
      for (final item in items) {
        yield* item.blocks.expand(_imagesInBlock);
      }
    case MarkdownCodeBlock() || MarkdownThematicBreak():
      return;
  }
}

Iterable<MarkdownImage> _imagesInInline(MarkdownInline inline) sync* {
  switch (inline) {
    case MarkdownImage():
      yield inline;
    case MarkdownLink(:final children):
    case MarkdownEmphasis(:final children):
    case MarkdownStrong(:final children):
    case MarkdownStrikethrough(:final children):
      yield* children.expand(_imagesInInline);
    case MarkdownText() || MarkdownCode() || MarkdownLineBreak():
      return;
  }
}

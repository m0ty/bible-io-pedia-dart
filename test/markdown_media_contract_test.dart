import 'package:bible_pedia_dart/bible_pedia.dart';
import 'package:test/test.dart';

void main() {
  group('BiblePediaMarkdown', () {
    test('parses a platform-neutral block and inline document tree', () {
      final document = BiblePediaMarkdown.parse('''
# Witnesses

Read **strong** and *emphasized* text, ~~removed~~, `code`, and
[Abraham](entry://person/abraham "Profile").

> A quoted [promise](https://example.test/promise).

3. first
4. second

```dart
print('hello');
```
''');

      expect(document.blocks, [
        isA<MarkdownHeading>(),
        isA<MarkdownParagraph>(),
        isA<MarkdownBlockQuote>(),
        isA<MarkdownList>(),
        isA<MarkdownCodeBlock>(),
      ]);

      final heading = document.blocks.first as MarkdownHeading;
      expect(heading.level, 1);
      expect(heading.children.single, isA<MarkdownText>());

      final paragraph = document.blocks[1] as MarkdownParagraph;
      expect(paragraph.children, contains(isA<MarkdownStrong>()));
      expect(paragraph.children, contains(isA<MarkdownEmphasis>()));
      expect(paragraph.children, contains(isA<MarkdownStrikethrough>()));
      expect(paragraph.children, contains(isA<MarkdownCode>()));
      expect(paragraph.children, contains(isA<MarkdownLink>()));

      final list = document.blocks[3] as MarkdownList;
      expect(list.ordered, isTrue);
      expect(list.start, 3);
      expect(list.items, hasLength(2));

      final code = document.blocks.last as MarkdownCodeBlock;
      expect(code.language, 'dart');
      expect(code.code, "print('hello');");
      expect(document.plainText, contains('Witnesses'));
    });

    test('extracts typed entry, remote, and image destinations', () {
      final document = BiblePediaMarkdown.parse('''
[Abraham][person] and [source](https://example.test/source "Source")
![portrait](images/people/abraham.png "Portrait")

[person]: entry://person/abraham
''');

      expect(document.links, hasLength(2));
      expect(document.links.first.entryUri?.entryId, 'person/abraham');
      expect(document.links.last.uri?.host, 'example.test');
      expect(document.links.last.title, 'Source');
      expect(BiblePediaMarkdown.extractLinks(document.source), hasLength(2));

      expect(document.images, hasLength(1));
      expect(document.images.single.altText, 'portrait');
      expect(document.images.single.imageSource, isA<LocalImageSource>());
    });

    test('maps exact authored link and image spans across CRLF input', () {
      const markdown =
          '```text\r\n'
          '[not a link](entry://person/hidden)\r\n'
          '```\r\n'
          '[Abraham][person] and ![portrait](images/abraham.png)\r\n'
          '\r\n'
          '[person]: entry://person/abraham\r\n';

      final document = BiblePediaMarkdown.parse(markdown);
      final linkSpan = document.links.single.sourceSpan!;
      final imageSpan = document.images.single.sourceSpan!;

      expect(linkSpan.textIn(markdown), '[Abraham][person]');
      expect(linkSpan.startLine, 4);
      expect(linkSpan.startColumn, 1);
      expect(imageSpan.textIn(markdown), '![portrait](images/abraham.png)');
      expect(imageSpan.startLine, 4);
      expect(imageSpan.startColumn, 23);
    });

    test('keeps nested link and image spans independently exact', () {
      const markdown =
          '[![Portrait](images/portrait.png)](entry://person/abraham)';
      final document = BiblePediaMarkdown.parse(markdown);

      expect(document.links.single.sourceSpan!.textIn(markdown), markdown);
      expect(
        document.images.single.sourceSpan!.textIn(markdown),
        '![Portrait](images/portrait.png)',
      );
    });

    test('does not map shortcut-link spans to their definitions', () {
      const markdown = '''
[proof]: https://example.test/proof

Read [proof].
''';
      final link = BiblePediaMarkdown.parse(markdown).links.single;

      expect(link.sourceSpan!.textIn(markdown), '[proof]');
      expect(link.sourceSpan!.startLine, 3);
      expect(link.sourceSpan!.startColumn, 6);
    });

    test('preserves authored local image paths used by the manifest', () {
      const markdown = '![Portrait](<images/100% faith.png>)';
      final image = BiblePediaMarkdown.parse(markdown).images.single;

      expect(image.source, 'images/100% faith.png');
      expect(
        (image.imageSource! as LocalImageSource).portablePath,
        'images/100% faith.png',
      );
    });

    test('preserves whitespace decoded inside local image filenames', () {
      const markdown = '![Trailing](trailing.png.%20)';
      final image = BiblePediaMarkdown.parse(markdown).images.single;

      expect(image.source, 'trailing.png. ');
      expect(image.sourceSpan!.textIn(markdown), markdown);
    });

    test('produces canonical visible text without destinations or markup', () {
      const markdown = '''
# **Witnesses**

See [Abraham](entry://person/abraham), ![portrait](images/abraham.png).
> `covenant` &amp; <em>promise</em>

[hidden]: entry://person/hidden
''';

      expect(
        BiblePediaMarkdown.toPlainText(markdown),
        'Witnesses See Abraham, portrait. covenant & promise',
      );
      expect(markdownToPlainText(markdown), isNot(contains('entry://')));
    });

    test('retains labels for nested link destinations', () {
      expect(
        markdownToPlainText(
          '[Visible](https://example.test/a_(hidden)) and '
          '![Alt](<images/a)b.png>)',
        ),
        'Visible and Alt',
      );
    });

    test('preserves literal angle brackets while ignoring raw HTML', () {
      expect(
        markdownToPlainText(
          r'2 < 3 and 4 > 1; \<em>literal\</em>; '
          '<em>formatted</em><!-- hidden -->.',
        ),
        '2 < 3 and 4 > 1; <em>literal</em>; formatted.',
      );
    });

    test('omits block-scope HTML comments from canonical text', () {
      expect(markdownToPlainText('<!-- authoring note only -->'), isEmpty);
      expect(
        markdownToPlainText('<!-- hidden --> Visible prose'),
        'Visible prose',
      );
      expect(
        markdownToPlainText('<!-- hidden\nacross lines --> Still visible'),
        'Still visible',
      );
      expect(
        markdownToPlainText('<!-- a --> visible <!-- b --> tail'),
        'visible tail',
      );
    });

    test('distinguishes angle-bracket autolinks from explicit links', () {
      final document = BiblePediaMarkdown.parse('''
<https://example.test> [https://example.test](https://example.test)
<entry://person/abraham> [entry://person/abraham](entry://person/abraham)
''');

      expect(document.links.map((link) => link.isAutolink), [
        true,
        false,
        true,
        false,
      ]);
      expect(
        document.links.map((link) => link.sourceSpan!.textIn(document.source)),
        [
          '<https://example.test>',
          '[https://example.test](https://example.test)',
          '<entry://person/abraham>',
          '[entry://person/abraham](entry://person/abraham)',
        ],
      );
      expect(document.plainText, 'https://example.test entry://person/abraham');
    });

    test('omits scheme-case variants of angle-bracket autolinks', () {
      final document = BiblePediaMarkdown.parse(
        '<HTTPS://example.test/path> visible',
      );

      expect(document.links.single.isAutolink, isTrue);
      expect(document.plainText, 'visible');
    });

    test('does not preprocess reference definitions inside code fences', () {
      final document = BiblePediaMarkdown.parse('''
```text
line
[proof]: https://inside.test
```

[Proof][proof]
[proof]: https://outside.test
''');

      final code = document.blocks.first as MarkdownCodeBlock;
      expect(code.code, 'line\n[proof]: https://inside.test');
      expect(document.links.single.destination, 'https://outside.test');
    });

    test('retains escaped and code punctuation as visible text', () {
      expect(
        markdownToPlainText(
          r'\*literal\*, `a*b`, snake_case, and a*b but **strong**',
        ),
        '*literal*, a*b, snake_case, and a*b but strong',
      );
      expect(
        markdownToPlainText('''
~~~text
a_b | c*d
~~~
'''),
        'a_b | c*d',
      );
      expect(markdownToPlainText('`a\n*b*`'), 'a *b*');
      expect(
        markdownToPlainText('''
```text
a_b | c*d
'''),
        'a_b | c*d',
      );
      expect(
        markdownToPlainText('''
```text
a_b
~~~
'''),
        'a_b ~~~',
      );
    });

    test('supports escaped, nested, and shortcut reference labels', () {
      expect(
        markdownToPlainText(r'''
[Promise [kept]](entry://concept/promise)
[A \] label][proof], [Shortcut], and [Escaped \*name\*].

[proof]: https://example.test/proof
[shortcut]: entry://concept/shortcut
[escaped \*name\*]: entry://concept/escaped
'''),
        'Promise [kept] A ] label, Shortcut, and Escaped *name*.',
      );
    });

    test('gives inline links precedence over matching reference labels', () {
      expect(
        markdownToPlainText('''
[Visible](https://inline.test/path)
[visible]: https://reference.test/path
'''),
        'Visible',
      );
    });

    test('recursively reduces images nested inside links to alt text', () {
      expect(
        markdownToPlainText(r'''
[![Inline portrait](images/portrait.png)](entry://person/abraham)
[![Reference portrait][portrait]][profile]

[portrait]: images/portrait.png
[profile]: entry://person/abraham
'''),
        'Inline portrait Reference portrait',
      );
    });

    test('round-trips authored text that resembles protection tokens', () {
      const tokenLikeText = '\u{e000}0\u{e001} and \u{e000}999\u{e001}';
      expect(
        markdownToPlainText('$tokenLikeText, `a*b`, and \\*literal\\*'),
        '$tokenLikeText, a*b, and *literal*',
      );
      expect(
        markdownToPlainText('\u{e000}[](hidden)\u{e000}0\u{e001} and `code`'),
        '\u{e000}\u{e000}0\u{e001} and code',
      );
      expect(
        markdownToPlainText('&#xE000;0&#xE001; and `code`'),
        '\u{e000}0\u{e001} and code',
      );
    });
  });

  group('PediaEntryUri', () {
    final entry = EncyclopediaEntry(
      id: 'person/abraham',
      legacyIds: const ['Person_Abraham'],
      title: 'Abraham',
      type: EntryType.person,
      descriptionMarkdown: '',
      sourcePath: 'People/Abraham.md',
    );
    final dataset = BibleEncyclopediaBundle(
      languageCode: 'en',
      contentVersion: 'test',
      entries: [entry],
    );

    test('round-trips and resolves a canonical deep link', () {
      final target = PediaEntryUri.parse('entry://person/abraham');

      expect(target.entryId, 'person/abraham');
      expect(target.uri.scheme, 'entry');
      expect(target.toString(), 'entry://person/abraham');
      expect(target.resolve(dataset).kind, EntryResolutionKind.canonical);
    });

    test('keeps legacy resolution separate from safe canonical URIs', () {
      expect(
        dataset.resolveEntry('Person_Abraham').kind,
        EntryResolutionKind.legacyRedirect,
      );
      expect(PediaEntryUri.tryParse('entry://Person_Abraham'), isNull);
    });

    test('rejects encoded, decorated, traversing, and foreign links', () {
      for (final source in [
        'entry://person%2Fabraham',
        'entry://person/abraham?from=history',
        'entry://person/abraham#section',
        'entry://person/../secret',
        'https://example.test/person/abraham',
      ]) {
        expect(PediaEntryUri.tryParse(source), isNull, reason: source);
      }
    });
  });

  group('SafeLinkTarget', () {
    test('classifies canonical entry and credential-free HTTPS targets', () {
      final entry = SafeLinkTarget.classify('entry://person/abraham');
      final remote = SafeLinkTarget.classify(
        'https://example.test/source?q=promise#details',
      );

      expect(entry.target, isA<SafeEntryLinkTarget>());
      expect(
        (entry.target! as SafeEntryLinkTarget).entryUri.entryId,
        'person/abraham',
      );
      expect(remote.target, isA<SafeHttpsLinkTarget>());
      expect((remote.target! as SafeHttpsLinkTarget).uri.host, 'example.test');
    });

    test('returns stable rejection reasons for unsafe destinations', () {
      final cases = <String, SafeLinkRejection>{
        'entry://person/abraham?from=history':
            SafeLinkRejection.invalidEntryUri,
        'http://example.test': SafeLinkRejection.insecureHttp,
        'https://user@example.test': SafeLinkRejection.credentialsNotAllowed,
        'https:///missing-host': SafeLinkRejection.missingHost,
        'mailto:editor@example.test': SafeLinkRejection.unsupportedScheme,
        'https://example.test/a b': SafeLinkRejection.controlOrWhitespace,
      };

      for (final MapEntry(key: destination, value: rejection)
          in cases.entries) {
        final result = SafeLinkTarget.classify(destination);
        expect(result.isSafe, isFalse, reason: destination);
        expect(result.rejection, rejection, reason: destination);
      }
    });
  });

  group('EncyclopediaImageSource', () {
    test('returns typed local, remote, and inline sources', () {
      final local = EncyclopediaImageSource.parse(r'images\people\abraham.png');
      final remote = EncyclopediaImageSource.parse(
        'https://example.test/abraham.png',
      );
      final data = EncyclopediaImageSource.parse('data:image/png;base64,AA==');

      expect(local, isA<LocalImageSource>());
      expect(
        (local as LocalImageSource).portablePath,
        'images/people/abraham.png',
      );
      expect((remote as RemoteImageSource).uri.host, 'example.test');
      expect((data as DataImageSource).mimeType, 'image/png');
      expect(EncyclopediaImageSource.tryParse('../secret.png'), isNull);
    });

    test('rejects ambiguous or non-portable local image paths', () {
      for (final source in [
        '',
        '.',
        'images//a.png',
        'images/a:b.png',
        'images/CON.png',
        'images/trailing. ',
        'images/control\u{7f}.png',
      ]) {
        expect(
          EncyclopediaImageSource.tryParse(source),
          isNull,
          reason: source,
        );
      }
    });

    test('rejects malformed and contradictory data image MIME types', () {
      expect(EncyclopediaImageSource.tryParse('data:image/,x'), isNull);
      expect(
        () => EncyclopediaImage(
          source: 'data:image/png;base64,AA==',
          altText: 'inline',
          mimeType: 'image/jpeg',
        ),
        throwsArgumentError,
      );
      expect(
        () => EncyclopediaImage(
          source: 'data:image/png;base64,AA==',
          altText: 'inline',
          sha256: List.filled(64, '0').join(),
        ),
        throwsArgumentError,
      );
    });

    test('rejects raw whitespace and controls in URI image sources', () {
      for (final source in [
        'https://example.test/a b.png',
        'https://example.test/a\tb.png',
        'https://example.test/a\nb.png',
        'data:image/svg+xml,<svg> </svg>',
        'data:image/svg+xml,<svg>\n</svg>',
        'data:image/png;base64,AA==\u{7f}',
      ]) {
        expect(
          EncyclopediaImageSource.tryParse(source),
          isNull,
          reason: source,
        );
      }
    });

    test('image metadata and its typed source survive JSON', () {
      final image = EncyclopediaImage(
        source: 'images/abraham.png',
        altText: 'Abraham looking at the stars',
        caption: 'The promise to Abraham',
        credit: 'Example Museum',
        license: 'CC-BY-4.0',
        mimeType: 'image/png',
        aspectRatio: 1.5,
        sha256: List.filled(64, 'a').join(),
      );

      final restored = EncyclopediaImage.fromJson(image.toJson());
      expect(restored, image);
      expect(restored.imageSource, isA<LocalImageSource>());
    });
  });
}

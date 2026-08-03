import 'dart:convert';
import 'dart:io';

import 'package:bible_io_references/bible_io_references.dart';
import 'package:bible_pedia_dart/bible_pedia_io.dart';
import 'package:path/path.dart' as p;
import 'package:test/test.dart';

void main() {
  group('BibleCitation', () {
    test('preserves source text and Passage JSON', () {
      const sourceText = 'John 3:16,18-20';
      final citation = BibleCitation.parse(sourceText);

      final restored = BibleCitation.fromJson(citation.toJson());

      expect(restored, citation);
      expect(restored.sourceText, sourceText);
      expect(restored.passage, isA<VersePassage>());
    });

    test('reports malformed passage JSON as a FormatException', () {
      expect(
        () => BibleCitation.fromJson({
          'sourceText': 'John 3:16',
          'passage': {'type': 'not-a-passage'},
        }),
        throwsA(
          isA<FormatException>().having(
            (error) => error.message,
            'message',
            contains('"passage" is invalid'),
          ),
        ),
      );
    });
  });

  group('EncyclopediaEntry', () {
    test('round-trips complete JSON and defensively copies lists', () {
      final aliases = <String>['The Apostle'];
      final images = <EncyclopediaImage>[
        EncyclopediaImage(source: 'images/paul.jpg', altText: 'Paul'),
      ];
      final entry = _paulEntry(aliases: aliases, images: images);

      aliases.add('mutated');
      images.clear();
      final restored = EncyclopediaEntry.fromJson(entry.toJson());

      expect(restored, entry);
      expect(entry.aliases, ['The Apostle']);
      expect(entry.images, hasLength(1));
      expect(() => entry.aliases.add('blocked'), throwsUnsupportedError);
      expect(() => entry.images.clear(), throwsUnsupportedError);
    });

    test('requires supported schema version and typed fields', () {
      final json = _paulEntry().toJson()..['schemaVersion'] = 2;

      expect(
        () => EncyclopediaEntry.fromJson(json),
        throwsA(
          isA<FormatException>().having(
            (error) => error.message,
            'message',
            contains('unsupported "schemaVersion" 2'),
          ),
        ),
      );
    });
  });

  group('EncyclopediaImage', () {
    test('accepts safe local sources and supported URIs', () {
      for (final source in [
        'images/people/paul.jpg',
        'images/100% faith.png',
        r'images\people\paul.jpg',
        'https://example.org/paul.jpg',
        'http://example.org/paul.jpg',
        'data:image/png;base64,AA==',
      ]) {
        expect(
          EncyclopediaImage(source: source, altText: 'Paul').source,
          source,
        );
      }
    });

    test('rejects absolute, traversal, and unsupported URI sources', () {
      for (final source in [
        '../secret.png',
        'images/../../secret.png',
        r'images\..\secret.png',
        '/absolute/secret.png',
        r'C:\absolute\secret.png',
        '%2e%2e/secret.png',
        '%252e%252e/secret.png',
        ' /absolute/secret.png',
        'file:///secret.png',
        'ftp://example.org/secret.png',
        'data:text/plain;base64,SGVsbG8=',
      ]) {
        expect(
          () => EncyclopediaImage(source: source, altText: ''),
          throwsArgumentError,
          reason: source,
        );
      }
    });

    test('reports an unsafe JSON source as a FormatException', () {
      expect(
        () => EncyclopediaImage.fromJson({
          'source': '../secret.png',
          'altText': '',
        }),
        throwsA(
          isA<FormatException>().having(
            (error) => error.message,
            'message',
            contains('"source" is invalid'),
          ),
        ),
      );
    });
  });

  group('BibleEncyclopedia', () {
    test('looks up, filters, and searches entries', () {
      final paul = _paulEntry();
      final jerusalem = EncyclopediaEntry(
        id: 'location-jerusalem',
        title: 'Jerusalem',
        type: EntryType.location,
        descriptionMarkdown: 'A city in Judah.',
        aliases: const ['City of David'],
        tags: const ['CITY'],
        sourcePath: 'Locations/Jerusalem.md',
      );
      final encyclopedia = BibleEncyclopedia([paul, jerusalem]);

      expect(encyclopedia.entryById('person-paul'), same(paul));
      expect(encyclopedia['missing'], isNull);
      expect(encyclopedia.entriesOfType(EntryType.location), [jerusalem]);
      expect(encyclopedia.search('APOSTLE'), [paul]);
      expect(encyclopedia.search('city'), [jerusalem]);
      expect(encyclopedia.search('  '), [paul, jerusalem]);
      expect(
        () => encyclopedia.entriesOfType(EntryType.person).clear(),
        throwsUnsupportedError,
      );
    });

    test('rejects duplicate IDs', () {
      expect(
        () => BibleEncyclopedia([_paulEntry(), _paulEntry()]),
        throwsArgumentError,
      );
    });
  });

  group('JsonEncyclopediaRepository', () {
    late Directory root;

    setUp(() async {
      root = await Directory.systemTemp.createTemp('bible-pedia-test-');
      addTearDown(() => root.delete(recursive: true));
    });

    test('loads manifest paths and validates entry metadata', () async {
      final entry = _paulEntry(relatedEntries: const []);
      final entryPath = p.join(root.path, 'entries', 'person', 'paul.json');
      await Directory(p.dirname(entryPath)).create(recursive: true);
      await File(entryPath).writeAsString(jsonEncode(entry.toJson()));
      await File(p.join(root.path, 'manifest.json')).writeAsString(
        jsonEncode({
          'schemaVersion': 1,
          'entries': [
            {
              'id': entry.id,
              'title': entry.title,
              'type': entry.type.name,
              'path': 'entries/person/paul.json',
            },
          ],
        }),
      );

      final encyclopedia = await JsonEncyclopediaRepository(root.path).load();

      expect(encyclopedia.entries, [entry]);
    });

    test(
      'rejects a manifest whose metadata disagrees with its entry',
      () async {
        final entry = _paulEntry(relatedEntries: const []);
        await File(
          p.join(root.path, 'paul.json'),
        ).writeAsString(jsonEncode(entry.toJson()));
        await File(p.join(root.path, 'manifest.json')).writeAsString(
          jsonEncode({
            'schemaVersion': 1,
            'entries': [
              {
                'id': entry.id,
                'title': 'Different title',
                'type': entry.type.name,
                'path': 'paul.json',
              },
            ],
          }),
        );

        expect(
          JsonEncyclopediaRepository(root.path).load,
          throwsA(
            isA<FormatException>().having(
              (error) => error.message,
              'message',
              contains('does not match entry title'),
            ),
          ),
        );
      },
    );

    test('rejects a structured link to an unknown entry ID', () async {
      final entry = _paulEntry();
      await File(
        p.join(root.path, 'paul.json'),
      ).writeAsString(jsonEncode(entry.toJson()));
      await File(p.join(root.path, 'manifest.json')).writeAsString(
        jsonEncode({
          'schemaVersion': 1,
          'entries': [
            {
              'id': entry.id,
              'title': entry.title,
              'type': entry.type.name,
              'path': 'paul.json',
            },
          ],
        }),
      );

      expect(
        JsonEncyclopediaRepository(root.path).load,
        throwsA(
          isA<FormatException>().having(
            (error) => error.message,
            'message',
            contains('points to unknown entry ID "location-jerusalem"'),
          ),
        ),
      );
    });

    test('rejects an entry symlink that resolves outside the root', () async {
      final outside = await Directory.systemTemp.createTemp(
        'bible-pedia-outside-',
      );
      addTearDown(() => outside.delete(recursive: true));

      final entry = _paulEntry();
      final outsideEntry = File(p.join(outside.path, 'paul.json'));
      await outsideEntry.writeAsString(jsonEncode(entry.toJson()));
      final linkedEntry = Link(p.join(root.path, 'linked-paul.json'));
      try {
        await linkedEntry.create(outsideEntry.path);
      } on FileSystemException catch (error) {
        markTestSkipped('symbolic links unavailable: ${error.message}');
        return;
      }

      await File(p.join(root.path, 'manifest.json')).writeAsString(
        jsonEncode({
          'schemaVersion': 1,
          'entries': [
            {
              'id': entry.id,
              'title': entry.title,
              'type': entry.type.name,
              'path': 'linked-paul.json',
            },
          ],
        }),
      );

      await expectLater(
        JsonEncyclopediaRepository(root.path).load(),
        throwsA(
          isA<FormatException>().having(
            (error) => error.message,
            'message',
            contains('resolves outside the repository root'),
          ),
        ),
      );
    });
  });
}

EncyclopediaEntry _paulEntry({
  Iterable<String> aliases = const ['The Apostle'],
  Iterable<EncyclopediaImage> images = const [],
  Iterable<EntryLink>? relatedEntries,
}) => EncyclopediaEntry(
  id: 'person-paul',
  title: 'Paul',
  type: EntryType.person,
  descriptionMarkdown: 'An **apostle** to the nations.',
  aliases: aliases,
  images: images,
  bibleReferences: [BibleCitation.parse('Acts 9:1-9')],
  relatedEntries:
      relatedEntries ??
      [
        EntryLink(
          target: 'Jerusalem',
          label: 'Jerusalem',
          entryId: 'location-jerusalem',
        ),
      ],
  tags: const ['apostle'],
  sourcePath: 'People/Paul.md',
);

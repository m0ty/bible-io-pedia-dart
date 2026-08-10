import 'dart:convert';
import 'dart:io';

import 'package:bible_io_references/bible_io_references.dart';
import 'package:bible_pedia_dart/bible_pedia_io.dart';
import 'package:path/path.dart' as p;
import 'package:test/test.dart';

void main() {
  group('PediaEntryId', () {
    test('accepts canonical URL-safe IDs and has value semantics', () {
      expect(PediaEntryId('person/paul'), PediaEntryId('person/paul'));
      expect(PediaEntryId('12-tribes').toJson(), '12-tribes');
      expect(PediaEntryId.isValid('event/resurrection-2'), isTrue);
    });

    test('rejects non-canonical IDs', () {
      for (final id in [
        '',
        'Person/paul',
        'person paul',
        'person//paul',
        'person/-paul',
        'person/paul-',
        'person/paul_1',
      ]) {
        expect(() => PediaEntryId(id), throwsArgumentError, reason: id);
      }
    });
  });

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

    test('round-trips citation roles and defaults old JSON to mention', () {
      final citation = BibleCitation(
        sourceText: 'John 3:16',
        passage: Passage.parse('John 3:16'),
        role: CitationRole.keyPassage,
      );

      expect(BibleCitation.fromJson(citation.toJson()), citation);
      final legacyJson = citation.toJson()..remove('role');
      expect(BibleCitation.fromJson(legacyJson).role, CitationRole.mention);
    });

    test('reports invalid citation roles separately from passages', () {
      final json = BibleCitation.parse('John 3:16').toJson()
        ..['role'] = 'primary';

      expect(
        () => BibleCitation.fromJson(json),
        throwsA(
          isA<FormatException>()
              .having(
                (error) => error.message,
                'message',
                contains('"role" is invalid'),
              )
              .having(
                (error) => error.message,
                'message',
                isNot(contains('"passage" is invalid')),
              ),
        ),
      );
    });
  });

  group('EncyclopediaEntry', () {
    test('round-trips complete JSON and defensively copies lists', () {
      final aliases = <String>['The Apostle'];
      final legacyIds = <String>['person/saul-of-tarsus'];
      final images = <EncyclopediaImage>[
        EncyclopediaImage(source: 'images/paul.jpg', altText: 'Paul'),
      ];
      final entry = _paulEntry(
        aliases: aliases,
        legacyIds: legacyIds,
        images: images,
        categoryId: 'apostles',
      );

      aliases.add('mutated');
      legacyIds.clear();
      images.clear();
      final restored = EncyclopediaEntry.fromJson(entry.toJson());

      expect(restored, entry);
      expect(entry.pediaId, PediaEntryId('person-paul'));
      expect(entry.legacyIds, ['person/saul-of-tarsus']);
      expect(entry.categoryId, 'apostles');
      expect(entry.aliases, ['The Apostle']);
      expect(entry.images, hasLength(1));
      expect(() => entry.legacyIds.clear(), throwsUnsupportedError);
      expect(() => entry.aliases.add('blocked'), throwsUnsupportedError);
      expect(() => entry.images.clear(), throwsUnsupportedError);
    });

    test('defaults category IDs and rejects malformed identity metadata', () {
      expect(_paulEntry().categoryId, 'person');
      final legacyJson = _paulEntry().toJson()
        ..remove('legacyIds')
        ..remove('categoryId');
      final legacyEntry = EncyclopediaEntry.fromJson(legacyJson);
      expect(legacyEntry.legacyIds, isEmpty);
      expect(legacyEntry.categoryId, 'person');

      expect(() => _paulEntry(id: 'Person/Paul'), throwsArgumentError);
      expect(
        () => _paulEntry(legacyIds: const ['person-paul']),
        throwsArgumentError,
      );
      expect(
        () => _paulEntry(categoryId: 'Church Leaders'),
        throwsArgumentError,
      );

      final json = _paulEntry().toJson()..['id'] = 'person/Bad ID';
      expect(
        () => EncyclopediaEntry.fromJson(json),
        throwsA(
          isA<FormatException>().having(
            (error) => error.message,
            'message',
            contains('invalid encyclopedia entry'),
          ),
        ),
      );
    });

    test('requires supported schema version and typed fields', () {
      final json = _paulEntry().toJson()..['schemaVersion'] = 2;

      expect(
        () => EncyclopediaEntry.fromJson(json),
        throwsA(
          isA<UnsupportedEncyclopediaSchemaException>()
              .having((error) => error.artifact, 'artifact', 'entry')
              .having((error) => error.actualVersion, 'actualVersion', 2),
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
      expect(encyclopedia.outgoingLinksFrom('person-paul'), [jerusalem]);
      expect(encyclopedia.backlinksTo('location-jerusalem'), [paul]);
      expect(encyclopedia.neighborsOf('person-paul'), [jerusalem]);
      expect(
        () => encyclopedia.backlinksTo('location-jerusalem').clear(),
        throwsUnsupportedError,
      );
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

    test('resolves legacy IDs and rejects redirect collisions', () {
      final paul = _paulEntry(
        legacyIds: const ['person/saul-of-tarsus', 'Person_Paul'],
      );
      final encyclopedia = BibleEncyclopedia([paul]);

      expect(encyclopedia.entryById('person/saul-of-tarsus'), same(paul));
      expect(encyclopedia.entryById('Person_Paul'), same(paul));
      expect(
        () => BibleEncyclopedia([
          paul,
          EncyclopediaEntry(
            id: 'person/saul-of-tarsus',
            title: 'Conflicting entry',
            type: EntryType.person,
            descriptionMarkdown: '',
            sourcePath: 'conflict.md',
          ),
        ]),
        throwsA(
          isA<ArgumentError>().having(
            (error) => error.message,
            'message',
            contains('collides'),
          ),
        ),
      );
    });

    test('resolves historical IDs used by structured links', () {
      final target = _paulEntry(
        legacyIds: const ['Person_Paul'],
        relatedEntries: const [],
      );
      final source = EncyclopediaEntry(
        id: 'concept/source',
        title: 'Source',
        type: EntryType.concept,
        descriptionMarkdown: '',
        relatedEntries: [
          EntryLink(target: 'Paul', label: 'Paul', entryId: 'Person_Paul'),
        ],
        sourcePath: 'Concepts/Source.md',
      );
      final bundle = BibleEncyclopediaBundle(
        languageCode: 'en',
        contentVersion: 'test',
        entries: [source, target],
      );
      final restored = BibleEncyclopediaBundle.fromJson(bundle.toJson());

      expect(
        restored.entries.first.relatedEntries.single.entryId,
        'Person_Paul',
      );
      expect(restored.encyclopedia.entryById('Person_Paul'), target);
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

      final artifact = await JsonEncyclopediaRepository(root.path).load();
      final encyclopedia = artifact.dataset;

      expect(encyclopedia.entries, [entry]);
      expect(encyclopedia.languageCode, 'und');
      expect(encyclopedia.contentVersion, 'legacy-unspecified');
    });

    test('requires local resources below the declared resource root', () async {
      final entry = _paulEntry(
        relatedEntries: const [],
        images: [
          EncyclopediaImage(source: 'images/people/paul.png', altText: 'Paul'),
        ],
      );
      await _writeSingleEntryRepository(root, entry);

      await expectLater(
        JsonEncyclopediaRepository(root.path).load(),
        throwsA(
          isA<FormatException>().having(
            (error) => error.message,
            'message',
            contains('missing local resource'),
          ),
        ),
      );
    });

    test(
      'supports an explicit vault resource root for no-copy output',
      () async {
        final vault = await Directory.systemTemp.createTemp(
          'bible-pedia-vault-',
        );
        addTearDown(() => vault.delete(recursive: true));
        final image = File(p.join(vault.path, 'images', 'people', 'paul.png'));
        await image.parent.create(recursive: true);
        await image.writeAsBytes([1, 2, 3, 4]);
        final entry = _paulEntry(
          relatedEntries: const [],
          images: [
            EncyclopediaImage(
              source: 'images/people/paul.png',
              altText: 'Paul',
            ),
          ],
        );
        await _writeSingleEntryRepository(root, entry);

        final artifact = await JsonEncyclopediaRepository.fromDirectory(
          root,
          resourceDirectory: vault,
        ).load();
        final source = entry.images.single.imageSource as LocalImageSource;
        final resource = artifact.resolveLocalImage(source);

        expect(resource.uri.isScheme('file'), isTrue);
        expect(
          File.fromUri(resource.uri).path,
          p.normalize(image.absolute.path),
        );
        expect(resource.file.hasIntegrity, isTrue);
        expect(resource.file.byteLength, 4);
      },
    );

    test(
      'rejects a local-resource symlink outside its resource root',
      () async {
        final outside = await Directory.systemTemp.createTemp(
          'bible-pedia-resource-outside-',
        );
        addTearDown(() => outside.delete(recursive: true));
        final outsideImage = File(p.join(outside.path, 'paul.png'));
        await outsideImage.writeAsBytes([1, 2, 3]);
        final imageDirectory = Directory(p.join(root.path, 'images'));
        await imageDirectory.create();
        final linkedImage = Link(p.join(imageDirectory.path, 'paul.png'));
        try {
          await linkedImage.create(outsideImage.path);
        } on FileSystemException catch (error) {
          markTestSkipped('symbolic links unavailable: ${error.message}');
          return;
        }
        final entry = _paulEntry(
          relatedEntries: const [],
          images: [
            EncyclopediaImage(source: 'images/paul.png', altText: 'Paul'),
          ],
        );
        await _writeSingleEntryRepository(root, entry);

        await expectLater(
          JsonEncyclopediaRepository(root.path).load(),
          throwsA(
            isA<FormatException>().having(
              (error) => error.message,
              'message',
              contains('resolves outside the repository resource root'),
            ),
          ),
        );
      },
    );

    test(
      'rejects a non-file bundle instead of using legacy metadata',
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
                'title': entry.title,
                'type': entry.type.name,
                'path': 'paul.json',
              },
            ],
          }),
        );
        await Directory(p.join(root.path, 'encyclopedia.bundle.json')).create();

        await expectLater(
          JsonEncyclopediaRepository(root.path).load(),
          throwsA(
            isA<FormatException>().having(
              (error) => error.message,
              'message',
              contains('must be a regular file'),
            ),
          ),
        );
      },
    );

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

    test('validates optional stable identity manifest metadata', () async {
      final entry = _paulEntry(
        legacyIds: const ['person/saul'],
        relatedEntries: const [],
        categoryId: 'apostles',
      );
      await File(
        p.join(root.path, 'paul.json'),
      ).writeAsString(jsonEncode(entry.toJson()));
      await File(p.join(root.path, 'manifest.json')).writeAsString(
        jsonEncode({
          'schemaVersion': 1,
          'entries': [
            {
              'id': entry.id,
              'legacyIds': ['person/old-paul'],
              'title': entry.title,
              'type': entry.type.name,
              'categoryId': 'people',
              'path': 'paul.json',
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
            contains('manifest legacyIds'),
          ),
        ),
      );
    });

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
  String id = 'person-paul',
  Iterable<String> aliases = const ['The Apostle'],
  Iterable<String> legacyIds = const [],
  Iterable<EncyclopediaImage> images = const [],
  Iterable<EntryLink>? relatedEntries,
  String? categoryId,
}) => EncyclopediaEntry(
  id: id,
  legacyIds: legacyIds,
  title: 'Paul',
  type: EntryType.person,
  categoryId: categoryId,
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

Future<void> _writeSingleEntryRepository(
  Directory root,
  EncyclopediaEntry entry,
) async {
  final entryPath = p.join(root.path, 'entries', 'entry.json');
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
          'path': 'entries/entry.json',
        },
      ],
    }),
  );
}

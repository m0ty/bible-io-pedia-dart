import 'dart:convert';
import 'dart:io';

import 'package:bible_io_references/bible_io_references.dart';
import 'package:bible_pedia_dart/bible_pedia_io.dart';
import 'package:path/path.dart' as p;
import 'package:test/test.dart';

void main() {
  group('BiblePediaDataset', () {
    test('keeps metadata and runtime operations on one object', () {
      final target = _entry(
        id: 'person/paul',
        legacyIds: const ['person/saul'],
        tags: const ['apostle'],
      );
      final source = _entry(
        id: 'concept/mentor',
        relatedEntries: [
          EntryLink(
            target: 'Paul',
            label: 'Mentored by Paul',
            entryId: 'person/saul',
            kind: 'mentor',
          ),
        ],
      );
      final BiblePediaDataset dataset = BibleEncyclopediaBundle(
        datasetId: 'test-pedia',
        languageCode: 'en',
        contentVersion: '2.0.0',
        entries: [source, target],
        coverage: EditorialCoverage.gospels(),
        rights: ContentRights(
          license: 'CC-BY-4.0',
          attribution: 'Test contributors',
        ),
      );

      expect(dataset.datasetId, 'test-pedia');
      expect(dataset.languageCode, 'en');
      expect(dataset.rights.license, 'CC-BY-4.0');
      expect(dataset.length, 2);
      expect(dataset.typeCounts[EntryType.person], 1);
      expect(dataset.categoryById('person')?.entryType, EntryType.person);
      expect(dataset.entryById('person/saul'), same(target));
      expect(dataset.search('apostle'), [target]);
      expect(
        dataset.searchResult(EncyclopediaQuery(text: 'Paul')).hits.single.entry,
        same(target),
      );
      expect(
        dataset
            .entriesForChapter(book: BibleBookEnum.john, chapter: 3)
            .matches
            .map((match) => match.entry),
        [target],
      );
      expect(
        dataset
            .entriesForPassage(Passage.parse('John 3:16'))
            .matches
            .single
            .entry,
        same(target),
      );
      expect(dataset.outgoingLinksFrom(source.id), [target]);
      expect(JsonEncyclopediaRepository('unused'), isA<BiblePediaSource>());
    });

    test('distinguishes canonical, historical, and missing IDs', () {
      final entry = _entry(id: 'person/paul', legacyIds: const ['person/saul']);
      final dataset = BibleEncyclopediaBundle(
        languageCode: 'en',
        contentVersion: 'test',
        entries: [entry],
      );

      final canonical = dataset.resolveEntry('person/paul');
      expect(canonical.kind, EntryResolutionKind.canonical);
      expect(canonical.requestedId, 'person/paul');
      expect(canonical.canonicalId, 'person/paul');
      expect(canonical.entry, same(entry));
      expect(canonical.isResolved, isTrue);
      expect(canonical.isRedirect, isFalse);

      final redirect = dataset.resolveEntry('person/saul');
      expect(redirect.kind, EntryResolutionKind.legacyRedirect);
      expect(redirect.requestedId, 'person/saul');
      expect(redirect.canonicalId, 'person/paul');
      expect(redirect.entry, same(entry));
      expect(redirect.isRedirect, isTrue);

      final missing = dataset.resolveEntry('person/missing');
      expect(missing.kind, EntryResolutionKind.missing);
      expect(missing.requestedId, 'person/missing');
      expect(missing.canonicalId, isNull);
      expect(missing.entry, isNull);
      expect(missing.isResolved, isFalse);
    });

    test(
      'repository sources return the bundled dataset with metadata',
      () async {
        final root = await Directory.systemTemp.createTemp(
          'bible-pedia-dataset-',
        );
        addTearDown(() => root.delete(recursive: true));
        final entry = _entry(id: 'person/paul');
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
                'categoryId': entry.categoryId,
                'path': 'paul.json',
              },
            ],
          }),
        );
        final bundle = BibleEncyclopediaBundle(
          datasetId: 'source-test',
          languageCode: 'he',
          contentVersion: '3.1.4',
          entries: [entry],
          rights: ContentRights(
            license: 'CC-BY-4.0',
            attribution: 'Source test',
          ),
        );
        await File(
          p.join(root.path, 'encyclopedia.bundle.json'),
        ).writeAsString(bundle.toJsonString());

        final BiblePediaSource source =
            JsonEncyclopediaRepository.fromDirectory(root);
        final artifact = await source.load();
        final dataset = artifact.dataset;

        expect(artifact.resourceRoot.uri.isScheme('file'), isTrue);
        expect(dataset, isA<BibleEncyclopediaBundle>());
        expect(dataset.datasetId, 'source-test');
        expect(dataset.languageCode, 'he');
        expect(dataset.contentVersion, '3.1.4');
        expect(dataset.rights.attribution, 'Source test');
        expect(dataset.entries, [entry]);
      },
    );
  });

  group('EntryRelationship', () {
    test('preserves originating link details in both directions', () {
      final target = _entry(
        id: 'person/paul',
        legacyIds: const ['person/saul'],
      );
      final source = _entry(
        id: 'concept/mentor',
        relatedEntries: [
          EntryLink(
            target: 'Paul',
            label: 'Teacher',
            entryId: 'person/saul',
            kind: 'mentor',
          ),
        ],
      );
      final encyclopedia = BibleEncyclopedia([source, target]);

      final outgoing = encyclopedia.outgoingRelationshipsFrom(source.id).single;
      expect(outgoing.source, same(source));
      expect(outgoing.target, same(target));
      expect(outgoing.relatedEntry, same(target));
      expect(outgoing.label, 'Teacher');
      expect(outgoing.kind, 'mentor');
      expect(outgoing.direction, EntryRelationshipDirection.outgoing);

      final incoming = encyclopedia
          .backlinkRelationshipsTo('person/saul')
          .single;
      expect(incoming.source, same(source));
      expect(incoming.target, same(target));
      expect(incoming.relatedEntry, same(source));
      expect(incoming.label, 'Teacher');
      expect(incoming.kind, 'mentor');
      expect(incoming.direction, EntryRelationshipDirection.incoming);
      expect(encyclopedia.relationshipsOf(target.id), [incoming]);
      expect(
        encyclopedia.outgoingRelationshipsFrom(source.id).clear,
        throwsUnsupportedError,
      );
    });

    test('retains self-link edges without adding legacy graph neighbors', () {
      final entry = _entry(
        id: 'concept/reflection',
        relatedEntries: [
          EntryLink(
            target: 'Reflection',
            label: 'Self reference',
            entryId: 'concept/reflection',
            kind: 'reflexive',
          ),
        ],
      );
      final encyclopedia = BibleEncyclopedia([entry]);

      final outgoing = encyclopedia.outgoingRelationshipsFrom(entry.id).single;
      final incoming = encyclopedia.incomingRelationshipsTo(entry.id).single;
      expect(outgoing.source, same(entry));
      expect(outgoing.target, same(entry));
      expect(outgoing.kind, 'reflexive');
      expect(outgoing.direction, EntryRelationshipDirection.outgoing);
      expect(incoming.source, same(entry));
      expect(incoming.target, same(entry));
      expect(incoming.direction, EntryRelationshipDirection.incoming);
      expect(encyclopedia.relationshipsOf(entry.id), [outgoing, incoming]);

      expect(encyclopedia.outgoingLinksFrom(entry.id), isEmpty);
      expect(encyclopedia.backlinksTo(entry.id), isEmpty);
      expect(encyclopedia.neighborsOf(entry.id), isEmpty);
    });

    test('optional kind is backward-compatible in JSON', () {
      final legacy = EntryLink.fromJson({
        'target': 'Paul',
        'label': 'Paul',
        'entryId': 'person/paul',
      });
      final typed = EntryLink(
        target: 'Paul',
        label: 'Teacher',
        entryId: 'person/paul',
        kind: 'mentor',
      );

      expect(legacy.kind, isNull);
      expect(legacy.toJson(), isNot(contains('kind')));
      expect(EntryLink.fromJson(typed.toJson()), typed);
      expect(typed.toJson()['kind'], 'mentor');
    });
  });
}

EncyclopediaEntry _entry({
  required String id,
  Iterable<String> legacyIds = const [],
  Iterable<String> tags = const [],
  Iterable<EntryLink> relatedEntries = const [],
}) => EncyclopediaEntry(
  id: id,
  legacyIds: legacyIds,
  title: id,
  type: id.startsWith('person/') ? EntryType.person : EntryType.concept,
  descriptionMarkdown: '',
  bibleReferences: id == 'person/paul'
      ? [BibleCitation.parse('John 3:16')]
      : const [],
  relatedEntries: relatedEntries,
  tags: tags,
  sourcePath: '$id.md',
);

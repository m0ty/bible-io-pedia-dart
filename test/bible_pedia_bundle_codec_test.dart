import 'package:bible_pedia_dart/bible_pedia.dart';
import 'package:test/test.dart';

void main() {
  const codec = BiblePediaBundleCodec();

  group('BiblePediaBundleCodec', () {
    test('owns parsed, text, and UTF-8 bundle serialization', () {
      final bundle = _bundle();

      expect(codec.decode(codec.encode(bundle)), bundle);
      expect(codec.decodeString(codec.encodeString(bundle)), bundle);
      expect(codec.decodeUtf8(codec.encodeUtf8(bundle)), bundle);
      expect(
        codec.encodeString(bundle),
        codec.encodeString(bundle),
        reason: 'encoding is deterministic for a fixed entry order',
      );
      expect(
        codec.encodeString(bundle, prettyPrint: true),
        contains('\n  "schemaVersion"'),
      );
    });

    test('keeps malformed JSON and UTF-8 errors contextual', () {
      expect(
        () => codec.decodeString('{bad'),
        throwsA(
          isA<InvalidEncyclopediaContentException>().having(
            (error) => error.message,
            'message',
            contains('invalid encyclopedia bundle JSON'),
          ),
        ),
      );
      expect(
        () => codec.decodeUtf8([0xc3, 0x28]),
        throwsA(
          isA<InvalidEncyclopediaContentException>().having(
            (error) => error.message,
            'message',
            contains('valid UTF-8'),
          ),
        ),
      );
    });
  });

  test('deprecated aggregate aliases remain extension-only migration aids', () {
    final BiblePediaDataset dataset = _bundle();
    final source = dataset.entryById('concept/teacher')!;
    final target = dataset.entryById('person/paul')!;
    final query = EncyclopediaQuery(text: 'apostle');

    expect(dataset.findById(target.id), same(target));
    expect(dataset[target.id], same(target));
    expect(dataset.filterByType(EntryType.person), [target]);
    expect(dataset.search('apostle'), [target]);
    expect(dataset.searchHits(query), dataset.searchResult(query).hits);
    expect(dataset.query(query), dataset.searchResult(query).hits);
    expect(dataset.searchResults(query), dataset.searchResult(query));
    expect(dataset.outgoingLinksFrom(source.id), [target]);
    expect(dataset.backlinksTo(target.id), [source]);
    expect(dataset.neighborsOf(source.id), [target]);
    expect(
      dataset.relationshipsFrom(source.id),
      dataset.outgoingRelationshipsFrom(source.id),
    );
    expect(
      dataset.relationshipsTo(target.id),
      dataset.incomingRelationshipsTo(target.id),
    );
  });
}

BibleEncyclopediaBundle _bundle() {
  final target = EncyclopediaEntry(
    id: 'person/paul',
    title: 'Paul',
    type: EntryType.person,
    descriptionMarkdown: 'Apostle to the nations.',
    sourcePath: 'People/Paul.md',
  );
  final source = EncyclopediaEntry(
    id: 'concept/teacher',
    title: 'Teacher',
    type: EntryType.concept,
    descriptionMarkdown: 'A teacher.',
    relatedEntries: [
      EntryLink(
        target: target.title,
        label: 'Taught by Paul',
        entryId: target.id,
        kind: 'teacher',
      ),
    ],
    sourcePath: 'Concepts/Teacher.md',
  );
  return BibleEncyclopediaBundle(
    languageCode: 'en',
    contentVersion: 'test',
    entries: [source, target],
  );
}

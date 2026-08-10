import 'dart:convert';
import 'dart:typed_data';

import 'package:bible_io_references/bible_io_references.dart';
import 'package:bible_pedia_dart/bible_pedia.dart';
import 'package:test/test.dart';

void main() {
  test(
    'decodes and queries a synthetic 10,000-entry artifact within a CI budget',
    () {
      const count = 10000;
      final bundleBytes = _syntheticBundleBytes(count);

      final decodeWatch = Stopwatch()..start();
      final dataset = const BiblePediaBundleCodec().decodeUtf8(bundleBytes);
      decodeWatch.stop();

      expect(dataset.entries, hasLength(count));
      expect(dataset.entryById('concept/item-09999')?.title, 'Item 09999');

      final queryWatch = Stopwatch()..start();
      for (var iteration = 0; iteration < 200; iteration++) {
        expect(
          dataset
              .entriesForChapter(book: BibleBookEnum.john, chapter: 3)
              .matches,
          hasLength(100),
        );
        expect(dataset.relationshipsOf('concept/item-09999'), hasLength(1));
      }
      final broadSearch = dataset.searchResult(
        EncyclopediaQuery(text: 'Item', limit: 10),
      );
      final exactSearch = dataset.searchResult(
        EncyclopediaQuery(text: 'Item 09999', limit: 10),
      );
      queryWatch.stop();

      expect(broadSearch.totalCount, count);
      expect(broadSearch.hits, hasLength(10));
      expect(broadSearch.nextCursor, isNotNull);
      expect(exactSearch.hits.single.entry.id, 'concept/item-09999');
      expect(
        decodeWatch.elapsed,
        lessThan(const Duration(seconds: 30)),
        reason: '10,000-entry JSON decode and eager index construction',
      );
      expect(
        queryWatch.elapsed,
        lessThan(const Duration(seconds: 10)),
        reason: 'indexed passage/relationship lookups and one full search',
      );
    },
    timeout: const Timeout(Duration(minutes: 1)),
  );
}

Uint8List _syntheticBundleBytes(int count) {
  final codec = const BiblePediaBundleCodec();
  final skeleton = BibleEncyclopediaBundle(
    datasetId: 'synthetic-scale-test',
    languageCode: 'en',
    contentVersion: '10000.0.0',
    entries: const [],
  );
  final json = codec.encode(skeleton);
  final indexedCitation = BibleCitation.parse('John 3:16').toJson();
  json['entries'] = List<Map<String, Object?>>.generate(count, (index) {
    final suffix = index.toString().padLeft(5, '0');
    final previousSuffix = (index - 1).toString().padLeft(5, '0');
    return {
      'schemaVersion': EncyclopediaEntry.currentSchemaVersion,
      'id': 'concept/item-$suffix',
      'legacyIds': const <String>[],
      'title': 'Item $suffix',
      'type': EntryType.concept.name,
      'categoryId': EntryType.concept.name,
      'descriptionMarkdown': 'Synthetic encyclopedia entry $suffix.',
      'aliases': const <String>[],
      'images': const <Object?>[],
      'bibleReferences': index % 100 == 0
          ? [indexedCitation]
          : const <Object?>[],
      'relatedEntries': index == 0
          ? const <Object?>[]
          : [
              {
                'target': 'entry://concept/item-$previousSuffix',
                'label': 'Previous item',
                'entryId': 'concept/item-$previousSuffix',
                'kind': 'previous',
              },
            ],
      'tags': const <String>[],
      'sourcePath': 'Synthetic/Item-$suffix.md',
    };
  });
  return Uint8List.fromList(utf8.encode(jsonEncode(json)));
}

import 'dart:io';

import 'package:bible_io_references/bible_io_references.dart';
import 'package:bible_pedia_dart/bible_pedia_io.dart';
import 'package:path/path.dart' as p;
import 'package:test/test.dart';

void main() {
  test('checked-in bundle matches the per-entry repository', () async {
    final dataDirectory = Directory(p.join(Directory.current.path, 'data'));
    final bundle = BibleEncyclopediaBundle.fromUtf8Bytes(
      await File(
        p.join(dataDirectory.path, 'encyclopedia.bundle.json'),
      ).readAsBytes(),
    );
    final repository = await JsonEncyclopediaRepository.fromDirectory(
      dataDirectory,
    ).load();

    expect(bundle.languageCode, 'en');
    expect(bundle.contentVersion, '1.0.0');
    expect(bundle.length, repository.length);
    for (final entry in bundle.entries) {
      expect(repository.entryById(entry.id), entry, reason: entry.id);
    }

    final john3 = bundle.encyclopedia.entriesForChapter(
      book: BibleBookEnum.john,
      chapter: 3,
    );
    expect(john3, isNotEmpty);
    expect(
      bundle.encyclopedia.entriesForChapter(
        book: BibleBookEnum.genesis,
        chapter: 1,
      ),
      isEmpty,
    );
  });
}

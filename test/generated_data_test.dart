import 'dart:io';

import 'package:bible_pedia_dart/bible_pedia_io.dart';
import 'package:path/path.dart' as p;
import 'package:test/test.dart';

void main() {
  test('checked-in generated encyclopedia is complete and loadable', () async {
    final dataDirectory = Directory(p.join(Directory.current.path, 'data'));
    final artifact = await JsonEncyclopediaRepository.fromDirectory(
      dataDirectory,
    ).load();
    final encyclopedia = artifact.dataset;
    final entryFileCount =
        await Directory(p.join(dataDirectory.path, 'entries'))
            .list(recursive: true, followLinks: false)
            .where(
              (entity) => entity is File && p.extension(entity.path) == '.json',
            )
            .length;
    final referenceCount = encyclopedia.entries.fold<int>(
      0,
      (count, entry) => count + entry.bibleReferences.length,
    );

    expect(encyclopedia.length, 328);
    expect(entryFileCount, encyclopedia.length);
    expect(referenceCount, 3688);
    expect(encyclopedia.entries.expand((entry) => entry.images), isEmpty);
  });
}

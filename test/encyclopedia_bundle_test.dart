import 'dart:convert';

import 'package:bible_pedia_dart/bible_pedia.dart';
import 'package:test/test.dart';

void main() {
  group('BibleEncyclopediaBundle', () {
    test('round-trips decoded JSON, text, and UTF-8 bytes', () {
      final bundle = BibleEncyclopediaBundle(
        languageCode: 'EN-us',
        contentVersion: '2026.08.02+vault-1',
        entries: _linkedEntries(),
      );

      expect(bundle.schemaVersion, 1);
      expect(bundle.languageCode, 'en-us');
      expect(bundle.contentVersion, '2026.08.02+vault-1');
      expect(bundle.length, 2);

      final fromDecoded = BibleEncyclopediaBundle.fromDecodedJson(
        jsonDecode(bundle.toJsonString()),
      );
      final fromText = BibleEncyclopediaBundle.fromJsonString(
        bundle.toJsonString(prettyPrint: true),
      );
      final fromBytes = BibleEncyclopediaBundle.fromUtf8Bytes(
        bundle.toUtf8Bytes(),
      );

      expect(fromDecoded, bundle);
      expect(fromText, bundle);
      expect(fromBytes, bundle);
      expect(
        () => fromBytes.entries.add(_entry(id: 'extra', title: 'Extra')),
        throwsUnsupportedError,
      );
    });

    test('encodes deterministically for a fixed entry order', () {
      final bundle = BibleEncyclopediaBundle(
        languageCode: 'und',
        contentVersion: '1.0.0',
        entries: _linkedEntries(),
      );

      expect(bundle.toJsonString(), bundle.toJsonString());
      expect(
        bundle.toUtf8Bytes(prettyPrint: true),
        bundle.toUtf8Bytes(prettyPrint: true),
      );
      expect(
        (bundle.toJson()['entries']! as List).map(
          (entry) => (entry as Map)['id'],
        ),
        ['person/paul', 'location/jerusalem'],
      );
    });

    test('validates language and content version metadata', () {
      for (final languageCode in ['', 'auto', 'e', 'en US', 'en/us']) {
        expect(
          () => BibleEncyclopediaBundle(
            languageCode: languageCode,
            contentVersion: '1.0.0',
            entries: const [],
          ),
          throwsArgumentError,
          reason: languageCode,
        );
      }
      for (final contentVersion in ['', ' 1.0.0', 'version 1', '1/2', 'a..b']) {
        expect(
          () => BibleEncyclopediaBundle(
            languageCode: 'en',
            contentVersion: contentVersion,
            entries: const [],
          ),
          throwsArgumentError,
          reason: contentVersion,
        );
      }

      expect(
        BibleEncyclopediaBundle(
          languageCode: 'ZH-Hant',
          contentVersion: 'draft_2-alpha+5',
          entries: const [],
        ).languageCode,
        'zh-hant',
      );
    });

    test('rejects unsupported schemas and malformed encodings', () {
      expect(
        () => BibleEncyclopediaBundle.fromDecodedJson([]),
        throwsA(isA<FormatException>()),
      );
      expect(
        () => BibleEncyclopediaBundle.fromJsonString('{not json'),
        throwsA(
          isA<FormatException>().having(
            (error) => error.message,
            'message',
            contains('invalid encyclopedia bundle JSON'),
          ),
        ),
      );
      expect(
        () => BibleEncyclopediaBundle.fromUtf8Bytes([0xc3, 0x28]),
        throwsA(
          isA<FormatException>().having(
            (error) => error.message,
            'message',
            contains('valid UTF-8'),
          ),
        ),
      );

      final json = BibleEncyclopediaBundle(
        languageCode: 'en',
        contentVersion: '1.0.0',
        entries: const [],
      ).toJson();
      expect(
        () => BibleEncyclopediaBundle.fromJson({...json, 'schemaVersion': 2}),
        throwsA(
          isA<FormatException>().having(
            (error) => error.message,
            'message',
            contains('unsupported bundle "schemaVersion" 2'),
          ),
        ),
      );
    });

    test('rejects duplicate IDs and dangling structured links', () {
      final duplicate = _entry(id: 'person/paul', title: 'Duplicate Paul');
      final json = BibleEncyclopediaBundle(
        languageCode: 'en',
        contentVersion: '1.0.0',
        entries: [_entry(id: 'person/paul', title: 'Paul')],
      ).toJson();
      (json['entries']! as List).add(duplicate.toJson());

      expect(
        () => BibleEncyclopediaBundle.fromJson(json),
        throwsA(
          isA<FormatException>().having(
            (error) => error.message,
            'message',
            contains('duplicate entry ID'),
          ),
        ),
      );
      expect(
        () => BibleEncyclopediaBundle(
          languageCode: 'en',
          contentVersion: '1.0.0',
          entries: [
            _entry(
              id: 'person/paul',
              title: 'Paul',
              links: [
                EntryLink(
                  target: 'Missing',
                  label: 'Missing',
                  entryId: 'person/missing',
                ),
              ],
            ),
          ],
        ),
        throwsA(
          isA<ArgumentError>().having(
            (error) => error.message,
            'message',
            contains('points to unknown entry ID'),
          ),
        ),
      );
    });
  });
}

List<EncyclopediaEntry> _linkedEntries() => [
  _entry(
    id: 'person/paul',
    title: 'Paul',
    references: [BibleCitation.parse('Acts 9:1-9')],
    links: [
      EntryLink(
        target: 'Jerusalem',
        label: 'Jerusalem',
        entryId: 'location/jerusalem',
      ),
    ],
  ),
  _entry(
    id: 'location/jerusalem',
    title: 'Jerusalem',
    type: EntryType.location,
  ),
];

EncyclopediaEntry _entry({
  required String id,
  required String title,
  EntryType type = EntryType.person,
  Iterable<BibleCitation> references = const [],
  Iterable<EntryLink> links = const [],
}) => EncyclopediaEntry(
  id: id,
  title: title,
  type: type,
  descriptionMarkdown: '',
  bibleReferences: references,
  relatedEntries: links,
  sourcePath: '$title.md',
);

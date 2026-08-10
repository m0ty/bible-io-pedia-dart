import 'package:bible_pedia_dart/bible_pedia.dart';
import 'package:test/test.dart';

void main() {
  test('bundle exposes an immutable release identity value', () {
    final bundle = BibleEncyclopediaBundle(
      datasetId: 'study-pedia',
      languageCode: 'EN-us',
      contentVersion: '2026.08.10',
      entries: const [],
    );

    expect(
      bundle.identity,
      DatasetIdentity(
        datasetId: 'study-pedia',
        languageCode: 'en-us',
        contentVersion: '2026.08.10',
      ),
    );
    expect(bundle.datasetId, bundle.identity.datasetId);
    expect(bundle.languageCode, bundle.identity.languageCode);
    expect(bundle.contentVersion, bundle.identity.contentVersion);
    expect(bundle.identity.toString(), 'study-pedia/en-us@2026.08.10');
  });

  test('identity distinguishes dataset, language, and content version', () {
    final base = DatasetIdentity(
      datasetId: 'pedia',
      languageCode: 'en',
      contentVersion: 'one',
    );

    expect(
      base,
      isNot(
        DatasetIdentity(
          datasetId: 'other',
          languageCode: 'en',
          contentVersion: 'one',
        ),
      ),
    );
    expect(
      base,
      isNot(
        DatasetIdentity(
          datasetId: 'pedia',
          languageCode: 'he',
          contentVersion: 'one',
        ),
      ),
    );
    expect(
      base,
      isNot(
        DatasetIdentity(
          datasetId: 'pedia',
          languageCode: 'en',
          contentVersion: 'two',
        ),
      ),
    );
  });

  test('identity enforces the same grammar as a dataset bundle', () {
    expect(
      () => DatasetIdentity(
        datasetId: 'Not Portable',
        languageCode: 'en',
        contentVersion: 'one',
      ),
      throwsArgumentError,
    );
    expect(
      () => DatasetIdentity(
        datasetId: 'pedia',
        languageCode: 'not_a_language',
        contentVersion: 'one',
      ),
      throwsArgumentError,
    );
    expect(
      () => DatasetIdentity(
        datasetId: 'pedia',
        languageCode: 'en',
        contentVersion: 'version with spaces',
      ),
      throwsArgumentError,
    );
  });
}

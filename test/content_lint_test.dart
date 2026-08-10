import 'dart:io';

import 'package:bible_io_references/bible_io_references.dart';
import 'package:bible_pedia_dart/bible_pedia.dart';
import 'package:path/path.dart' as p;
import 'package:test/test.dart';

void main() {
  test('rejects an empty dataset even when ratios are disabled', () {
    final bundle = BibleEncyclopediaBundle(
      languageCode: 'en',
      contentVersion: 'test',
      entries: const [],
      coverage: EditorialCoverage.gospels(),
    );

    final report = ContentLinter(
      thresholds: ContentQualityThresholds(
        minimumDescriptionRatio: 0,
        minimumReferenceRatio: 0,
      ),
    ).lint(bundle);

    expect(
      report.issues.map((issue) => issue.code),
      contains(ContentLintCode.emptyDataset),
    );
    expect(report.descriptionRatio, 0);
    expect(report.referenceRatio, 0);
  });

  test('accepts default and chapter-specific coverage declarations', () {
    final entry = EncyclopediaEntry(
      id: 'concept/example',
      title: 'Example',
      type: EntryType.concept,
      descriptionMarkdown: '',
      sourcePath: 'Concepts/Example.md',
    );
    for (final coverage in [
      EditorialCoverage(defaultStatus: CoverageStatus.partiallyCovered),
      EditorialCoverage(
        books: [
          BookCoverage(
            book: BibleBookEnum.genesis,
            status: CoverageStatus.notCovered,
            chapters: [
              ChapterCoverage(chapter: 1, status: CoverageStatus.covered),
            ],
          ),
        ],
      ),
    ]) {
      final report =
          ContentLinter(
            thresholds: ContentQualityThresholds(
              minimumDescriptionRatio: 0,
              minimumReferenceRatio: 0,
            ),
          ).lint(
            BibleEncyclopediaBundle(
              languageCode: 'en',
              contentVersion: 'test',
              entries: [entry],
              coverage: coverage,
            ),
          );

      expect(
        report.issues.map((issue) => issue.code),
        isNot(contains(ContentLintCode.missingEditorialCoverage)),
      );
    }
  });

  test('reports editorial debt and unresolved navigation', () {
    final entry = EncyclopediaEntry(
      id: 'concept/example',
      title: 'Crucifiction',
      type: EntryType.concept,
      descriptionMarkdown: '#TODO finish [Missing](entry://person/missing)',
      relatedEntries: [EntryLink(target: 'Missing', label: 'Missing')],
      sourcePath: 'Concepts/Example.md',
    );
    final bundle = BibleEncyclopediaBundle(
      languageCode: 'en',
      contentVersion: 'test',
      entries: [entry],
    );

    final report = ContentLinter(
      thresholds: ContentQualityThresholds(
        minimumDescriptionRatio: 0,
        minimumReferenceRatio: 0,
      ),
    ).lint(bundle);

    expect(
      report.issues.map((issue) => issue.code),
      containsAll([
        ContentLintCode.todoMarker,
        ContentLintCode.knownSpellingMistake,
        ContentLintCode.unresolvedEntryLink,
        ContentLintCode.invalidEntryLink,
        ContentLintCode.missingEditorialCoverage,
      ]),
    );
    final markdownIssue = report.issues.firstWhere(
      (issue) => issue.code == ContentLintCode.invalidEntryLink,
    );
    expect(markdownIssue.sourceSpan?.startLine, 1);
    expect(
      markdownIssue.sourceSpan?.textIn(entry.descriptionMarkdown),
      '[Missing](entry://person/missing)',
    );
  });

  test('lints parsed unsafe links and undeclared Markdown images', () {
    final entry = EncyclopediaEntry(
      id: 'concept/example',
      title: 'Example',
      type: EntryType.concept,
      descriptionMarkdown: '''
An ordinary entry://person/prose mention.
[Old transport](http://example.test/source)
![missing](images/missing.png)
''',
      sourcePath: 'Concepts/Example.md',
    );
    final bundle = BibleEncyclopediaBundle(
      languageCode: 'en',
      contentVersion: 'test',
      entries: [entry],
      coverage: EditorialCoverage.gospels(),
    );

    final report = ContentLinter(
      thresholds: ContentQualityThresholds(
        minimumDescriptionRatio: 0,
        minimumReferenceRatio: 0,
      ),
    ).lint(bundle);

    expect(
      report.issues.map((issue) => issue.code),
      containsAll([
        ContentLintCode.unsafeMarkdownLink,
        ContentLintCode.undeclaredMarkdownImage,
      ]),
    );
    expect(
      report.issues.where(
        (issue) => issue.code == ContentLintCode.invalidEntryLink,
      ),
      isEmpty,
    );
  });

  test('entries cache their parsed description document', () {
    final entry = EncyclopediaEntry(
      id: 'concept/example',
      title: 'Example',
      type: EntryType.concept,
      descriptionMarkdown: '**One** [link](entry://concept/example)',
      sourcePath: 'Concepts/Example.md',
    );

    expect(identical(entry.document, entry.document), isTrue);
    expect(entry.document.plainText, 'One link');
    expect(entry.document.links.single.destination, 'entry://concept/example');
  });

  test('description completeness uses visible compiled-document text', () {
    final entry = EncyclopediaEntry(
      id: 'concept/invisible',
      title: 'Invisible description',
      type: EntryType.concept,
      descriptionMarkdown: '<!-- authoring note only -->',
      sourcePath: 'Concepts/Invisible.md',
    );
    final report =
        ContentLinter(
          thresholds: ContentQualityThresholds(
            minimumDescriptionRatio: 1,
            minimumReferenceRatio: 0,
            requireDeclaredCoverage: false,
          ),
        ).lint(
          BibleEncyclopediaBundle(
            languageCode: 'en',
            contentVersion: 'test',
            entries: [entry],
          ),
        );

    expect(report.descriptionRatio, 0);
    expect(
      report.issues.map((issue) => issue.code),
      contains(ContentLintCode.insufficientDescriptions),
    );
  });

  test('does not treat ordinary Spanish todo as an editorial marker', () {
    final entry = EncyclopediaEntry(
      id: 'concept/example',
      title: 'Example',
      type: EntryType.concept,
      descriptionMarkdown: 'Sobre todo, conserva el contexto.',
      sourcePath: 'Concepts/Example.md',
    );
    final report =
        ContentLinter(
          thresholds: ContentQualityThresholds(
            minimumDescriptionRatio: 0,
            minimumReferenceRatio: 0,
            requireDeclaredCoverage: false,
          ),
        ).lint(
          BibleEncyclopediaBundle(
            languageCode: 'es',
            contentVersion: 'test',
            entries: [entry],
          ),
        );

    expect(
      report.issues.map((issue) => issue.code),
      isNot(contains(ContentLintCode.todoMarker)),
    );
  });

  test('checked-in bundle passes the release content policy', () async {
    final bundle = BibleEncyclopediaBundle.fromUtf8Bytes(
      await File(p.join('data', 'encyclopedia.bundle.json')).readAsBytes(),
    );

    final report = const ContentLinter().lint(bundle);

    expect(report.issues, isEmpty, reason: report.issues.join('\n'));
  });
}

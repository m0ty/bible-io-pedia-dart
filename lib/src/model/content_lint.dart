import 'encyclopedia_bundle.dart';
import 'editorial_coverage.dart';
import 'model_support.dart';

/// Stable machine-readable classifications emitted by [ContentLinter].
enum ContentLintCode {
  emptyDataset,
  todoMarker,
  unresolvedEntryLink,
  invalidEntryLink,
  knownSpellingMistake,
  insufficientEntries,
  insufficientDescriptions,
  insufficientReferences,
  missingEditorialCoverage,
}

/// One actionable content-quality failure.
final class ContentLintIssue {
  ContentLintIssue({required this.code, required String message, this.entryId})
    : message = requireNonBlankArgument(message, 'message');

  final ContentLintCode code;
  final String message;
  final String? entryId;

  @override
  String toString() =>
      [code.name, if (entryId != null) entryId, message].join(': ');
}

/// Explicit release thresholds for content completeness.
final class ContentQualityThresholds {
  ContentQualityThresholds({
    this.minimumEntryCount = 1,
    this.minimumDescriptionRatio = 0.45,
    this.minimumReferenceRatio = 0.95,
    this.requireDeclaredCoverage = true,
  }) {
    if (minimumEntryCount < 0) {
      throw ArgumentError.value(
        minimumEntryCount,
        'minimumEntryCount',
        'must not be negative',
      );
    }
    _validateRatio(minimumDescriptionRatio, 'minimumDescriptionRatio');
    _validateRatio(minimumReferenceRatio, 'minimumReferenceRatio');
  }

  final int minimumEntryCount;
  final double minimumDescriptionRatio;
  final double minimumReferenceRatio;
  final bool requireDeclaredCoverage;
}

/// Immutable result of checking one bundle against a quality policy.
final class ContentLintReport {
  ContentLintReport({
    required Iterable<ContentLintIssue> issues,
    required this.entryCount,
    required this.entriesWithDescriptions,
    required this.entriesWithReferences,
  }) : issues = immutableList(issues);

  final List<ContentLintIssue> issues;
  final int entryCount;
  final int entriesWithDescriptions;
  final int entriesWithReferences;

  bool get isClean => issues.isEmpty;

  double get descriptionRatio =>
      entryCount == 0 ? 0 : entriesWithDescriptions / entryCount;

  double get referenceRatio =>
      entryCount == 0 ? 0 : entriesWithReferences / entryCount;
}

/// Enforces release-blocking content rules without inferring editorial intent.
final class ContentLinter {
  const ContentLinter({this.thresholds});

  final ContentQualityThresholds? thresholds;

  ContentLintReport lint(BibleEncyclopediaBundle bundle) {
    final policy = thresholds ?? ContentQualityThresholds();
    final issues = <ContentLintIssue>[];
    var entriesWithDescriptions = 0;
    var entriesWithReferences = 0;

    for (final entry in bundle.entries) {
      final description = entry.descriptionMarkdown.trim();
      if (description.isNotEmpty) entriesWithDescriptions++;
      if (entry.bibleReferences.isNotEmpty) entriesWithReferences++;

      if (_todoPattern.hasMatch(entry.descriptionMarkdown)) {
        issues.add(
          ContentLintIssue(
            code: ContentLintCode.todoMarker,
            entryId: entry.id,
            message: 'description contains a visible TODO marker',
          ),
        );
      }
      for (final spelling in _knownSpellingMistakes.entries) {
        if (spelling.key.hasMatch(entry.title)) {
          issues.add(
            ContentLintIssue(
              code: ContentLintCode.knownSpellingMistake,
              entryId: entry.id,
              message:
                  'replace "${spelling.key.pattern}" with '
                  '"${spelling.value}"',
            ),
          );
        }
      }
      for (final link in entry.relatedEntries) {
        if (link.entryId == null) {
          issues.add(
            ContentLintIssue(
              code: ContentLintCode.unresolvedEntryLink,
              entryId: entry.id,
              message: 'unresolved related entry "${link.target}"',
            ),
          );
        }
      }
      for (final match in _entryLinkPattern.allMatches(
        entry.descriptionMarkdown,
      )) {
        final target = match.group(1)!;
        if (bundle.encyclopedia.entryById(target) == null) {
          issues.add(
            ContentLintIssue(
              code: ContentLintCode.invalidEntryLink,
              entryId: entry.id,
              message: 'Markdown points to unknown entry ID "$target"',
            ),
          );
        }
      }
    }

    final entryCount = bundle.length;
    if (entryCount == 0) {
      issues.add(
        ContentLintIssue(
          code: ContentLintCode.emptyDataset,
          message: 'bundle contains no encyclopedia entries',
        ),
      );
    }
    if (entryCount < policy.minimumEntryCount) {
      issues.add(
        ContentLintIssue(
          code: ContentLintCode.insufficientEntries,
          message:
              'bundle contains $entryCount entries; minimum is '
              '${policy.minimumEntryCount}',
        ),
      );
    }
    final descriptionRatio = entryCount == 0
        ? 0.0
        : entriesWithDescriptions / entryCount;
    final referenceRatio = entryCount == 0
        ? 0.0
        : entriesWithReferences / entryCount;
    if (descriptionRatio < policy.minimumDescriptionRatio) {
      issues.add(
        ContentLintIssue(
          code: ContentLintCode.insufficientDescriptions,
          message:
              '${_percent(descriptionRatio)} of entries have descriptions; '
              'minimum is ${_percent(policy.minimumDescriptionRatio)}',
        ),
      );
    }
    if (referenceRatio < policy.minimumReferenceRatio) {
      issues.add(
        ContentLintIssue(
          code: ContentLintCode.insufficientReferences,
          message:
              '${_percent(referenceRatio)} of entries have references; '
              'minimum is ${_percent(policy.minimumReferenceRatio)}',
        ),
      );
    }
    if (policy.requireDeclaredCoverage &&
        !_hasDeclaredCoverage(bundle.coverage)) {
      issues.add(
        ContentLintIssue(
          code: ContentLintCode.missingEditorialCoverage,
          message:
              'bundle does not declare any covered or partially covered book',
        ),
      );
    }

    return ContentLintReport(
      issues: issues,
      entryCount: entryCount,
      entriesWithDescriptions: entriesWithDescriptions,
      entriesWithReferences: entriesWithReferences,
    );
  }
}

bool _hasDeclaredCoverage(EditorialCoverage coverage) =>
    coverage.defaultStatus != CoverageStatus.notCovered ||
    coverage.books.any(
      (book) =>
          book.status != CoverageStatus.notCovered ||
          book.chapters.any(
            (chapter) => chapter.status != CoverageStatus.notCovered,
          ),
    );

void _validateRatio(double value, String argumentName) {
  if (!value.isFinite || value < 0 || value > 1) {
    throw ArgumentError.value(
      value,
      argumentName,
      'must be a finite number from 0 through 1',
    );
  }
}

String _percent(double value) => '${(value * 100).toStringAsFixed(1)}%';

final RegExp _todoPattern = RegExp(
  r'(?:#\s*TODO\b|\bTODO\s*:)',
  caseSensitive: false,
);
final RegExp _entryLinkPattern = RegExp(r'entry://([a-z0-9/-]+)');
final Map<RegExp, String> _knownSpellingMistakes = {
  RegExp('Crucifiction', caseSensitive: false): 'Crucifixion',
  RegExp(r'\blerper\b', caseSensitive: false): 'leper',
  RegExp(r"Noah['’]s Arc", caseSensitive: false): "Noah's Ark",
};

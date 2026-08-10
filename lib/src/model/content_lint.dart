import 'encyclopedia_bundle.dart';
import 'editorial_coverage.dart';
import 'image_source.dart';
import 'markdown_document.dart';
import 'model_support.dart';
import 'safe_link_target.dart';

/// Stable machine-readable classifications emitted by [ContentLinter].
enum ContentLintCode {
  emptyDataset,
  todoMarker,
  unresolvedEntryLink,
  invalidEntryLink,
  unsafeMarkdownLink,
  invalidMarkdownImage,
  undeclaredMarkdownImage,
  knownSpellingMistake,
  insufficientEntries,
  insufficientDescriptions,
  insufficientReferences,
  missingEditorialCoverage,
}

/// One actionable content-quality failure.
final class ContentLintIssue {
  ContentLintIssue({
    required this.code,
    required String message,
    this.entryId,
    this.sourceSpan,
  }) : message = requireNonBlankArgument(message, 'message');

  final ContentLintCode code;
  final String message;
  final String? entryId;
  final MarkdownSourceSpan? sourceSpan;

  @override
  String toString() => [
    code.name,
    if (entryId != null) entryId,
    if (sourceSpan case final span?) '${span.startLine}:${span.startColumn}',
    message,
  ].join(': ');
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
      final description = entry.document.plainText.trim();
      if (description.isNotEmpty) entriesWithDescriptions++;
      if (entry.bibleReferences.isNotEmpty) entriesWithReferences++;

      if (_todoPattern.hasMatch(entry.document.plainText)) {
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
      for (final link in entry.document.links) {
        switch (link.safeTargetResult.target) {
          case SafeEntryLinkTarget(:final entryUri):
            if (!entryUri.resolve(bundle).isResolved) {
              issues.add(
                ContentLintIssue(
                  code: ContentLintCode.invalidEntryLink,
                  entryId: entry.id,
                  sourceSpan: link.sourceSpan,
                  message:
                      'Markdown points to unknown entry ID '
                      '"${entryUri.entryId}"',
                ),
              );
            }
          case SafeHttpsLinkTarget():
            break;
          case null:
            issues.add(
              ContentLintIssue(
                code: link.destination.toLowerCase().startsWith('entry:')
                    ? ContentLintCode.invalidEntryLink
                    : ContentLintCode.unsafeMarkdownLink,
                entryId: entry.id,
                sourceSpan: link.sourceSpan,
                message:
                    'Markdown link "${link.destination}" is unsafe: '
                    '${link.safeTargetResult.rejection!.name}',
              ),
            );
        }
      }

      final declaredLocalImages = <String>{
        for (final image in entry.images)
          if (image.imageSource case final LocalImageSource local)
            local.portablePath,
      };
      for (final image in entry.document.images) {
        final imageSource = image.imageSource;
        if (imageSource == null) {
          issues.add(
            ContentLintIssue(
              code: ContentLintCode.invalidMarkdownImage,
              entryId: entry.id,
              sourceSpan: image.sourceSpan,
              message: 'Markdown image source "${image.source}" is invalid',
            ),
          );
        } else if (imageSource is LocalImageSource &&
            !declaredLocalImages.contains(imageSource.portablePath)) {
          issues.add(
            ContentLintIssue(
              code: ContentLintCode.undeclaredMarkdownImage,
              entryId: entry.id,
              sourceSpan: image.sourceSpan,
              message:
                  'Markdown image "${imageSource.portablePath}" is not '
                  'declared in entry.images',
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
final Map<RegExp, String> _knownSpellingMistakes = {
  RegExp('Crucifiction', caseSensitive: false): 'Crucifixion',
  RegExp(r'\blerper\b', caseSensitive: false): 'leper',
  RegExp(r"Noah['’]s Arc", caseSensitive: false): "Noah's Ark",
};

import 'dart:convert';
import 'dart:io';

import 'package:bible_io_references/bible_io_references.dart';
import 'package:path/path.dart' as p;
import 'package:yaml/yaml.dart';

import '../model/bible_citation.dart';
import '../model/bundle_metadata.dart';
import '../model/editorial_coverage.dart';
import '../model/encyclopedia_bundle.dart';
import '../model/encyclopedia_entry.dart';
import '../model/encyclopedia_image.dart';
import '../model/entry_link.dart';
import '../model/entry_type.dart';
import '../model/pedia_entry_id.dart';

const _generatedDataSentinel = '.bible-pedia-generated';
const _bundleFileName = 'encyclopedia.bundle.json';

/// Converts an Obsidian vault into portable, one-entry-per-file JSON data.
final class ObsidianVaultImporter {
  const ObsidianVaultImporter({
    this.language = BibleLanguageEnum.auto,
    this.datasetId = BibleEncyclopediaBundle.defaultDatasetId,
    this.contentLanguageCode = 'und',
    this.contentVersion = BibleEncyclopediaBundle.defaultContentVersion,
    this.requireExplicitIds = false,
    this.coverage,
    this.provenance,
    this.rights,
  });

  /// Language strategy passed to `bible_io_references` while parsing citations.
  final BibleLanguageEnum language;

  /// Stable identity shared by releases and translations of this dataset.
  final String datasetId;

  /// Language of the encyclopedia content, independent of reference parsing.
  ///
  /// Defaults to the standard `und` (undetermined) code. Set this explicitly
  /// when the content language is known.
  final String contentLanguageCode;

  /// Stable revision written to the consolidated runtime bundle.
  final String contentVersion;

  /// Whether every note must declare an immutable `id` in frontmatter.
  ///
  /// The default preserves legacy vault imports that derive IDs from paths and
  /// titles. Release pipelines should enable this so editorial renames cannot
  /// accidentally change identity.
  final bool requireExplicitIds;

  /// Explicit editorial coverage. Omitted coverage defaults to not covered.
  final EditorialCoverage? coverage;

  /// Reproducible generator and source revision information.
  final BundleProvenance? provenance;

  /// Content license and display attribution.
  final ContentRights? rights;

  /// Imports every Markdown note below [vaultDirectory].
  ///
  /// The generated [outputDirectory] contains `manifest.json`, entry JSON below
  /// `entries/`, and (when [copyImages] is true) portable image copies below
  /// `images/`.
  Future<ObsidianImportReport> importVault({
    required Directory vaultDirectory,
    required Directory outputDirectory,
    bool copyImages = true,
    bool prettyPrint = true,
    bool failOnWarnings = false,
  }) async {
    if (!await vaultDirectory.exists()) {
      throw FileSystemException(
        'The Obsidian vault does not exist.',
        vaultDirectory.path,
      );
    }

    final vaultPath = p.normalize(vaultDirectory.absolute.path);
    final outputPath = p.normalize(outputDirectory.absolute.path);
    if (await FileSystemEntity.type(outputPath, followLinks: false) ==
        FileSystemEntityType.link) {
      throw ArgumentError.value(
        outputDirectory.path,
        'outputDirectory',
        'A symbolic link or junction cannot be used as the generated data '
            'directory.',
      );
    }
    if (p.equals(vaultPath, outputPath) ||
        p.isWithin(vaultPath, outputPath) ||
        p.isWithin(outputPath, vaultPath)) {
      throw ArgumentError.value(
        outputDirectory.path,
        'outputDirectory',
        'The generated data directory must be separate from the source vault.',
      );
    }
    final resolvedVaultPath = p.normalize(
      await vaultDirectory.resolveSymbolicLinks(),
    );
    final resolvedOutputPath = await _resolvePotentialPath(outputPath);
    if (p.equals(resolvedVaultPath, resolvedOutputPath) ||
        p.isWithin(resolvedVaultPath, resolvedOutputPath) ||
        p.isWithin(resolvedOutputPath, resolvedVaultPath)) {
      throw ArgumentError.value(
        outputDirectory.path,
        'outputDirectory',
        'The generated data directory resolves to the vault or one of its '
            'ancestors/descendants.',
      );
    }

    final warnings = <ObsidianImportWarning>[];
    final noteFiles = await _findFiles(vaultDirectory, extension: '.md');
    final imageFiles = await _findImageFiles(vaultDirectory);
    final imagesByName = <String, List<File>>{};
    for (final image in imageFiles) {
      imagesByName
          .putIfAbsent(p.basename(image.path).toLowerCase(), () => <File>[])
          .add(image);
    }

    final drafts = <_EntryDraft>[];
    for (final note in noteFiles) {
      final relativeSource = _portablePath(
        p.relative(note.path, from: vaultDirectory.path),
      );
      try {
        final source = await note.readAsString();
        final parsed = _parseNote(source, relativeSource, warnings);
        if (source.trim().isEmpty) {
          warnings.add(
            ObsidianImportWarning(
              sourcePath: relativeSource,
              message: 'The note is empty.',
            ),
          );
        }
        final type = _entryTypeForPath(relativeSource);
        final categoryPath = _categoryPath(type, relativeSource);
        if (requireExplicitIds && parsed.id == null) {
          throw FormatException(
            '$relativeSource: missing required immutable frontmatter "id". '
            'Add an explicit ID, or disable requireExplicitIds only for a '
            'one-time legacy migration.',
          );
        }
        final id = parsed.id ?? '$categoryPath/${_slug(parsed.title)}';
        drafts.add(
          _EntryDraft(
            file: note,
            id: id,
            categoryId: parsed.categoryId ?? categoryPath,
            type: type,
            sourcePath: relativeSource,
            note: parsed,
          ),
        );
      } on FileSystemException catch (error) {
        throw FileSystemException(
          'Could not read source note "$relativeSource": ${error.message}',
          note.path,
          error.osError,
        );
      }
    }
    _validateDraftIds(drafts);

    final entriesByTitle = <String, List<_EntryDraft>>{};
    for (final draft in drafts) {
      final lookupNames = {
        _normalizedTitle(draft.note.title),
        _normalizedTitle(p.basenameWithoutExtension(draft.sourcePath)),
      };
      for (final lookupName in lookupNames) {
        entriesByTitle
            .putIfAbsent(lookupName, () => <_EntryDraft>[])
            .add(draft);
      }
    }

    await outputDirectory.parent.create(recursive: true);
    final stagingDirectory = Directory(
      '$outputPath.staging-$pid-${DateTime.now().microsecondsSinceEpoch}',
    );
    await stagingDirectory.create();
    var installed = false;
    try {
      final entries = <EncyclopediaEntry>[];
      var copiedImageCount = 0;
      var referenceCount = 0;

      for (final draft in drafts) {
        final citations = <BibleCitation>[];
        final seenReferences = <String>{};
        for (final reference in draft.note.referenceTexts) {
          final normalized = reference.sourceText.trim();
          if (normalized.isEmpty) {
            continue;
          }
          if (!seenReferences.add(normalized)) {
            warnings.add(
              ObsidianImportWarning(
                sourcePath: draft.sourcePath,
                message: 'Ignored duplicate Bible reference "$normalized".',
              ),
            );
            continue;
          }
          final passage = Passage.tryParse(normalized, language: language);
          if (passage == null) {
            warnings.add(
              ObsidianImportWarning(
                sourcePath: draft.sourcePath,
                message: 'Could not parse Bible reference "$normalized".',
              ),
            );
            continue;
          }
          citations.add(
            BibleCitation(
              sourceText: normalized,
              passage: passage,
              role: reference.role,
            ),
          );
        }
        referenceCount += citations.length;

        final images = <EncyclopediaImage>[];
        final importedImages = <_ImportedImage>[];
        final usedImageDestinations = <String>{};
        for (final image in draft.note.images) {
          final imported = await _importImage(
            image,
            draft: draft,
            vaultDirectory: vaultDirectory,
            outputDirectory: stagingDirectory,
            resolvedVaultPath: resolvedVaultPath,
            imagesByName: imagesByName,
            copyImage: copyImages,
            usedDestinations: usedImageDestinations,
            warnings: warnings,
          );
          importedImages.add(imported);
          if (imported.image != null) {
            images.add(imported.image!);
          }
          if (imported.wasCopied) {
            copiedImageCount++;
          }
        }

        final links = <EntryLink>[];
        for (final link in draft.note.links) {
          final candidates =
              entriesByTitle[_normalizedTitle(link.target)] ?? const [];
          _EntryDraft? resolved;
          if (candidates.length == 1) {
            resolved = candidates.single;
          } else if (candidates.length > 1) {
            final sameType = candidates.where(
              (entry) => entry.type == draft.type,
            );
            if (sameType.length == 1) {
              resolved = sameType.single;
            } else {
              warnings.add(
                ObsidianImportWarning(
                  sourcePath: draft.sourcePath,
                  message: 'Ambiguous wiki link "${link.target}".',
                ),
              );
            }
          } else {
            warnings.add(
              ObsidianImportWarning(
                sourcePath: draft.sourcePath,
                message: 'Unresolved wiki link "${link.target}".',
              ),
            );
          }
          links.add(
            EntryLink(
              target: link.target,
              label: link.label,
              entryId: resolved?.id,
            ),
          );
        }

        final entry = EncyclopediaEntry(
          id: draft.id,
          legacyIds: draft.note.legacyIds,
          title: draft.note.title,
          type: draft.type,
          categoryId: draft.categoryId,
          descriptionMarkdown:
              _rewriteMarkdown(draft.note.descriptionMarkdown, links, {
                for (final imported in importedImages)
                  if (imported.image != null)
                    imported.originalSource.toLowerCase(): imported.image!,
              }),
          aliases: draft.note.aliases,
          images: images,
          bibleReferences: citations,
          relatedEntries: links,
          tags: draft.note.tags,
          sourcePath: draft.sourcePath,
        );
        entries.add(entry);

        final relativeEntryPath = _portablePath(
          p.join('entries', '${draft.id}.json'),
        );
        final entryFile = File(
          p.join(stagingDirectory.path, relativeEntryPath),
        );
        await entryFile.parent.create(recursive: true);
        await _writeJson(entryFile, entry.toJson(), prettyPrint: prettyPrint);
        draft.outputPath = relativeEntryPath;
      }

      entries.sort(_compareEntries);
      drafts.sort((a, b) => _compareText(a.id, b.id));
      final bundle = BibleEncyclopediaBundle(
        datasetId: datasetId,
        languageCode: contentLanguageCode,
        contentVersion: contentVersion,
        entries: entries,
        coverage: coverage,
        provenance: provenance,
        rights: rights,
      );
      await _writeJson(
        File(p.join(stagingDirectory.path, _bundleFileName)),
        bundle.toJson(),
        prettyPrint: prettyPrint,
      );
      final manifest = <String, Object?>{
        'schemaVersion': EncyclopediaEntry.currentSchemaVersion,
        'entries': [
          for (final draft in drafts)
            <String, Object?>{
              'id': draft.id,
              'legacyIds': draft.note.legacyIds,
              'title': draft.note.title,
              'type': draft.type.name,
              'categoryId': draft.categoryId,
              'path': draft.outputPath,
            },
        ],
      };
      await _writeJson(
        File(p.join(stagingDirectory.path, 'manifest.json')),
        manifest,
        prettyPrint: prettyPrint,
      );
      await File(
        p.join(stagingDirectory.path, _generatedDataSentinel),
      ).writeAsString('bible-pedia-dart generated data v1\n', flush: true);

      if (failOnWarnings && warnings.isNotEmpty) {
        throw FormatException(
          'strict import rejected ${warnings.length} warning(s); first: '
          '${warnings.first}',
        );
      }

      final backupWarning = await _installStagedDirectory(
        stagingDirectory,
        outputDirectory,
      );
      installed = true;
      if (backupWarning != null) {
        warnings.add(
          ObsidianImportWarning(sourcePath: '<output>', message: backupWarning),
        );
      }

      return ObsidianImportReport(
        entries: entries,
        referenceCount: referenceCount,
        discoveredImageCount: imageFiles.length,
        copiedImageCount: copiedImageCount,
        warnings: warnings,
        outputDirectory: outputDirectory,
      );
    } finally {
      if (!installed && await stagingDirectory.exists()) {
        await stagingDirectory.delete(recursive: true);
      }
    }
  }
}

/// Summary returned after importing a vault.
final class ObsidianImportReport {
  ObsidianImportReport({
    required Iterable<EncyclopediaEntry> entries,
    required this.referenceCount,
    required this.discoveredImageCount,
    required this.copiedImageCount,
    required Iterable<ObsidianImportWarning> warnings,
    required this.outputDirectory,
  }) : entries = List.unmodifiable(entries),
       warnings = List.unmodifiable(warnings);

  final List<EncyclopediaEntry> entries;
  final int referenceCount;
  final int discoveredImageCount;
  final int copiedImageCount;
  final List<ObsidianImportWarning> warnings;
  final Directory outputDirectory;

  int get entryCount => entries.length;
}

/// A recoverable issue encountered while importing a particular note.
final class ObsidianImportWarning {
  const ObsidianImportWarning({
    required this.sourcePath,
    required this.message,
  });

  final String sourcePath;
  final String message;

  @override
  String toString() => '$sourcePath: $message';
}

final class _EntryDraft {
  _EntryDraft({
    required this.file,
    required this.id,
    required this.categoryId,
    required this.type,
    required this.sourcePath,
    required this.note,
  });

  final File file;
  final String id;
  final String categoryId;
  final EntryType type;
  final String sourcePath;
  final _ParsedNote note;
  String outputPath = '';
}

final class _EntryIdClaim {
  const _EntryIdClaim({
    required this.id,
    required this.sourcePath,
    required this.canonicalId,
    required this.legacyIndex,
  });

  final String id;
  final String sourcePath;
  final String canonicalId;
  final int? legacyIndex;

  bool get isCanonical => legacyIndex == null;

  String get description => isCanonical
      ? 'canonical id in "$sourcePath"'
      : 'legacyIds[$legacyIndex] for "$canonicalId" in "$sourcePath"';
}

void _validateDraftIds(List<_EntryDraft> drafts) {
  final claims = <_EntryIdClaim>[
    for (final draft in drafts) ...[
      _EntryIdClaim(
        id: draft.id,
        sourcePath: draft.sourcePath,
        canonicalId: draft.id,
        legacyIndex: null,
      ),
      for (var index = 0; index < draft.note.legacyIds.length; index++)
        _EntryIdClaim(
          id: draft.note.legacyIds[index],
          sourcePath: draft.sourcePath,
          canonicalId: draft.id,
          legacyIndex: index,
        ),
    ],
  ];
  claims.sort((left, right) {
    var result = left.id.compareTo(right.id);
    if (result != 0) return result;
    result = _compareText(left.sourcePath, right.sourcePath);
    if (result != 0) return result;
    result = left.sourcePath.compareTo(right.sourcePath);
    if (result != 0) return result;
    if (left.isCanonical != right.isCanonical) {
      return left.isCanonical ? -1 : 1;
    }
    return (left.legacyIndex ?? -1).compareTo(right.legacyIndex ?? -1);
  });

  for (var index = 1; index < claims.length; index++) {
    final previous = claims[index - 1];
    final current = claims[index];
    if (previous.id != current.id) continue;
    throw FormatException(
      'Entry ID collision for "${current.id}": ${previous.description} and '
      '${current.description}. Canonical IDs and legacy IDs must be globally '
      'unique; add or correct immutable id frontmatter.',
    );
  }
}

final class _ParsedNote {
  const _ParsedNote({
    required this.id,
    required this.legacyIds,
    required this.title,
    required this.categoryId,
    required this.descriptionMarkdown,
    required this.aliases,
    required this.images,
    required this.referenceTexts,
    required this.links,
    required this.tags,
  });

  final String? id;
  final List<String> legacyIds;
  final String title;
  final String? categoryId;
  final String descriptionMarkdown;
  final List<String> aliases;
  final List<_ImageLink> images;
  final List<_ReferenceText> referenceTexts;
  final List<_WikiLink> links;
  final List<String> tags;
}

final class _ImageLink {
  const _ImageLink({required this.source, required this.altText});

  final String source;
  final String altText;
}

final class _ReferenceText {
  const _ReferenceText({required this.sourceText, required this.role});

  final String sourceText;
  final CitationRole role;
}

final class _WikiLink {
  const _WikiLink({required this.target, required this.label});

  final String target;
  final String label;
}

final class _ImportedImage {
  const _ImportedImage({
    required this.originalSource,
    required this.image,
    required this.wasCopied,
  });

  final String originalSource;
  final EncyclopediaImage? image;
  final bool wasCopied;
}

_ParsedNote _parseNote(
  String source,
  String sourcePath,
  List<ObsidianImportWarning> warnings,
) {
  final split = _splitFrontMatter(source, sourcePath);
  final lines = split.body.split(RegExp(r'\r?\n'));
  final defaultTitle = p.basenameWithoutExtension(sourcePath).trim();
  final id = _yamlEntryId(split.frontMatter, 'id', sourcePath);
  final legacyIds = _yamlEntryIds(split.frontMatter, const [
    'legacyId',
    'legacyIds',
  ], sourcePath);
  final categoryId = _yamlCategoryId(
    split.frontMatter,
    'categoryId',
    sourcePath,
  );
  final frontMatterTitle = _yamlScalar(split.frontMatter, 'title');
  final title = frontMatterTitle?.trim().isNotEmpty == true
      ? frontMatterTitle!.trim()
      : defaultTitle;

  var referenceMarker = -1;
  final markerPattern = RegExp(
    r'^#{0,6}\s*mentioned\s+in\s*:?\s*$',
    caseSensitive: false,
  );
  for (var index = 0; index < lines.length; index++) {
    if (markerPattern.hasMatch(lines[index].trim())) {
      referenceMarker = index;
      break;
    }
  }

  final descriptionLines = referenceMarker < 0
      ? List<String>.of(lines)
      : lines.take(referenceMarker).toList();
  final referenceLines = referenceMarker < 0
      ? const <String>[]
      : lines.skip(referenceMarker + 1).toList();

  final aliases = <String>[
    ..._yamlStringList(split.frontMatter, const ['alias', 'aliases']),
  ];
  final akaPattern = RegExp(r'^\s*aka\s+(.+?)\s*$', caseSensitive: false);
  descriptionLines.removeWhere((line) {
    final match = akaPattern.firstMatch(line);
    if (match == null) {
      return false;
    }
    final aliasLine = match.group(1)!;
    for (final alias in aliasLine.split(
      RegExp(r'\s+aka\s+', caseSensitive: false),
    )) {
      final cleaned = _wikiText(alias).trim();
      if (cleaned.isNotEmpty) {
        aliases.add(cleaned);
      }
    }
    return true;
  });

  final explicitDescription = _yamlScalar(split.frontMatter, 'description');
  final description = explicitDescription?.trim().isNotEmpty == true
      ? explicitDescription!.trim()
      : _trimBlankLines(descriptionLines).join('\n').trim();
  final contentForLinksAndImages =
      explicitDescription?.trim().isNotEmpty == true
      ? '${split.body}\n$description'
      : split.body;

  final referenceTexts = <_ReferenceText>[
    for (final sourceText in _yamlStringList(split.frontMatter, const [
      'keyPassage',
      'keyPassages',
    ]))
      _ReferenceText(sourceText: sourceText, role: CitationRole.keyPassage),
    for (final sourceText in _yamlStringList(split.frontMatter, const [
      'reference',
      'references',
      'bibleReferences',
    ]))
      _ReferenceText(sourceText: sourceText, role: CitationRole.mention),
    for (final line in referenceLines)
      if (_cleanListItem(line).isNotEmpty)
        _ReferenceText(
          sourceText: _cleanListItem(line),
          role: CitationRole.mention,
        ),
  ];

  final images = <_ImageLink>[];
  for (final source in _yamlStringList(split.frontMatter, const [
    'image',
    'images',
  ])) {
    if (_isImagePath(source) || _isRemoteImageUri(source)) {
      images.add(_ImageLink(source: source, altText: ''));
    } else {
      warnings.add(
        ObsidianImportWarning(
          sourcePath: sourcePath,
          message: 'Ignored unsupported image source "$source".',
        ),
      );
    }
  }

  final obsidianEmbed = RegExp(r'!\[\[([^\]]+)\]\]');
  for (final match in obsidianEmbed.allMatches(contentForLinksAndImages)) {
    final parts = match.group(1)!.split('|');
    final imageSource = parts.first.trim();
    if (!_isImagePath(imageSource)) {
      continue;
    }
    final rawAlt = parts.length > 1 ? parts.sublist(1).join('|').trim() : '';
    final alt = RegExp(r'^\d+(?:x\d+)?$').hasMatch(rawAlt) ? '' : rawAlt;
    images.add(_ImageLink(source: imageSource, altText: alt));
  }

  final markdownImage = RegExp(r'!\[([^\]]*)\]\(([^)]+)\)');
  for (final match in markdownImage.allMatches(contentForLinksAndImages)) {
    final imageSource = _markdownDestination(match.group(2)!);
    if (_isImagePath(imageSource) || _isRemoteImageUri(imageSource)) {
      images.add(
        _ImageLink(source: imageSource, altText: match.group(1)!.trim()),
      );
    }
  }

  final deduplicatedImages = <_ImageLink>[];
  final imageIndexes = <String, int>{};
  for (final image in images) {
    final key = image.source.trim().toLowerCase();
    if (key.isEmpty) {
      continue;
    }
    final existingIndex = imageIndexes[key];
    if (existingIndex == null) {
      imageIndexes[key] = deduplicatedImages.length;
      deduplicatedImages.add(image);
    } else if (deduplicatedImages[existingIndex].altText.isEmpty &&
        image.altText.isNotEmpty) {
      deduplicatedImages[existingIndex] = image;
    }
  }

  final links = <_WikiLink>[];
  final linkKeys = <String>{};
  final wikiLink = RegExp(r'\[\[([^\]]+)\]\]');
  for (final match in wikiLink.allMatches(contentForLinksAndImages)) {
    if (match.start > 0 && contentForLinksAndImages[match.start - 1] == '!') {
      continue;
    }
    final parts = match.group(1)!.split('|');
    final rawTarget = parts.first.trim();
    final target = _wikiTarget(rawTarget);
    if (target.isEmpty || _isImagePath(target)) {
      continue;
    }
    final requestedLabel = parts.length > 1
        ? parts.sublist(1).join('|').trim()
        : p.basenameWithoutExtension(target);
    final label = requestedLabel.isEmpty
        ? p.basenameWithoutExtension(target)
        : requestedLabel;
    final key = '${target.toLowerCase()}\u0000${label.toLowerCase()}';
    if (linkKeys.add(key)) {
      links.add(_WikiLink(target: target, label: label));
    }
  }

  return _ParsedNote(
    id: id,
    legacyIds: legacyIds,
    title: title,
    categoryId: categoryId,
    descriptionMarkdown: description,
    aliases: _deduplicateStrings(aliases),
    images: deduplicatedImages,
    referenceTexts: referenceTexts,
    links: links,
    tags: _deduplicateStrings(
      _yamlStringList(split.frontMatter, const [
        'tag',
        'tags',
      ]).map((tag) => tag.startsWith('#') ? tag.substring(1) : tag),
    ),
  );
}

final class _FrontMatterSplit {
  const _FrontMatterSplit(this.frontMatter, this.body);

  final YamlMap? frontMatter;
  final String body;
}

_FrontMatterSplit _splitFrontMatter(String source, String sourcePath) {
  final lines = source.split(RegExp(r'\r?\n'));
  if (lines.isEmpty || lines.first.trim() != '---') {
    return _FrontMatterSplit(null, source);
  }
  final closingIndex = lines
      .skip(1)
      .toList()
      .indexWhere((line) => line.trim() == '---');
  if (closingIndex < 0) {
    throw FormatException(
      '$sourcePath: frontmatter starts with --- but has no closing delimiter.',
    );
  }
  final actualClosingIndex = closingIndex + 1;
  try {
    final yaml = loadYaml(lines.sublist(1, actualClosingIndex).join('\n'));
    if (yaml != null && yaml is! YamlMap) {
      throw FormatException('$sourcePath: frontmatter must be a YAML mapping.');
    }
    return _FrontMatterSplit(
      yaml as YamlMap?,
      lines.skip(actualClosingIndex + 1).join('\n'),
    );
  } on YamlException catch (error) {
    throw FormatException(
      '$sourcePath: invalid YAML frontmatter: ${error.message}',
    );
  }
}

String? _yamlScalar(YamlMap? yaml, String key) {
  final value = yaml?[key];
  return value is String ? value : value?.toString();
}

String? _yamlEntryId(YamlMap? yaml, String key, String sourcePath) {
  final value = _yamlStrictOptionalString(yaml, key, sourcePath);
  if (value == null) return null;
  if (!PediaEntryId.isValid(value)) {
    throw FormatException(
      '$sourcePath: frontmatter "$key" ${PediaEntryId.grammarDescription}; '
      'found "$value".',
    );
  }
  return value;
}

List<String> _yamlEntryIds(
  YamlMap? yaml,
  List<String> keys,
  String sourcePath,
) {
  final result = <String>[];
  for (final key in keys) {
    if (yaml == null || !yaml.containsKey(key)) continue;
    final value = yaml[key];
    final values = value is YamlList || value is List<Object?>
        ? value as Iterable<Object?>
        : <Object?>[value];
    var index = 0;
    for (final item in values) {
      if (item is! String || item.trim().isEmpty) {
        throw FormatException(
          '$sourcePath: frontmatter "$key[$index]" must be a non-blank '
          'string.',
        );
      }
      final id = item.trim();
      if (!PediaEntryId.isValidLegacy(id)) {
        throw FormatException(
          '$sourcePath: frontmatter "$key[$index]" '
          '${PediaEntryId.legacyGrammarDescription}; found "$id".',
        );
      }
      result.add(id);
      index++;
    }
  }
  return List<String>.unmodifiable(result);
}

String? _yamlCategoryId(YamlMap? yaml, String key, String sourcePath) {
  final value = _yamlStrictOptionalString(yaml, key, sourcePath);
  if (value == null) return null;
  if (!PediaCategoryId.isValid(value)) {
    throw FormatException(
      '$sourcePath: frontmatter "$key" '
      '${PediaCategoryId.grammarDescription}; found "$value".',
    );
  }
  return value;
}

String? _yamlStrictOptionalString(
  YamlMap? yaml,
  String key,
  String sourcePath,
) {
  if (yaml == null || !yaml.containsKey(key)) return null;
  final value = yaml[key];
  if (value is! String || value.trim().isEmpty) {
    throw FormatException(
      '$sourcePath: frontmatter "$key" must be a non-blank string.',
    );
  }
  return value.trim();
}

List<String> _yamlStringList(YamlMap? yaml, List<String> keys) {
  final values = <String>[];
  for (final key in keys) {
    final value = yaml?[key];
    if (value is YamlList || value is List<Object?>) {
      for (final item in value as Iterable<Object?>) {
        if (item != null && item.toString().trim().isNotEmpty) {
          values.add(item.toString().trim());
        }
      }
    } else if (value != null && value.toString().trim().isNotEmpty) {
      values.add(value.toString().trim());
    }
  }
  return values;
}

Future<List<File>> _findFiles(
  Directory root, {
  required String extension,
}) async {
  final files = <File>[];
  await for (final entity in root.list(recursive: true, followLinks: false)) {
    if (entity is! File ||
        p.extension(entity.path).toLowerCase() != extension) {
      continue;
    }
    final relative = p.relative(entity.path, from: root.path);
    if (p.split(relative).any((segment) => segment.startsWith('.'))) {
      continue;
    }
    files.add(entity);
  }
  files.sort((a, b) => _compareText(a.path, b.path));
  return files;
}

Future<List<File>> _findImageFiles(Directory root) async {
  final files = <File>[];
  await for (final entity in root.list(recursive: true, followLinks: false)) {
    if (entity is File && _isImagePath(entity.path)) {
      files.add(entity);
    }
  }
  files.sort((a, b) => _compareText(a.path, b.path));
  return files;
}

Future<_ImportedImage> _importImage(
  _ImageLink link, {
  required _EntryDraft draft,
  required Directory vaultDirectory,
  required Directory outputDirectory,
  required String resolvedVaultPath,
  required Map<String, List<File>> imagesByName,
  required bool copyImage,
  required Set<String> usedDestinations,
  required List<ObsidianImportWarning> warnings,
}) async {
  if (_isRemoteImageUri(link.source)) {
    return _ImportedImage(
      originalSource: link.source,
      image: EncyclopediaImage(source: link.source, altText: link.altText),
      wasCopied: false,
    );
  }

  final resolved = await _resolveLocalImage(
    link.source,
    noteFile: draft.file,
    vaultDirectory: vaultDirectory,
    resolvedVaultPath: resolvedVaultPath,
    imagesByName: imagesByName,
  );
  if (resolved == null) {
    warnings.add(
      ObsidianImportWarning(
        sourcePath: draft.sourcePath,
        message: 'Could not resolve image "${link.source}".',
      ),
    );
    return _ImportedImage(
      originalSource: link.source,
      image: null,
      wasCopied: false,
    );
  }

  if (!copyImage) {
    return _ImportedImage(
      originalSource: link.source,
      image: EncyclopediaImage(
        source: _portablePath(
          p.relative(resolved.path, from: resolvedVaultPath),
        ),
        altText: link.altText,
      ),
      wasCopied: false,
    );
  }

  final baseName = _safeFileName(p.basename(resolved.path));
  var destination = _portablePath(p.join('images', draft.id, baseName));
  var suffix = 2;
  while (!usedDestinations.add(destination.toLowerCase())) {
    final extension = p.extension(baseName);
    final stem = p.basenameWithoutExtension(baseName);
    destination = _portablePath(
      p.join('images', draft.id, '$stem-$suffix$extension'),
    );
    suffix++;
  }
  final destinationFile = File(p.join(outputDirectory.path, destination));
  await destinationFile.parent.create(recursive: true);
  await resolved.copy(destinationFile.path);
  return _ImportedImage(
    originalSource: link.source,
    image: EncyclopediaImage(source: destination, altText: link.altText),
    wasCopied: true,
  );
}

Future<File?> _resolveLocalImage(
  String source, {
  required File noteFile,
  required Directory vaultDirectory,
  required String resolvedVaultPath,
  required Map<String, List<File>> imagesByName,
}) async {
  var cleaned = source.trim();
  final fragment = cleaned.indexOf('#');
  if (fragment >= 0) {
    cleaned = cleaned.substring(0, fragment);
  }
  cleaned = _decodePath(cleaned.replaceAll('/', p.separator));
  final candidates = <String>[
    p.normalize(p.join(p.dirname(noteFile.path), cleaned)),
    p.normalize(p.join(vaultDirectory.path, cleaned)),
  ];
  final normalizedVault = p.normalize(vaultDirectory.absolute.path);
  for (final candidate in candidates) {
    final absolute = p.normalize(File(candidate).absolute.path);
    if (!p.isWithin(normalizedVault, absolute)) {
      continue;
    }
    final file = File(absolute);
    if (await file.exists()) {
      final resolvedFile = File(await file.resolveSymbolicLinks());
      final resolvedFilePath = p.normalize(resolvedFile.path);
      if (p.isWithin(resolvedVaultPath, resolvedFilePath) &&
          _isImagePath(resolvedFilePath)) {
        return resolvedFile;
      }
    }
  }
  final basenameMatches =
      imagesByName[p.basename(cleaned).toLowerCase()] ?? const [];
  if (basenameMatches.length != 1) {
    return null;
  }
  final resolvedMatch = File(
    await basenameMatches.single.resolveSymbolicLinks(),
  );
  return p.isWithin(resolvedVaultPath, p.normalize(resolvedMatch.path)) &&
          _isImagePath(resolvedMatch.path)
      ? resolvedMatch
      : null;
}

Future<String> _resolvePotentialPath(String path) async {
  var current = p.normalize(p.absolute(path));
  final missingSegments = <String>[];
  while (!await Directory(current).exists()) {
    final parent = p.dirname(current);
    if (p.equals(parent, current)) {
      return p.normalize(p.absolute(path));
    }
    missingSegments.add(p.basename(current));
    current = parent;
  }
  final resolvedParent = await Directory(current).resolveSymbolicLinks();
  return p.normalize(p.joinAll([resolvedParent, ...missingSegments.reversed]));
}

Future<String?> _installStagedDirectory(
  Directory stagingDirectory,
  Directory outputDirectory,
) async {
  if (await File(outputDirectory.path).exists()) {
    throw FileSystemException(
      'The output path is a file; expected a directory.',
      outputDirectory.path,
    );
  }
  if (!await outputDirectory.exists()) {
    await stagingDirectory.rename(outputDirectory.path);
    return null;
  }
  await _ensureReplaceableOutput(outputDirectory);

  final backupDirectory = Directory(
    '${outputDirectory.absolute.path}.backup-$pid-'
    '${DateTime.now().microsecondsSinceEpoch}',
  );
  await outputDirectory.rename(backupDirectory.path);
  try {
    await stagingDirectory.rename(outputDirectory.path);
  } catch (_) {
    try {
      await backupDirectory.rename(outputDirectory.path);
    } catch (_) {
      throw FileSystemException(
        'Could not install generated data or restore the previous output. '
        'The previous data remains at "${backupDirectory.path}".',
        outputDirectory.path,
      );
    }
    rethrow;
  }

  try {
    await backupDirectory.delete(recursive: true);
    return null;
  } on FileSystemException {
    return 'The new data was installed, but the previous generated data could '
        'not be removed from "${backupDirectory.path}".';
  }
}

Future<void> _ensureReplaceableOutput(Directory outputDirectory) async {
  final children = await outputDirectory.list(followLinks: false).toList();
  if (children.isEmpty) {
    return;
  }
  const ownedNames = {
    _generatedDataSentinel,
    _bundleFileName,
    'manifest.json',
    'entries',
    'images',
  };
  final unexpected = children
      .map((entity) => p.basename(entity.path))
      .where((name) => !ownedNames.contains(name))
      .toList();
  if (unexpected.isNotEmpty) {
    throw FileSystemException(
      'Refusing to replace a non-owned output directory containing: '
      '${unexpected.join(', ')}.',
      outputDirectory.path,
    );
  }
  for (final child in children) {
    final name = p.basename(child.path);
    final type = await FileSystemEntity.type(child.path, followLinks: false);
    final expectedType = switch (name) {
      _generatedDataSentinel ||
      _bundleFileName ||
      'manifest.json' => FileSystemEntityType.file,
      'entries' || 'images' => FileSystemEntityType.directory,
      _ => FileSystemEntityType.notFound,
    };
    if (type != expectedType) {
      throw FileSystemException(
        'Refusing to replace generated data with an unexpected $name type.',
        child.path,
      );
    }
  }

  final sentinel = File(p.join(outputDirectory.path, _generatedDataSentinel));
  var isGeneratedData =
      await sentinel.exists() &&
      (await sentinel.readAsString()).trim() ==
          'bible-pedia-dart generated data v1';
  final manifest = File(p.join(outputDirectory.path, 'manifest.json'));
  if (!isGeneratedData && await manifest.exists()) {
    try {
      final decoded = jsonDecode(await manifest.readAsString());
      isGeneratedData =
          decoded is Map &&
          decoded['schemaVersion'] == EncyclopediaEntry.currentSchemaVersion &&
          decoded['entries'] is List;
    } on FormatException {
      isGeneratedData = false;
    }
  }
  if (!isGeneratedData) {
    throw FileSystemException(
      'Refusing to replace a non-empty directory that is not recognized as '
      'Bible Pedia generated data.',
      outputDirectory.path,
    );
  }
}

String _decodePath(String value) {
  try {
    return Uri.decodeComponent(value);
  } on FormatException {
    return value;
  } on ArgumentError {
    return value;
  }
}

Future<void> _writeJson(
  File file,
  Object? value, {
  required bool prettyPrint,
}) async {
  await file.parent.create(recursive: true);
  final encoder = prettyPrint
      ? const JsonEncoder.withIndent('  ')
      : const JsonEncoder();
  await file.writeAsString('${encoder.convert(value)}\n', flush: true);
}

EntryType _entryTypeForPath(String relativePath) {
  final segments = p.posix.split(_portablePath(relativePath));
  final category = segments.length > 1 ? segments.first.toLowerCase() : '';
  return switch (category) {
    'person' || 'persons' || 'people' => EntryType.person,
    'location' || 'locations' || 'place' || 'places' => EntryType.location,
    'event' || 'events' => EntryType.event,
    'concept' || 'concepts' || 'topic' || 'topics' => EntryType.concept,
    _ => EntryType.other,
  };
}

String _categoryPath(EntryType type, String relativePath) {
  if (type != EntryType.other) {
    return type.name;
  }
  final segments = p.posix.split(_portablePath(relativePath));
  return segments.length > 1 ? _slug(segments.first) : type.name;
}

String _wikiTarget(String value) {
  var target = value.trim();
  final anchor = target.indexOf('#');
  if (anchor >= 0) {
    target = target.substring(0, anchor);
  }
  final block = target.indexOf('^');
  if (block >= 0) {
    target = target.substring(0, block);
  }
  return p.basenameWithoutExtension(target.trim());
}

String _wikiText(String value) => value.replaceAllMapped(
  RegExp(r'\[\[([^\]|]+)(?:\|([^\]]+))?\]\]'),
  (match) => (match.group(2) ?? match.group(1))!.trim(),
);

String _rewriteMarkdown(
  String markdown,
  List<EntryLink> links,
  Map<String, EncyclopediaImage> imagesByOriginalSource,
) {
  var rewritten = markdown.replaceAllMapped(
    RegExp(r'!\[([^\]]*)\]\(([^)]+)\)'),
    (match) {
      final alt = match.group(1)!.trim();
      final source = _markdownDestination(match.group(2)!);
      final image = imagesByOriginalSource[source.toLowerCase()];
      return image == null
          ? (alt.isEmpty ? p.basenameWithoutExtension(source) : alt)
          : '![$alt](${_markdownImagePath(image.source)})';
    },
  );
  rewritten = rewritten.replaceAllMapped(RegExp(r'!\[\[([^\]]+)\]\]'), (match) {
    final parts = match.group(1)!.split('|');
    final source = parts.first.trim();
    final rawAlt = parts.length > 1 ? parts.sublist(1).join('|').trim() : '';
    final alt = RegExp(r'^\d+(?:x\d+)?$').hasMatch(rawAlt)
        ? p.basenameWithoutExtension(source)
        : rawAlt;
    final image = imagesByOriginalSource[source.toLowerCase()];
    return image == null
        ? (alt.isEmpty ? p.basenameWithoutExtension(source) : alt)
        : '![${alt.isEmpty ? image.altText : alt}]'
              '(${_markdownImagePath(image.source)})';
  });
  return _rewriteWikiLinks(rewritten, links);
}

String _rewriteWikiLinks(String markdown, List<EntryLink> links) {
  final resolved = <String, EntryLink>{
    for (final link in links)
      '${_normalizedTitle(link.target)}\u0000${link.label.toLowerCase()}': link,
  };
  return markdown.replaceAllMapped(RegExp(r'\[\[([^\]]+)\]\]'), (match) {
    if (match.start > 0 && markdown[match.start - 1] == '!') {
      return match.group(0)!;
    }
    final parts = match.group(1)!.split('|');
    final target = _wikiTarget(parts.first);
    final requestedLabel = parts.length > 1
        ? parts.sublist(1).join('|').trim()
        : p.basenameWithoutExtension(target);
    final label = requestedLabel.isEmpty
        ? p.basenameWithoutExtension(target)
        : requestedLabel;
    final link =
        resolved['${_normalizedTitle(target)}\u0000${label.toLowerCase()}'];
    return link?.entryId == null ? label : '[$label](entry://${link!.entryId})';
  });
}

String _markdownImagePath(String source) =>
    RegExp(r'[\s()]').hasMatch(source) ? '<$source>' : source;

String _markdownDestination(String value) {
  var result = value.trim();
  if (result.startsWith('<') && result.contains('>')) {
    return result.substring(1, result.indexOf('>')).trim();
  }
  final title = RegExp(r'''^(.+?)\s+["'].*["']\s*$''').firstMatch(result);
  if (title != null) {
    result = title.group(1)!.trim();
  }
  return result;
}

String _cleanListItem(String line) =>
    line.trim().replaceFirst(RegExp(r'^(?:[-*+]\s+|\d+[.)]\s+)'), '').trim();

List<String> _trimBlankLines(List<String> lines) {
  var start = 0;
  var end = lines.length;
  while (start < end && lines[start].trim().isEmpty) {
    start++;
  }
  while (end > start && lines[end - 1].trim().isEmpty) {
    end--;
  }
  return lines.sublist(start, end);
}

List<String> _deduplicateStrings(Iterable<String> values) {
  final result = <String>[];
  final seen = <String>{};
  for (final value in values) {
    final trimmed = value.trim();
    if (trimmed.isNotEmpty && seen.add(trimmed.toLowerCase())) {
      result.add(trimmed);
    }
  }
  return result;
}

bool _isImagePath(String value) => RegExp(
  r'\.(?:png|jpe?g|gif|webp|svg|bmp|avif)(?:[?#].*)?$',
  caseSensitive: false,
).hasMatch(value.trim());

bool _isRemoteImageUri(String value) {
  final uri = Uri.tryParse(value.trim());
  return uri != null &&
      (uri.scheme == 'http' ||
          uri.scheme == 'https' ||
          (uri.scheme == 'data' &&
              value.trim().toLowerCase().startsWith('data:image/')));
}

String _safeFileName(String value) {
  final safe = value.replaceAll(RegExp(r'[<>:"/\\|?*\x00-\x1F]'), '-').trim();
  return safe.isEmpty ? 'image' : safe;
}

String _normalizedTitle(String value) =>
    p.basenameWithoutExtension(value).trim().toLowerCase();

String _slug(String value) {
  var slug = value
      .trim()
      .toLowerCase()
      .replaceAll(RegExp(r'[^a-z0-9]+'), '-')
      .replaceAll(RegExp(r'^-+|-+$'), '');
  if (slug.isNotEmpty) {
    return slug;
  }
  final bytes = utf8.encode(value.trim().toLowerCase());
  var hash = 0x811c9dc5;
  for (final byte in bytes) {
    hash ^= byte;
    hash = (hash * 0x01000193) & 0xffffffff;
  }
  slug = 'entry-${hash.toRadixString(16).padLeft(8, '0')}';
  return slug;
}

String _portablePath(String value) => value.replaceAll('\\', '/');

int _compareText(String a, String b) =>
    a.toLowerCase().compareTo(b.toLowerCase());

int _compareEntries(EncyclopediaEntry a, EncyclopediaEntry b) =>
    _compareText(a.id, b.id);

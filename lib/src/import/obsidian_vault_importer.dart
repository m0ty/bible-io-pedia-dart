import 'dart:convert';
import 'dart:io';

import 'package:bible_io_references/bible_io_references.dart';
import 'package:crypto/crypto.dart';
import 'package:path/path.dart' as p;
import 'package:yaml/yaml.dart';

import '../model/bible_citation.dart';
import '../model/bible_pedia_bundle_codec.dart';
import '../model/bundle_metadata.dart';
import '../model/category_descriptor.dart';
import '../model/editorial_coverage.dart';
import '../model/encyclopedia_bundle.dart';
import '../model/encyclopedia_entry.dart';
import '../model/encyclopedia_image.dart';
import '../model/entry_link.dart';
import '../model/entry_type.dart';
import '../model/pedia_entry_id.dart';
import '../model/relationship_kind_descriptor.dart';

const _generatedDataSentinel = '.bible-pedia-generated';
const _bundleFileName = 'encyclopedia.bundle.json';

void _validateReleaseMetadata({
  required bool releaseMode,
  required bool hasExplicitContentVersion,
  required String contentVersion,
  required BundleProvenance? provenance,
}) {
  if (!releaseMode) return;
  final missing = <String>[
    if (!hasExplicitContentVersion || contentVersion.trim().isEmpty)
      'contentVersion',
    if (provenance?.sourceRevision?.trim().isEmpty ?? true) 'sourceRevision',
    if (provenance?.generatorRevision?.trim().isEmpty ?? true)
      'generatorRevision',
  ];
  if (missing.isNotEmpty) {
    throw ArgumentError(
      'Release mode requires explicit content, source, and generator '
      'revisions; missing ${missing.join(', ')}.',
    );
  }
}

/// Converts an Obsidian vault into portable, one-entry-per-file JSON data.
final class ObsidianVaultImporter {
  const ObsidianVaultImporter({
    this.language = BibleLanguageEnum.auto,
    this.datasetId = BibleEncyclopediaBundle.defaultDatasetId,
    this.contentLanguageCode = 'und',
    String? contentVersion,
    this.requireExplicitIds = false,
    this.releaseMode = false,
    this.coverage,
    this.categories,
    this.relationshipKinds,
    this.provenance,
    this.rights,
  }) : contentVersion =
           contentVersion ?? BibleEncyclopediaBundle.defaultContentVersion,
       _hasExplicitContentVersion = contentVersion != null;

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

  final bool _hasExplicitContentVersion;

  /// Whether every note must declare an immutable `id` in frontmatter.
  ///
  /// The default preserves legacy vault imports that derive IDs from paths and
  /// titles. Release pipelines should enable this so editorial renames cannot
  /// accidentally change identity.
  final bool requireExplicitIds;

  /// Whether reproducible release metadata is required before importing.
  ///
  /// Release mode requires an explicitly supplied, non-blank content version
  /// plus both the source and generator revisions in [provenance].
  final bool releaseMode;

  /// Explicit editorial coverage. Omitted coverage defaults to not covered.
  final EditorialCoverage? coverage;

  /// Content-provided category labels and descriptions.
  ///
  /// When omitted, the bundle derives backward-compatible English defaults.
  final Iterable<CategoryDescriptor>? categories;

  /// Localized labels and inverse semantics for authored relationship kinds.
  ///
  /// When provided, every non-null relationship `kind` in the vault must be
  /// declared. Omission preserves compatibility with older untyped vaults.
  final Iterable<RelationshipKindDescriptor>? relationshipKinds;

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
    _validateReleaseMetadata(
      releaseMode: releaseMode,
      hasExplicitContentVersion: _hasExplicitContentVersion,
      contentVersion: contentVersion,
      provenance: provenance,
    );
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

    final configuredCategories = categories == null
        ? null
        : List<CategoryDescriptor>.unmodifiable(categories!);
    final configuredCategoriesById = _configuredCategoriesById(
      configuredCategories,
    );
    final configuredRelationshipKinds = relationshipKinds == null
        ? null
        : List<RelationshipKindDescriptor>.unmodifiable(relationshipKinds!);
    final configuredRelationshipKindsById = _configuredRelationshipKindsById(
      configuredRelationshipKinds,
    );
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
        final pathType = _entryTypeForPath(relativeSource);
        final pathCategory = _categoryPath(pathType, relativeSource);
        final categoryId = parsed.categoryId ?? pathCategory;
        final configuredCategory = configuredCategoriesById[categoryId];
        if (configuredCategories != null && configuredCategory == null) {
          throw FormatException(
            '$relativeSource: categoryId "$categoryId" is not declared by '
            'the configured categories.',
          );
        }
        final type = configuredCategory?.entryType ?? pathType;
        final idCategoryPath =
            pathType == EntryType.other && configuredCategory != null
            ? configuredCategory.entryType.name
            : pathCategory;
        if (requireExplicitIds && parsed.id == null) {
          throw FormatException(
            '$relativeSource: missing required immutable frontmatter "id". '
            'Add an explicit ID, or disable requireExplicitIds only for a '
            'one-time legacy migration.',
          );
        }
        final id = parsed.id ?? '$idCategoryPath/${_slug(parsed.title)}';
        drafts.add(
          _EntryDraft(
            file: note,
            id: id,
            categoryId: categoryId,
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
    final entriesByLookupId = <String, _EntryDraft>{};
    for (final draft in drafts) {
      entriesByLookupId[draft.id] = draft;
      for (final legacyId in draft.note.legacyIds) {
        entriesByLookupId[legacyId] = draft;
      }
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
          final referenceKey = '$normalized\u0000${reference.role.name}';
          if (!seenReferences.add(referenceKey)) {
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
        final pendingImages = <_PendingImageImport>[];
        final usedImageDestinations = <String>{};
        for (final image in draft.note.images) {
          if (_isRemoteImageUri(image.source)) {
            pendingImages.add(
              _PendingImageImport(link: image, originalSources: [image.source]),
            );
            continue;
          }

          final resolved = await _resolveLocalImage(
            image.source,
            noteFile: draft.file,
            vaultDirectory: vaultDirectory,
            resolvedVaultPath: resolvedVaultPath,
            imagesByName: imagesByName,
          );
          if (resolved == null) {
            warnings.add(
              ObsidianImportWarning(
                sourcePath: draft.sourcePath,
                message: 'Could not resolve image "${image.source}".',
              ),
            );
            continue;
          }

          _PendingImageImport? matchingImport;
          for (final pending in pendingImages) {
            final existing = pending.resolvedLocalImage;
            if (existing != null &&
                await FileSystemEntity.identical(
                  existing.path,
                  resolved.path,
                )) {
              matchingImport = pending;
              break;
            }
          }
          if (matchingImport == null) {
            pendingImages.add(
              _PendingImageImport(
                link: image,
                originalSources: [image.source],
                resolvedLocalImage: resolved,
              ),
            );
          } else {
            matchingImport.link = _mergeImageLinks(
              matchingImport.link,
              image,
              sourcePath: draft.sourcePath,
            );
            matchingImport.originalSources.add(image.source);
          }
        }

        for (final pending in pendingImages) {
          final imported = await _importImage(
            pending.link,
            draft: draft,
            outputDirectory: stagingDirectory,
            originalSources: pending.originalSources,
            resolvedLocalImage: pending.resolvedLocalImage,
            resolvedVaultPath: resolvedVaultPath,
            copyImage: copyImages,
            usedDestinations: usedImageDestinations,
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
        final seenLinks = <EntryLink>{};
        for (final link in draft.note.links) {
          if (configuredRelationshipKinds != null &&
              link.kind != null &&
              !configuredRelationshipKindsById.containsKey(link.kind)) {
            throw FormatException(
              '${draft.sourcePath}: relationship kind "${link.kind}" is not '
              'declared by the configured relationship kinds.',
            );
          }
          _EntryDraft? resolved;
          if (link.entryId != null) {
            resolved = entriesByLookupId[link.entryId];
            if (resolved == null) {
              warnings.add(
                ObsidianImportWarning(
                  sourcePath: draft.sourcePath,
                  message: 'Unresolved relationship entryId "${link.entryId}".',
                ),
              );
            }
          } else {
            final target = link.target!;
            final candidates =
                entriesByTitle[_normalizedTitle(target)] ?? const [];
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
                    message: link.isWikiLink
                        ? 'Ambiguous wiki link "$target".'
                        : 'Ambiguous relationship target "$target".',
                  ),
                );
              }
            } else {
              warnings.add(
                ObsidianImportWarning(
                  sourcePath: draft.sourcePath,
                  message: link.isWikiLink
                      ? 'Unresolved wiki link "$target".'
                      : 'Unresolved relationship target "$target".',
                ),
              );
            }
          }
          final target = link.target ?? resolved?.note.title ?? link.entryId!;
          final resolvedLink = EntryLink(
            target: target,
            label: link.label ?? resolved?.note.title ?? target,
            entryId: resolved?.id,
            kind: link.kind,
          );
          if (seenLinks.add(resolvedLink)) links.add(resolvedLink);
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
                  for (final originalSource in imported.originalSources)
                    if (imported.image != null)
                      _imageSourceKey(originalSource): imported.image!,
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
          p.join('entries', '${_portableDestinationId(draft.id)}.json'),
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
        categories: configuredCategories,
        relationshipKinds: configuredRelationshipKinds,
        provenance: provenance,
        rights: rights,
      );
      await _writeJson(
        File(p.join(stagingDirectory.path, _bundleFileName)),
        const BiblePediaBundleCodec().encode(bundle),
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

Map<String, CategoryDescriptor> _configuredCategoriesById(
  List<CategoryDescriptor>? categories,
) {
  if (categories == null) return const <String, CategoryDescriptor>{};
  final result = <String, CategoryDescriptor>{};
  for (var index = 0; index < categories.length; index++) {
    final category = categories[index];
    if (result.containsKey(category.id)) {
      throw FormatException(
        'configured categories contain duplicate ID "${category.id}" at '
        'index $index',
      );
    }
    result[category.id] = category;
  }
  return Map<String, CategoryDescriptor>.unmodifiable(result);
}

Map<String, RelationshipKindDescriptor> _configuredRelationshipKindsById(
  List<RelationshipKindDescriptor>? relationshipKinds,
) {
  if (relationshipKinds == null) {
    return const <String, RelationshipKindDescriptor>{};
  }
  final result = <String, RelationshipKindDescriptor>{};
  for (var index = 0; index < relationshipKinds.length; index++) {
    final descriptor = relationshipKinds[index];
    if (result.containsKey(descriptor.id)) {
      throw FormatException(
        'configured relationship kinds contain duplicate ID '
        '"${descriptor.id}" at index $index',
      );
    }
    result[descriptor.id] = descriptor;
  }
  return Map<String, RelationshipKindDescriptor>.unmodifiable(result);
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
  final List<_AuthoredLink> links;
  final List<String> tags;
}

final class _ImageLink {
  const _ImageLink({
    required this.source,
    required this.altText,
    this.caption,
    this.credit,
    this.license,
    this.mimeType,
    this.aspectRatio,
    this.sha256,
  });

  final String source;
  final String altText;
  final String? caption;
  final String? credit;
  final String? license;
  final String? mimeType;
  final double? aspectRatio;
  final String? sha256;
}

final class _ReferenceText {
  const _ReferenceText({required this.sourceText, required this.role});

  final String sourceText;
  final CitationRole role;
}

final class _AuthoredLink {
  const _AuthoredLink({
    this.target,
    this.label,
    this.entryId,
    this.kind,
    required this.isWikiLink,
  }) : assert(target != null || entryId != null);

  final String? target;
  final String? label;
  final String? entryId;
  final String? kind;
  final bool isWikiLink;
}

final class _ImportedImage {
  _ImportedImage({
    required Iterable<String> originalSources,
    required this.image,
    required this.wasCopied,
  }) : originalSources = List<String>.unmodifiable(originalSources);

  final List<String> originalSources;
  final EncyclopediaImage? image;
  final bool wasCopied;
}

final class _PendingImageImport {
  _PendingImageImport({
    required this.link,
    required Iterable<String> originalSources,
    this.resolvedLocalImage,
  }) : originalSources = List<String>.of(originalSources);

  _ImageLink link;
  final List<String> originalSources;
  final File? resolvedLocalImage;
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
    ..._yamlReferenceTexts(
      split.frontMatter,
      const ['keyPassage', 'keyPassages'],
      defaultRole: CitationRole.keyPassage,
      sourcePath: sourcePath,
    ),
    ..._yamlReferenceTexts(
      split.frontMatter,
      const [
        'citation',
        'citations',
        'reference',
        'references',
        'bibleReferences',
      ],
      defaultRole: CitationRole.mention,
      sourcePath: sourcePath,
    ),
    for (final line in referenceLines)
      if (_cleanListItem(line).isNotEmpty)
        _ReferenceText(
          sourceText: _cleanListItem(line),
          role: CitationRole.mention,
        ),
  ];

  final images = <_ImageLink>[];
  for (final image in _yamlImageLinks(split.frontMatter, const [
    'image',
    'images',
  ], sourcePath: sourcePath)) {
    if (_isImagePath(image.source) || _isRemoteImageUri(image.source)) {
      images.add(image);
    } else {
      warnings.add(
        ObsidianImportWarning(
          sourcePath: sourcePath,
          message: 'Ignored unsupported image source "${image.source}".',
        ),
      );
    }
  }

  final markdownLiterals = _MarkdownLiteralMap(contentForLinksAndImages);
  final obsidianEmbed = RegExp(r'!\[\[([^\]]+)\]\]');
  for (final match in obsidianEmbed.allMatches(contentForLinksAndImages)) {
    if (markdownLiterals.contains(match.start)) continue;
    final parts = match.group(1)!.split('|');
    final imageSource = parts.first.trim();
    if (!_isImagePath(imageSource)) {
      continue;
    }
    final rawAlt = parts.length > 1 ? parts.sublist(1).join('|').trim() : '';
    final alt = RegExp(r'^\d+(?:x\d+)?$').hasMatch(rawAlt) ? '' : rawAlt;
    images.add(_ImageLink(source: imageSource, altText: alt));
  }

  for (final match in _markdownImageSyntax(
    contentForLinksAndImages,
    markdownLiterals,
  )) {
    final imageSource = _markdownDestination(match.destination);
    if (_isImagePath(imageSource) || _isRemoteImageUri(imageSource)) {
      images.add(
        _ImageLink(source: imageSource, altText: match.altText.trim()),
      );
    }
  }

  final deduplicatedImages = <_ImageLink>[];
  final imageIndexes = <String, int>{};
  for (final image in images) {
    final key = _imageSourceKey(image.source);
    if (key.isEmpty) {
      continue;
    }
    final existingIndex = imageIndexes[key];
    if (existingIndex == null) {
      imageIndexes[key] = deduplicatedImages.length;
      deduplicatedImages.add(image);
    } else {
      deduplicatedImages[existingIndex] = _mergeImageLinks(
        deduplicatedImages[existingIndex],
        image,
        sourcePath: sourcePath,
      );
    }
  }

  final links = <_AuthoredLink>[
    ..._yamlRelationships(split.frontMatter, const [
      'relationship',
      'relationships',
      'relatedEntry',
      'relatedEntries',
    ], sourcePath: sourcePath),
  ];
  final linkKeys = <String>{
    for (final link in links)
      if (link.target != null)
        '${_normalizedTitle(link.target!)}\u0000'
            '${(link.label ?? p.basenameWithoutExtension(link.target!)).toLowerCase()}',
  };
  final wikiLink = RegExp(r'\[\[([^\]]+)\]\]');
  for (final match in wikiLink.allMatches(contentForLinksAndImages)) {
    if (markdownLiterals.contains(match.start) ||
        (match.start > 0 && contentForLinksAndImages[match.start - 1] == '!')) {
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
      links.add(_AuthoredLink(target: target, label: label, isWikiLink: true));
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

List<_ReferenceText> _yamlReferenceTexts(
  YamlMap? yaml,
  List<String> keys, {
  required CitationRole defaultRole,
  required String sourcePath,
}) {
  final references = <_ReferenceText>[];
  for (final key in keys) {
    if (yaml == null || !yaml.containsKey(key)) continue;
    final items = _yamlItems(yaml[key]);
    for (var index = 0; index < items.length; index++) {
      final item = items[index];
      if (item is Map) {
        final passage = _requiredYamlMapString(
          item,
          'passage',
          '$sourcePath: frontmatter "$key[$index]"',
        );
        final roleValue = item['role'];
        final role = roleValue == null
            ? defaultRole
            : _frontmatterCitationRole(
                roleValue,
                '$sourcePath: frontmatter "$key[$index].role"',
              );
        references.add(_ReferenceText(sourceText: passage, role: role));
        continue;
      }
      if (item != null && item.toString().trim().isNotEmpty) {
        references.add(
          _ReferenceText(sourceText: item.toString().trim(), role: defaultRole),
        );
      }
    }
  }
  return references;
}

CitationRole _frontmatterCitationRole(Object? value, String context) {
  if (value is! String || value.trim().isEmpty) {
    throw FormatException('$context must be a non-blank string.');
  }
  final normalized = value.trim().toLowerCase().replaceAll(
    RegExp(r'[-_\s]'),
    '',
  );
  return switch (normalized) {
    'key' || 'keypassage' => CitationRole.keyPassage,
    'mention' => CitationRole.mention,
    'definition' => CitationRole.definition,
    'background' => CitationRole.background,
    _ => throw FormatException(
      '$context has unsupported role "$value"; expected keyPassage, '
      'mention, definition, or background.',
    ),
  };
}

List<_AuthoredLink> _yamlRelationships(
  YamlMap? yaml,
  List<String> keys, {
  required String sourcePath,
}) {
  final relationships = <_AuthoredLink>[];
  final seen = <String>{};
  for (final key in keys) {
    if (yaml == null || !yaml.containsKey(key)) continue;
    final items = _yamlItems(yaml[key]);
    for (var index = 0; index < items.length; index++) {
      final item = items[index];
      final context = '$sourcePath: frontmatter "$key[$index]"';
      final _AuthoredLink relationship;
      if (item is Map) {
        final target = _optionalYamlMapString(item, 'target', context);
        final entryId = _optionalYamlMapString(item, 'entryId', context);
        if (target == null && entryId == null) {
          throw FormatException(
            '$context must provide a non-blank target or entryId.',
          );
        }
        if (target != null && entryId != null) {
          throw FormatException(
            '$context must provide exactly one of target or entryId.',
          );
        }
        if (entryId != null && !PediaEntryId.isValidLegacy(entryId)) {
          throw FormatException(
            '$context.entryId ${PediaEntryId.legacyGrammarDescription}; '
            'found "$entryId".',
          );
        }
        relationship = _AuthoredLink(
          target: target,
          label: _optionalYamlMapString(item, 'label', context),
          entryId: entryId,
          kind: _optionalYamlMapString(item, 'kind', context),
          isWikiLink: false,
        );
      } else if (item is String && item.trim().isNotEmpty) {
        relationship = _AuthoredLink(target: item.trim(), isWikiLink: false);
      } else {
        throw FormatException(
          '$context must be a non-blank target string or an object.',
        );
      }

      final relationshipKey = [
        relationship.entryId ?? '',
        relationship.target ?? '',
        relationship.label ?? '',
        relationship.kind ?? '',
      ].join('\u0000');
      if (seen.add(relationshipKey)) relationships.add(relationship);
    }
  }
  return relationships;
}

List<_ImageLink> _yamlImageLinks(
  YamlMap? yaml,
  List<String> keys, {
  required String sourcePath,
}) {
  final images = <_ImageLink>[];
  for (final key in keys) {
    if (yaml == null || !yaml.containsKey(key)) continue;
    final items = _yamlItems(yaml[key]);
    for (var index = 0; index < items.length; index++) {
      final item = items[index];
      if (item is Map) {
        final context = '$sourcePath: frontmatter $key[$index]';
        final image = _ImageLink(
          source: _requiredYamlMapString(item, 'source', context),
          altText:
              _optionalYamlMapString(
                item,
                'altText',
                context,
                allowEmpty: true,
              ) ??
              _optionalYamlMapString(item, 'alt', context, allowEmpty: true) ??
              '',
          caption: _optionalYamlMapString(item, 'caption', context),
          credit: _optionalYamlMapString(item, 'credit', context),
          license: _optionalYamlMapString(item, 'license', context),
          mimeType:
              _optionalYamlMapString(item, 'mimeType', context) ??
              _optionalYamlMapString(item, 'mime', context),
          aspectRatio: _optionalYamlAspectRatio(item, context),
          sha256:
              _optionalYamlMapString(item, 'sha256', context) ??
              _optionalYamlMapString(item, 'hash', context),
        );
        _validateAuthoredImage(image, context);
        images.add(image);
        continue;
      }
      if (item != null && item.toString().trim().isNotEmpty) {
        images.add(_ImageLink(source: item.toString().trim(), altText: ''));
      }
    }
  }
  return images;
}

void _validateAuthoredImage(_ImageLink image, String context) {
  try {
    EncyclopediaImage(
      source: _isRemoteImageUri(image.source) ? image.source : 'image.png',
      altText: image.altText,
      caption: image.caption,
      credit: image.credit,
      license: image.license,
      mimeType: image.mimeType,
      aspectRatio: image.aspectRatio,
      sha256: image.sha256,
    );
  } on ArgumentError catch (error) {
    final field = error.name ?? 'value';
    throw FormatException('$context.$field is invalid: ${error.message}');
  }
}

List<Object?> _yamlItems(Object? value) =>
    value is YamlList || value is List<Object?>
    ? List<Object?>.from(value as Iterable<Object?>)
    : <Object?>[value];

String _requiredYamlMapString(
  Map<dynamic, dynamic> map,
  String key,
  String context,
) {
  final value = map[key];
  if (value is! String || value.trim().isEmpty) {
    throw FormatException('$context.$key must be a non-blank string.');
  }
  return value.trim();
}

String? _optionalYamlMapString(
  Map<dynamic, dynamic> map,
  String key,
  String context, {
  bool allowEmpty = false,
}) {
  if (!map.containsKey(key) || map[key] == null) return null;
  final value = map[key];
  if (value is! String || (!allowEmpty && value.trim().isEmpty)) {
    throw FormatException(
      '$context.$key must be ${allowEmpty ? 'a string' : 'a non-blank string'}.',
    );
  }
  return value.trim();
}

double? _optionalYamlAspectRatio(Map<dynamic, dynamic> map, String context) {
  if (!map.containsKey('aspectRatio') || map['aspectRatio'] == null) {
    return null;
  }
  final value = map['aspectRatio'];
  if (value is num) return value.toDouble();
  if (value is String) {
    final trimmed = value.trim();
    final direct = double.tryParse(trimmed);
    if (direct != null) return direct;
    final ratio = RegExp(
      r'^(\d+(?:\.\d+)?)\s*[:/]\s*(\d+(?:\.\d+)?)$',
    ).firstMatch(trimmed);
    if (ratio != null) {
      final width = double.parse(ratio.group(1)!);
      final height = double.parse(ratio.group(2)!);
      if (height != 0) return width / height;
    }
  }
  throw FormatException(
    '$context.aspectRatio must be a positive number or width:height string.',
  );
}

_ImageLink _mergeImageLinks(
  _ImageLink first,
  _ImageLink second, {
  required String sourcePath,
}) {
  _requireMatchingImageMetadata(
    first.caption,
    second.caption,
    'caption',
    first.source,
    sourcePath,
  );
  _requireMatchingImageMetadata(
    first.credit,
    second.credit,
    'credit',
    first.source,
    sourcePath,
  );
  _requireMatchingImageMetadata(
    first.license,
    second.license,
    'license',
    first.source,
    sourcePath,
  );
  _requireMatchingImageMetadata(
    first.mimeType?.toLowerCase(),
    second.mimeType?.toLowerCase(),
    'mimeType',
    first.source,
    sourcePath,
  );
  _requireMatchingImageMetadata(
    first.aspectRatio,
    second.aspectRatio,
    'aspectRatio',
    first.source,
    sourcePath,
  );
  _requireMatchingImageMetadata(
    first.sha256?.toLowerCase(),
    second.sha256?.toLowerCase(),
    'sha256',
    first.source,
    sourcePath,
  );
  return _ImageLink(
    source: first.source,
    altText: first.altText.isNotEmpty ? first.altText : second.altText,
    caption: first.caption ?? second.caption,
    credit: first.credit ?? second.credit,
    license: first.license ?? second.license,
    mimeType: first.mimeType ?? second.mimeType,
    aspectRatio: first.aspectRatio ?? second.aspectRatio,
    sha256: first.sha256 ?? second.sha256,
  );
}

void _requireMatchingImageMetadata(
  Object? first,
  Object? second,
  String field,
  String source,
  String sourcePath,
) {
  if (first != null && second != null && first != second) {
    throw FormatException(
      '$sourcePath: image "$source" declares conflicting $field values.',
    );
  }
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
  required Directory outputDirectory,
  required Iterable<String> originalSources,
  required File? resolvedLocalImage,
  required String resolvedVaultPath,
  required bool copyImage,
  required Set<String> usedDestinations,
}) async {
  if (_isRemoteImageUri(link.source)) {
    String? verifiedSha256;
    final uri = Uri.parse(link.source.trim());
    if (uri.scheme == 'data') {
      final UriData data;
      try {
        data = UriData.fromUri(uri);
      } on FormatException catch (error) {
        throw FormatException(
          '${draft.sourcePath}: image "${link.source}" is not a valid data '
          'URI: ${error.message}',
        );
      }
      verifiedSha256 = sha256.convert(data.contentAsBytes()).toString();
      final declaredSha256 = link.sha256?.toLowerCase();
      if (declaredSha256 != null && declaredSha256 != verifiedSha256) {
        throw FormatException(
          '${draft.sourcePath}: data image does not match its declared '
          'SHA-256 digest.',
        );
      }
    }
    return _ImportedImage(
      originalSources: originalSources,
      image: _imageFromLink(
        link,
        source: link.source,
        verifiedSha256: verifiedSha256,
      ),
      wasCopied: false,
    );
  }

  final resolved = resolvedLocalImage;
  if (resolved == null) {
    throw StateError(
      'A local image must be resolved before it can be imported.',
    );
  }

  final actualSha256 = (await sha256.bind(resolved.openRead()).first)
      .toString();
  final declaredSha256 = link.sha256?.toLowerCase();
  if (declaredSha256 != null && declaredSha256 != actualSha256) {
    throw FormatException(
      '${draft.sourcePath}: image "${link.source}" does not match its '
      'declared SHA-256 digest.',
    );
  }

  if (!copyImage) {
    return _ImportedImage(
      originalSources: originalSources,
      image: _imageFromLink(
        link,
        source: _portablePath(
          p.relative(resolved.path, from: resolvedVaultPath),
        ),
        verifiedSha256: actualSha256,
      ),
      wasCopied: false,
    );
  }

  final baseName = _safeFileName(p.basename(resolved.path));
  final destinationId = _portableDestinationId(draft.id);
  var destination = _portablePath(p.join('images', destinationId, baseName));
  var suffix = 2;
  while (!usedDestinations.add(destination.toLowerCase())) {
    final extension = p.extension(baseName);
    final stem = p.basenameWithoutExtension(baseName);
    destination = _portablePath(
      p.join('images', destinationId, '$stem-$suffix$extension'),
    );
    suffix++;
  }
  final destinationFile = File(p.join(outputDirectory.path, destination));
  await destinationFile.parent.create(recursive: true);
  await resolved.copy(destinationFile.path);
  return _ImportedImage(
    originalSources: originalSources,
    image: _imageFromLink(
      link,
      source: destination,
      verifiedSha256: actualSha256,
    ),
    wasCopied: true,
  );
}

EncyclopediaImage _imageFromLink(
  _ImageLink link, {
  required String source,
  String? verifiedSha256,
}) => EncyclopediaImage(
  source: source,
  altText: link.altText,
  caption: link.caption,
  credit: link.credit,
  license: link.license,
  mimeType: link.mimeType,
  aspectRatio: link.aspectRatio,
  sha256: verifiedSha256 ?? link.sha256,
);

Future<File?> _resolveLocalImage(
  String source, {
  required File noteFile,
  required Directory vaultDirectory,
  required String resolvedVaultPath,
  required Map<String, List<File>> imagesByName,
}) async {
  var cleaned = source.trim();
  final suffix = cleaned.indexOf(RegExp(r'[?#]'));
  if (suffix >= 0) {
    cleaned = cleaned.substring(0, suffix);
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
  var markdownLiterals = _MarkdownLiteralMap(markdown);
  var rewritten = _replaceMarkdownImages(markdown, markdownLiterals, (match) {
    final alt = match.altText.trim();
    final source = _markdownDestination(match.destination);
    final image = imagesByOriginalSource[_imageSourceKey(source)];
    return image == null
        ? (alt.isEmpty ? p.basenameWithoutExtension(source) : alt)
        : '![$alt](${_markdownImagePath(image.source)})';
  });
  markdownLiterals = _MarkdownLiteralMap(rewritten);
  rewritten = rewritten.replaceAllMapped(RegExp(r'!\[\[([^\]]+)\]\]'), (match) {
    if (markdownLiterals.contains(match.start)) return match.group(0)!;
    final parts = match.group(1)!.split('|');
    final source = parts.first.trim();
    final rawAlt = parts.length > 1 ? parts.sublist(1).join('|').trim() : '';
    final alt = RegExp(r'^\d+(?:x\d+)?$').hasMatch(rawAlt)
        ? p.basenameWithoutExtension(source)
        : rawAlt;
    final image = imagesByOriginalSource[_imageSourceKey(source)];
    return image == null
        ? (alt.isEmpty ? p.basenameWithoutExtension(source) : alt)
        : '![${alt.isEmpty ? image.altText : alt}]'
              '(${_markdownImagePath(image.source)})';
  });
  return _rewriteWikiLinks(rewritten, links);
}

String _rewriteWikiLinks(String markdown, List<EntryLink> links) {
  final markdownLiterals = _MarkdownLiteralMap(markdown);
  final resolved = <String, EntryLink>{
    for (final link in links)
      '${_normalizedTitle(link.target)}\u0000${link.label.toLowerCase()}': link,
  };
  return markdown.replaceAllMapped(RegExp(r'\[\[([^\]]+)\]\]'), (match) {
    if (markdownLiterals.contains(match.start) ||
        (match.start > 0 && markdown[match.start - 1] == '!')) {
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

String _replaceMarkdownImages(
  String markdown,
  _MarkdownLiteralMap literals,
  String Function(_MarkdownImageSyntax match) replacement,
) {
  final output = StringBuffer();
  var cursor = 0;
  for (final match in _markdownImageSyntax(markdown, literals)) {
    output
      ..write(markdown.substring(cursor, match.start))
      ..write(replacement(match));
    cursor = match.end;
  }
  if (cursor == 0) return markdown;
  output.write(markdown.substring(cursor));
  return output.toString();
}

Iterable<_MarkdownImageSyntax> _markdownImageSyntax(
  String markdown,
  _MarkdownLiteralMap literals,
) sync* {
  var searchStart = 0;
  while (searchStart < markdown.length) {
    final start = markdown.indexOf('![', searchStart);
    if (start < 0) break;
    searchStart = start + 2;
    if (literals.contains(start)) continue;

    final labelEnd = _markdownClosingBracket(markdown, start + 2, literals);
    if (labelEnd < 0 ||
        labelEnd + 1 >= markdown.length ||
        markdown.codeUnitAt(labelEnd + 1) != 0x28 ||
        literals.contains(labelEnd + 1)) {
      continue;
    }
    final destinationStart = labelEnd + 2;
    final destinationEnd = _markdownClosingParenthesis(
      markdown,
      destinationStart,
      literals,
    );
    if (destinationEnd < 0) continue;

    final end = destinationEnd + 1;
    yield _MarkdownImageSyntax(
      start: start,
      end: end,
      altText: markdown.substring(start + 2, labelEnd),
      destination: markdown.substring(destinationStart, destinationEnd),
    );
    searchStart = end;
  }
}

int _markdownClosingBracket(
  String markdown,
  int start,
  _MarkdownLiteralMap literals,
) {
  var depth = 1;
  for (var cursor = start; cursor < markdown.length; cursor++) {
    if (literals.contains(cursor)) continue;
    final code = markdown.codeUnitAt(cursor);
    if (code == 0x5b) {
      depth++;
    } else if (code == 0x5d && --depth == 0) {
      return cursor;
    }
  }
  return -1;
}

int _markdownClosingParenthesis(
  String markdown,
  int start,
  _MarkdownLiteralMap literals,
) {
  var depth = 1;
  var insideAngleDestination =
      start < markdown.length &&
      markdown.codeUnitAt(start) == 0x3c &&
      !literals.contains(start);
  for (var cursor = start; cursor < markdown.length; cursor++) {
    if (literals.contains(cursor)) continue;
    final code = markdown.codeUnitAt(cursor);
    if (insideAngleDestination) {
      if (code == 0x3e) insideAngleDestination = false;
      continue;
    }
    if (code == 0x28) {
      depth++;
    } else if (code == 0x29 && --depth == 0) {
      return cursor;
    }
  }
  return -1;
}

final class _MarkdownImageSyntax {
  const _MarkdownImageSyntax({
    required this.start,
    required this.end,
    required this.altText,
    required this.destination,
  });

  final int start;
  final int end;
  final String altText;
  final String destination;
}

final class _MarkdownLiteralMap {
  _MarkdownLiteralMap(String source)
    : _literalCodeUnits = List<bool>.filled(source.length, false) {
    _markFencedCode(source);
    _markInlineCode(source);
    _markBackslashEscapes(source);
  }

  final List<bool> _literalCodeUnits;

  bool contains(int offset) =>
      offset >= 0 &&
      offset < _literalCodeUnits.length &&
      _literalCodeUnits[offset];

  void _markFencedCode(String source) {
    final openingPattern = RegExp(
      r'^ {0,3}(`{3,}|~{3,})[^\r\n]*(?:\r?\n|$)',
      multiLine: true,
    );
    var searchStart = 0;
    while (searchStart < source.length) {
      final opening = _firstMatchFrom(openingPattern, source, searchStart);
      if (opening == null) break;
      final marker = opening.group(1)!;
      final markerCharacter = RegExp.escape(marker[0]);
      final closingPattern = RegExp(
        '^ {0,3}$markerCharacter{${marker.length},}[ \\t]*\\r?\$',
        multiLine: true,
      );
      final closing = _firstMatchFrom(closingPattern, source, opening.end);
      final end = closing?.end ?? source.length;
      _markRange(opening.start, end);
      searchStart = end;
    }
  }

  void _markInlineCode(String source) {
    var cursor = 0;
    while (cursor < source.length) {
      if (contains(cursor) || source.codeUnitAt(cursor) != 0x60) {
        cursor++;
        continue;
      }
      final openingEnd = _backtickRunEnd(source, cursor);
      final delimiterLength = openingEnd - cursor;
      var search = openingEnd;
      var closingEnd = -1;
      while (search < source.length) {
        if (contains(search) || source.codeUnitAt(search) != 0x60) {
          search++;
          continue;
        }
        final runEnd = _backtickRunEnd(source, search);
        if (runEnd - search == delimiterLength) {
          closingEnd = runEnd;
          break;
        }
        search = runEnd;
      }
      if (closingEnd < 0) {
        cursor = openingEnd;
        continue;
      }
      _markRange(cursor, closingEnd);
      cursor = closingEnd;
    }
  }

  void _markBackslashEscapes(String source) {
    var cursor = 0;
    while (cursor + 1 < source.length) {
      if (!contains(cursor) &&
          source.codeUnitAt(cursor) == 0x5c &&
          !contains(cursor + 1) &&
          _isMarkdownAsciiPunctuation(source.codeUnitAt(cursor + 1))) {
        _literalCodeUnits[cursor + 1] = true;
        cursor += 2;
      } else {
        cursor++;
      }
    }
  }

  int _backtickRunEnd(String source, int start) {
    var end = start;
    while (end < source.length &&
        !contains(end) &&
        source.codeUnitAt(end) == 0x60) {
      end++;
    }
    return end;
  }

  void _markRange(int start, int end) {
    for (var index = start; index < end; index++) {
      _literalCodeUnits[index] = true;
    }
  }
}

RegExpMatch? _firstMatchFrom(RegExp pattern, String source, int start) {
  for (final match in pattern.allMatches(source, start)) {
    return match;
  }
  return null;
}

bool _isMarkdownAsciiPunctuation(int code) =>
    (code >= 0x21 && code <= 0x2f) ||
    (code >= 0x3a && code <= 0x40) ||
    (code >= 0x5b && code <= 0x60) ||
    (code >= 0x7b && code <= 0x7e);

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

bool _isImagePath(String value) {
  final trimmed = value.trim();
  final suffixIndex = trimmed.indexOf(RegExp(r'[?#]'));
  final pathWithoutSuffix = suffixIndex < 0
      ? trimmed
      : trimmed.substring(0, suffixIndex);
  final path = _decodePath(
    pathWithoutSuffix,
  ).replaceFirst(RegExp(r'[. ]+$'), '');
  return RegExp(
    r'\.(?:png|jpe?g|gif|webp|svg|bmp|avif)$',
    caseSensitive: false,
  ).hasMatch(path);
}

bool _isRemoteImageUri(String value) {
  final uri = Uri.tryParse(value.trim());
  return uri != null &&
      (uri.scheme == 'http' ||
          uri.scheme == 'https' ||
          (uri.scheme == 'data' &&
              value.trim().toLowerCase().startsWith('data:image/')));
}

String _imageSourceKey(String value) {
  // URL paths, data payloads, and POSIX filenames can all be case-sensitive.
  // Deduplicating different spellings is less harmful than conflating two
  // distinct authored images, so source identity is exact after trimming.
  return value.trim();
}

String _safeFileName(String value) {
  return _portableDestinationSegment(value, fallback: 'image');
}

String _portableDestinationId(String id) =>
    id.split('/').map(_portableDestinationSegment).join('/');

String _portableDestinationSegment(String value, {String fallback = 'entry'}) {
  var safe = value
      .replaceAll(RegExp(r'[<>:"/\\|?*\x00-\x1f\x7f]'), '-')
      .trim()
      .replaceFirst(RegExp(r'[. ]+$'), '');
  if (safe.isEmpty) safe = fallback;
  if (_windowsReservedPathSegment.hasMatch(safe)) safe = '_$safe';
  return safe;
}

final RegExp _windowsReservedPathSegment = RegExp(
  r'^(?:con|prn|aux|nul|com[1-9]|lpt[1-9])(?:\..*)?$',
  caseSensitive: false,
);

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

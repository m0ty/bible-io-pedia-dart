# Bible Pedia Dart

A reusable Dart data layer and command-line importer for a Bible encyclopedia.
It converts an Obsidian vault into portable JSON, one file per note, then loads
those files into immutable Dart objects.

The project intentionally starts as pure Dart rather than a Flutter UI. Its
platform-neutral models can be consumed by a later Flutter, web, desktop, or
server application without coupling the data to a particular interface; the
file-system importer and repository live in a separate VM library.

## What is included

- `EncyclopediaEntry` objects with descriptions, aliases, images, tags,
  related entries, source paths, and typed Bible passages.
- Bible reference parsing and JSON serialization through
  [`bible_io_references`](https://pub.dev/packages/bible_io_references).
- Chapter-aware entry lookup that reports the exact citations matching the
  current Bible chapter, plus explicit editorial coverage for empty results.
- One `BiblePediaDataset` API that keeps metadata, rights, coverage, lookup,
  search, passage queries, and relationship edges together for UI consumers.
- A platform-neutral runtime bundle for Flutter, web, desktop, and server
  consumers, while retaining one JSON file per page.
- An Obsidian importer that understands `aka` lines, `Mentioned in:`, wiki
  links, Markdown images, Obsidian image embeds, and useful YAML frontmatter.
- A manifest-backed repository with schema, duplicate-ID, metadata, and path
  traversal validation.
- Stable validated IDs, legacy redirects, and data-defined categories.
- Unicode-normalized, token-aware search with highlights, facets, pagination,
  explicit sorting, shared entry filters, and structured passage constraints.
- Citation roles, relationship/backlink edges, count-ready metadata, safe
  `entry://` resolution, typed image sources, and typed load failures.
- Cross-platform runtime export/verification with SHA-256 file manifests.

## Add the package to an application

After a version is published to pub.dev, depend on that version normally:

```yaml
dependencies:
  bible_pedia_dart: ^0.1.0
```

Before the first pub.dev release, use a Git dependency pinned to a full commit
SHA so CI and release builds are reproducible:

```yaml
dependencies:
  bible_pedia_dart:
    git:
      url: https://github.com/m0ty/bible-io-pedia-dart.git
      ref: <full-commit-sha>
```

Avoid a sibling `path:` dependency in an independently built application. A
clean CI or deployment checkout contains only the application repository, so
the sibling package will not exist unless both projects share a workspace.

## Import the notebook

Install dependencies and run the importer from this directory:

```powershell
dart pub get
dart run bible_pedia_dart import `
  --vault "C:\Path\To\ObsidianProject" `
  --output data `
  --dataset-id bible-pedia `
  --content-language en `
  --content-version 1.0.0 `
  --covered-book mt --covered-book mk --covered-book lk --covered-book jo `
  --content-license AGPL-3.0-only `
  --attribution "Bible Pedia Dart contributors"
```

Useful switches:

- `--no-copy-images` keeps vault-relative local image paths instead of copying
  files. That output is only for consumers that retain the vault as the image
  base. The runtime exporter has no external image-root option, so reimport
  with image copying enabled before producing a self-contained artifact.
- `--language en` restricts reference parsing to English (`he`, `es`, and the
  other package-supported codes also work).
- `--content-language en` records the encyclopedia prose language independently
  of the language used to parse references. It defaults to `und` (undetermined).
- `--content-version 1.0.0` records a caller-controlled content revision in the
  runtime bundle.
- `--coverage-file coverage.json` accepts book defaults and chapter-specific
  editorial overrides. Repeatable `--covered-book` and
  `--partially-covered-book` switches are convenient for whole books.
- `--categories-file categories.json` supplies the complete JSON array of
  localized category descriptors (`id`, `label`, `entryType`, and optional
  `description`) instead of deriving English labels.
- `--relationship-kinds-file relationship-kinds.json` supplies localized
  directional descriptors (`id`, `outgoingLabel`, `incomingLabel`, and
  optional `inverseKindId` and `description`). When supplied, every authored
  relationship kind must be declared.
- `--source-revision` and `--generator-revision` make builds traceable.
- `--release` requires `--content-version`, `--source-revision`, and
  `--generator-revision` to be supplied explicitly.
- `--content-license` and `--attribution` travel with every runtime bundle.
- Imports require explicit immutable `id` frontmatter by default. Use
  `--no-require-explicit-ids` only for a one-time legacy migration; the library
  API exposes the same policy as `requireExplicitIds`.
- `--strict` rejects an import with warnings before replacing generated output.
- `--verbose` prints every warning.
- `--no-pretty` emits compact JSON.

The checked-in Gospel-coverage beta contains 328 entries and 3,688 unique Bible
references. The vault currently has no image files, so all generated image
lists are empty. Of those entries, 162 currently have descriptions and 322
have one or more Bible references; empty fields remain explicit rather than
being filled with invented content.

The checked-in snapshot records the generator commit that normalized its
curated entries. Its source vault is not version-controlled, so
`sourceRevision` uses a `sha256-tree:` digest over the importer-consumed files:
forward-slash relative paths sorted ordinally, with each UTF-8 path and raw file
body length-prefixed before hashing. This identifies the exact vault snapshot
without pretending it has a Git commit; the curated bundle may still contain
reviewed corrections that have not yet been moved back into that vault.

The remaining source-data warnings include:

- two empty notes (`Esau` and `Ishmael`);
- one duplicate reference in `Sin(ner)`;
- one unresolved `[[Miriam]]` source link in `Moses` (the checked-in runtime
  snapshot keeps the visible name but does not emit a broken navigation edge).

## Inspect generated data

```powershell
dart run bible_pedia_dart inspect --data data
dart run bible_pedia_dart inspect --data data --query Abraham --type person
```

Generated files use this layout:

```text
data/
  .bible-pedia-generated  # ownership marker for safe replacement
  encyclopedia.bundle.json # complete, single-read runtime asset
  manifest.json
  entries/
    concept/*.json
    event/*.json
    location/*.json
    person/*.json
  images/                  # created when the vault contains local images
```

`manifest.json` is a lightweight index. Each path in it points to a complete,
independently loadable entry. Imports are built in a staging directory and
swapped into place only after completion. The importer refuses to replace a
non-empty directory that it does not recognize as generated Bible Pedia data;
unreadable source notes and strict-mode warnings abort before the swap.

`encyclopedia.bundle.json` contains the same entries in one file, along with
its dataset ID, language/version, coverage, category descriptors, provenance,
license, and attribution. It is the preferred source for runtime export.

Create a complete application artifact instead of manually copying only JSON:

```powershell
dart run bible_pedia_dart export --data data --output runtime/1.0.0
dart run bible_pedia_dart verify --runtime runtime/1.0.0
```

The exported directory contains compact `encyclopedia.bundle.json`, the full
`images/` tree when present, and `runtime.manifest.json`. The manifest records
every payload path, byte length, and SHA-256 digest plus the bundle metadata.
Existing output is replaced only when its ownership marker proves it was
created by this exporter.

## Use the Dart objects

Load one complete artifact. A source returns the dataset together with its
manifest and logical resource origin, so metadata and local-image context are
not lost between screens:

```dart
import 'package:bible_pedia_dart/bible_pedia_io.dart';
import 'package:bible_io_references/bible_io_references.dart';

Future<void> main() async {
  final BiblePediaArtifact artifact =
      await JsonEncyclopediaRepository('data').load();
  final BiblePediaDataset dataset = artifact.dataset;
  print(dataset.identity); // bible-pedia/en@1.0.0
  final abraham = dataset.entryById('person/abraham')!;

  print(abraham.descriptionMarkdown);
  print(dataset.rights.attribution);
  for (final citation in abraham.bibleReferences) {
    print(citation.sourceText);       // Matthew 1:1
    print(citation.passage.toJson()); // bible_io_references Passage JSON
  }

  final results = dataset.searchResult(
    EncyclopediaQuery(
      text: 'city of david',
      filter: EntryFilter(
        types: const {EntryType.location},
        categories: const {'location'},
        tags: const {'gospel', 'jerusalem'},
        tagMatch: TagMatch.all,
      ),
      bibleReference: Passage.parse('Matthew 1-4'),
      limit: 10,
      offset: 0,
      sort: SearchSort.relevance,
    ),
  );
  print('${results.totalCount} results; ${results.categoryFacets}');
  for (final hit in results.hits) {
    print('${hit.score}: ${hit.entry.title} — ${hit.snippet}');
    print(hit.highlightRanges); // UTF-16 ranges within hit.snippet
  }

  final john3 = dataset.entriesForChapter(
    book: BibleBookEnum.john,
    chapter: 3,
    filter: EntryFilter(tags: const {'gospel'}),
  );
  print(john3.coverage);
  for (final match in john3.matches) {
    print(match.entry.title);
    print(match.matchingCitations.map((citation) => citation.sourceText));
  }

  final passage = Passage.parse('John 3:16-18; Acts 1');
  print(passage.books);
  print(passage.firstReference);
  print(passage.anchorWithin(BibleBookEnum.acts));
  final passageResults = dataset.entriesForPassage(passage);
  final verseResults = dataset.entriesForVerse(
    book: BibleBookEnum.john,
    chapter: 3,
    verse: 16,
  );
  print('${passageResults.matches.length} passage matches');
  print(passageResults.coverage);
  print('${verseResults.matches.length} verse matches');
  print(verseResults.coverage);

  final deepLink = PediaEntryUri.parse('entry://person/abraham');
  print(deepLink.resolve(dataset).kind); // EntryResolutionKind.canonical
  for (final edge in dataset.relationshipsOf(abraham.id)) {
    final descriptor = edge.kind == null
        ? null
        : dataset.relationshipKindById(edge.kind!);
    final label = descriptor?.labelForDirection(edge.direction) ?? edge.label;
    print('$label → ${edge.relatedEntry.title}');
  }

  final localImages = abraham.images
      .map((image) => image.imageSource)
      .whereType<LocalImageSource>();
  if (localImages.isNotEmpty) {
    print(artifact.resolveLocalImage(localImages.first).uri);
  }
}
```

`JsonEncyclopediaRepository` treats its data directory as the local-resource
root by default and verifies that every referenced local image is a regular,
contained file. For an authoring import created with `copyImages: false`, keep
the vault available and declare it explicitly:

```dart
final artifact = await JsonEncyclopediaRepository(
  'data',
  resourceRootPath: r'C:\Path\To\ObsidianProject',
).load();

// Directory-based callers can instead use:
final sameArtifact = await JsonEncyclopediaRepository.fromDirectory(
  Directory('data'),
  resourceDirectory: Directory(r'C:\Path\To\ObsidianProject'),
).load();
```

The interface intentionally exposes one spelling per operation. Historical
names such as `findById`, `operator []`, `searchResults`, `chapterEntries`, and
entry-only graph helpers remain temporarily available through deprecated
extensions; they are not requirements for new dataset implementations.
`BibleEncyclopedia` is likewise an explicitly deprecated low-level migration
type.

Search text is Unicode-normalized and every whitespace-delimited token must
match (tokens may occur in different indexed fields). Facets cover the full
filtered result set before pagination. Pass `results.nextCursor` back as the
next query's `cursor` with the same text, Bible reference, filter, and sort.
Cursors are integrity-checked and bound to `dataset.identity` plus the
normalized query, filters, and ordering, so stale or modified cursors throw a
non-retryable `InvalidSearchCursorException`. Use `query.copyWith(cursor: ...)`
for continuation; supplying an explicit offset clears an inherited cursor.
`EntryFilter.copyWith` retains omitted constraints and clears a constraint when
given an empty iterable. Highlight ranges are half-open UTF-16 offsets into the
returned snippet, ready for Dart `substring` or Flutter `TextSpan` splitting.

Chapter, passage, and verse APIs all return result wrappers whose canonical
editorial-status property is `coverage`. Their `matches` use the same
`EntryReferenceMatch` type, so a consumer can render the responsible citations
without separate chapter/passage branches. Category descriptors use `label`
for plural browse headings and `singularLabel` for one entry's detail label
(falling back to `label` when older JSON omits it).

Or decode one page without using `dart:io`:

```dart
import 'dart:convert';

import 'package:bible_pedia_dart/bible_pedia.dart';

final decoded = Map<String, Object?>.from(jsonDecode(jsonSource) as Map);
final entry = EncyclopediaEntry.fromJson(decoded);
```

Load the consolidated bundle from any source without importing `dart:io`:

```dart
import 'package:bible_pedia_dart/bible_pedia.dart';

final source = await assetOrNetworkLoader('encyclopedia.bundle.json');
final BiblePediaDataset dataset = const BiblePediaBundleCodec()
    .decodeString(source);
final john3 = dataset.entriesForChapter(
  book: BibleBookEnum.john,
  chapter: 3,
);
print(john3.coverage); // CoverageStatus.covered
final genesis1 = dataset.entriesForChapter(
  book: BibleBookEnum.genesis,
  chapter: 1,
);
print(genesis1.coverage); // CoverageStatus.notCovered
```

For a standalone, trusted bundle, `assetOrNetworkLoader` may return decoded
text. A packaged or downloaded artifact should instead load both files as raw
bytes and use the single artifact entry point:

```dart
final artifact = const BiblePediaArtifactCodec().decode(
  manifestBytes: manifestBytes,
  bundleBytes: bundleBytes,
  resourceRoot: BiblePediaResourceRoot.parse(resourceRoot),
);
```

This applies strict UTF-8 and manifest-schema validation, verifies the bundle
length and SHA-256 digest, decodes its dataset, and checks manifest/dataset
metadata in one operation. `decodeAsync` additionally accepts a
`BiblePediaArtifactDecodeDelegate` so Flutter `compute` or a VM isolate can
move decode and eager index construction off the UI isolate without a
`dart:isolate` dependency in the core package. `BiblePediaBundleCodec` owns
lower-level consolidated JSON encoding and decoding. Bundle
convenience serializers remain as deprecated migration shims. Repository and
runtime loaders expose `EncyclopediaLoadException` subtypes so
callers can distinguish unsupported schemas, invalid content, and retryable
repository I/O failures. Consumer-facing failures expose a stable
`BiblePediaErrorCode`; UI and telemetry should branch on that value rather
than parsing diagnostic messages. A legacy manifest-only repository has no
authored release metadata, so its dataset reports language `und` and content
version `legacy-unspecified` instead of impersonating a real release.

`BiblePediaResourceRoot` is a logical URI root rather than a Flutter or file
system type. A Flutter asset loader can map an `asset:/...` URI to its
`AssetBundle`; a downloader can instead provide an HTTPS or file root. Every
local resource is normalized, confined to that root, and declared by
`BiblePediaManifest` before it can be resolved.

Platform transports implement `BiblePediaResourceByteLoader`; the artifact's
`loadVerifiedBytes`/`loadVerifiedImageBytes` methods then apply the shared
boundary before bytes reach an image decoder. Local resources require manifest
length and SHA-256 integrity, HTTPS resources reject embedded credentials,
data URIs are decoded with pre/post size limits, and callers can select a MIME
allow-list and maximum payload size through `BiblePediaResourcePolicy`.
`BiblePediaMemoryVerifiedByteCache` is an optional LRU cache that stores only
successfully verified copies. The cache and transport stay replaceable so the
same model works with Flutter assets, downloaded files, HTTPS, or a custom
store without depending on `dart:io`.

Dataset construction eagerly compiles Markdown and the search index. Passage
lookups use a book-keyed citation index, while relationships use direct
adjacency maps; `test/scalability_test.dart` exercises decode, both indexes,
and search with 10,000 synthetic entries. Search still evaluates and orders
the complete filtered match set so facets remain exact. For substantially
larger downloadable datasets, use the `decodeAsync` isolate delegate and
measure that workload before introducing a different paging/index strategy.

## Markdown and media contract

`descriptionMarkdown` uses a deliberately small, renderer-neutral dialect:

- paragraphs, line breaks, ATX headings, block quotes, and ordered or unordered
  lists;
- emphasis, strong emphasis, strikethrough, inline code, and fenced code;
- inline/reference links and images; image alt text is visible prose;
- canonical entry links spelled exactly as `entry://<canonical-entry-id>`;
- simple inline HTML; tags are tolerated but carry no plain-text meaning of
  their own. Angle-bracket HTTP(S) and `entry://` autolinks are treated as
  destinations rather than searchable prose.

The package does not include Flutter widgets. It exposes an immutable,
platform-neutral document tree so applications render the same syntax used by
search, snippets, and accessibility text:

```dart
final document = entry.document; // compiled once when the entry is loaded
final plainText = document.plainText;

for (final block in document.blocks) {
  // Match MarkdownHeading, MarkdownParagraph, MarkdownList,
  // MarkdownBlockQuote, MarkdownCodeBlock, and MarkdownThematicBreak.
}

for (final link in document.links) {
  print(link.destination);
  print(link.sourceSpan?.startLine); // exact authoring diagnostics when known
  switch (link.safeTarget) {
    case SafeEntryLinkTarget target:
      print(target.entryUri.resolve(dataset));
    case SafeHttpsLinkTarget target:
      print(target.uri); // platform code chooses how to launch it
    case null:
      print(link.safeTargetResult.rejection); // stable rejection reason
  }
}
```

Formatting punctuation, link/image destinations, reference definitions, and
HTML tags are excluded from canonical plain text. Backslash-escaped punctuation
and punctuation inside inline or fenced code remain literal visible text.
`SafeLinkTarget.classify` is the shared navigation boundary: it accepts exact
canonical `entry://` links and credential-free HTTPS links, and returns a
typed rejection for insecure, malformed, or unsupported destinations.
`PediaEntryUri` rejects encoded separators, queries, fragments, traversal, and
non-canonical IDs; history values that may be legacy IDs should instead use
`dataset.resolveEntry(storedId)`. Link and image source spans are half-open
UTF-16 ranges with one-based line/column locations, so lint and authoring tools
can report or rewrite the original source without reparsing it.

Image sources use the same validation in the importer and runtime model. A UI
can dispatch without inspecting string prefixes:

```dart
switch (image.imageSource) {
  case LocalImageSource source:
    print(source.portablePath); // resolve against the producer-defined base
  case RemoteImageSource source:
    print(source.uri);          // http or https
  case DataImageSource source:
    print(source.mimeType);     // image/* data URI
}
```

`EncyclopediaImage` also carries optional caption, credit, license, MIME type,
aspect ratio, and SHA-256 metadata. Applications remain responsible for their
own network policy, rendering sanitization, cache, and attribution display.
`MarkdownImage.imageSource` applies the same typed-source validation to images
extracted from description documents. Content lint checks parsed links and
images (rather than regex approximations), and local Markdown images must also
be declared by the entry and loaded artifact manifest.

## JSON contract

Each page has schema version 1. References retain the notebook spelling in
`sourceText` and also store the package-native structured `Passage`, so loading
does not need to parse the text again. `passage` is authoritative; `sourceText`
is retained for display and source auditing.

Chapter lookup understands whole-book passages, chapter spans, individual
verses, verse ranges (including cross-chapter and cross-book ranges), and
passage sequences. Entry results are deduplicated and retain all citations
that explain why the entry belongs to the requested chapter.

```json
{
  "schemaVersion": 1,
  "id": "person/abraham",
  "legacyIds": [],
  "title": "Abraham",
  "type": "person",
  "categoryId": "person",
  "descriptionMarkdown": "Abraham was son of [Terah](entry://person/terah).",
  "aliases": ["Abram"],
  "images": [
    {
      "source": "images/person/abraham.webp",
      "altText": "Abraham beneath a night sky",
      "caption": "The promise to Abraham",
      "credit": "Example Archive",
      "license": "CC-BY-4.0",
      "mimeType": "image/webp",
      "aspectRatio": 1.5,
      "sha256": "0000000000000000000000000000000000000000000000000000000000000000"
    }
  ],
  "bibleReferences": [
    {
      "sourceText": "Matthew 1:1",
      "role": "mention",
      "passage": {
        "type": "verses",
        "selections": [
          {"type": "verse", "book": "mt", "chapter": 1, "verse": 1}
        ]
      }
    }
  ],
  "relatedEntries": [
    {
      "target": "Terah",
      "label": "Father: Terah",
      "entryId": "person/terah",
      "kind": "parent"
    }
  ],
  "tags": [],
  "sourcePath": "Persons/Abraham.md"
}
```

At bundle level, `relationshipKinds` localizes both directions and may declare
an inverse semantic kind:

```json
{
  "relationshipKinds": [
    {
      "id": "parent",
      "outgoingLabel": "Parent",
      "incomingLabel": "Child",
      "inverseKindId": "child"
    },
    {
      "id": "child",
      "outgoingLabel": "Child",
      "incomingLabel": "Parent",
      "inverseKindId": "parent"
    }
  ]
}
```

## Obsidian mapping

- English folder names map to `person`, `location`, `event`, or `concept`.
  Notes in localized folders must declare `categoryId`; when a categories file
  is supplied, its descriptor determines the note's `EntryType`.
- YAML `id` is the immutable canonical ID. Once published, title, filename,
  and folder changes must not change it. Old IDs belong in `legacyIds`, and
  `categoryId` selects a stable content-defined category.
- Canonical IDs use the lowercase URL-safe grammar shown above. `legacyIds`
  deliberately accepts broader historical lookup keys (for example
  `Person_Paul`) so pre-grammar deep links can still redirect during migration.
- Invalid or unterminated YAML frontmatter always fails before generated output
  is replaced, preventing a damaged ID declaration from silently falling back
  to a title-derived identity.
- The Markdown filename is the title unless YAML supplies `title`.
- Lines beginning with `aka ` become aliases and are removed from the
  description.
- Content before `Mentioned in:` becomes `descriptionMarkdown`.
- Each nonblank line after `Mentioned in:` is parsed as a `Passage`.
- Resolved `[[wiki links]]` become links such as
  `[Isaac](entry://person/isaac)` and structured `EntryLink` objects.
- YAML `relationships` accepts target strings or objects with exactly one of
  `target` (title/filename lookup) or `entryId` (canonical or legacy-ID
  lookup), plus optional `label` and `kind`. Resolved legacy IDs are exported
  as canonical IDs, for example
  `{entryId: Person_Terah, label: Father, kind: parent}`.
- `![[image.png|Alt text]]`, `![Alt](image.png)`, and YAML `image`/`images`
  values become `EncyclopediaImage` objects. Local files are copied beneath
  `data/images/`; HTTP(S) URLs stay remote. Image values may also be objects
  with `source`, `altText`, and optional `caption`, `credit`, `license`,
  `mimeType`, `aspectRatio`, and `sha256` metadata. `data:image/*` sources stay
  inline and their MIME type and SHA-256 digest are validated; local-image
  digests are computed from the source bytes, while HTTP(S) hashes remain
  declarative metadata for the consuming application's fetch policy. Different
  local path spellings that resolve to the same vault file share one exported
  image, and every Markdown occurrence is rewritten to that shared path.
- YAML `aliases`, `tags`, `description`, and `references` are also supported.
  `keyPassages` marks curated citations as `CitationRole.keyPassage`; ordinary
  references default to `CitationRole.mention`. `citations`, `references`, and
  `keyPassages` may mix legacy strings with `{passage, role}` objects; supported
  roles are `keyPassage` (or `key`), `mention`, `definition`, and `background`.

The reference package performs broad structural validation, not
translation-specific canon or verse-existence validation. Its current source
license is AGPL-3.0, which should be considered before distributing an
application that depends on it.

The checked-in bundle explicitly declares Matthew, Mark, Luke, and John as
covered. Consumers should use the consistent `coverage` property on chapter,
passage, and verse result wrappers; citation presence is never used to infer
coverage.

## License

Bible Pedia Dart is licensed under the GNU Affero General Public License,
version 3 only (`AGPL-3.0-only`). See [LICENSE](LICENSE).

## Development

```powershell
dart pub get
dart format --output=none --set-exit-if-changed .
dart analyze --fatal-infos
dart test
dart run bible_pedia_dart lint --data data --minimum-entries 300
dart run bible_pedia_dart export --data data --output runtime/1.0.0
dart run bible_pedia_dart verify --runtime runtime/1.0.0
dart pub publish --dry-run
```

GitHub Actions runs these checks on the minimum supported Dart SDK and the
current stable SDK. Before publishing, update the versions in `pubspec.yaml`
and the CLI together, update `CHANGELOG.md`, run the checks above from a clean
worktree, and tag that commit with the matching version (for example,
`v0.1.0`). The CLI tests enforce that its reported version matches the package.
The first release must be published manually; pub.dev automated publishing can
be enabled for later tag releases after the package and publisher authorization
exist.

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
- A single, platform-neutral runtime bundle for Flutter, web, desktop, and
  server consumers, while retaining one JSON file per page.
- An Obsidian importer that understands `aka` lines, `Mentioned in:`, wiki
  links, Markdown images, Obsidian image embeds, and useful YAML frontmatter.
- A manifest-backed repository with schema, duplicate-ID, metadata, and path
  traversal validation.
- Stable validated IDs, legacy redirects, and data-defined categories.
- Cached ranked plain-text search, passage/verse queries, citation roles,
  backlinks/count-ready metadata, and typed load failures.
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

- `--no-copy-images` keeps local image paths instead of copying files.
- `--language en` restricts reference parsing to English (`he`, `es`, and the
  other package-supported codes also work).
- `--content-language en` records the encyclopedia prose language independently
  of the language used to parse references. It defaults to `und` (undetermined).
- `--content-version 1.0.0` records a caller-controlled content revision in the
  runtime bundle.
- `--coverage-file coverage.json` accepts book defaults and chapter-specific
  editorial overrides. Repeatable `--covered-book` and
  `--partially-covered-book` switches are convenient for whole books.
- `--source-revision` and `--generator-revision` make builds traceable.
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
being filled with invented content. The remaining source-data warnings include:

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

Load the complete generated encyclopedia:

```dart
import 'package:bible_pedia_dart/bible_pedia_io.dart';
import 'package:bible_io_references/bible_io_references.dart';

Future<void> main() async {
  final encyclopedia = await JsonEncyclopediaRepository('data').load();
  final abraham = encyclopedia['person/abraham']!;

  print(abraham.descriptionMarkdown);
  for (final citation in abraham.bibleReferences) {
    print(citation.sourceText);       // Matthew 1:1
    print(citation.passage.toJson()); // bible_io_references Passage JSON
  }

  final matches = encyclopedia.search('covenant');
  print(matches.map((entry) => entry.title));

  final ranked = encyclopedia.searchHits(
    EncyclopediaQuery(
      text: 'city of david',
      types: const {EntryType.location},
      categories: const {'location'},
      tags: const {'gospel'},
      limit: 10,
    ),
  );
  for (final hit in ranked) {
    print('${hit.score}: ${hit.entry.title} — ${hit.snippet}');
  }

  final john3 = encyclopedia.entriesForChapter(
    book: BibleBookEnum.john,
    chapter: 3,
  );
  for (final match in john3) {
    print(match.entry.title);
    print(match.matchingCitations.map((citation) => citation.sourceText));
  }

  final passage = Passage.parse('John 3:16-18; Acts 1');
  print(passage.books);
  print(passage.firstReference);
  print(passage.anchorWithin(BibleBookEnum.acts));
  final passageMatches = encyclopedia.entriesForPassage(passage);
  final verseMatches = encyclopedia.entriesForVerse(
    book: BibleBookEnum.john,
    chapter: 3,
    verse: 16,
  );
  print('${passageMatches.length} passage matches');
  print('${verseMatches.length} verse matches');
}
```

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
final bundle = BibleEncyclopediaBundle.fromJsonString(source);
final encyclopedia = bundle.encyclopedia;
final john3 = bundle.chapterEntries(book: BibleBookEnum.john, chapter: 3);
print(john3.coverageStatus); // CoverageStatus.covered
final genesis1 = bundle.chapterEntries(book: BibleBookEnum.genesis, chapter: 1);
print(genesis1.coverageStatus); // CoverageStatus.notCovered
```

In Flutter, `assetOrNetworkLoader` can simply be
`rootBundle.loadString('assets/bible_pedia/encyclopedia.bundle.json')`.
Bundle and repository loaders expose `EncyclopediaLoadException` subtypes so
callers can distinguish unsupported schemas, invalid content, and retryable
repository I/O failures.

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
  "images": [],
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
    {"target": "Terah", "label": "Terah", "entryId": "person/terah"}
  ],
  "tags": [],
  "sourcePath": "Persons/Abraham.md"
}
```

## Obsidian mapping

- Folder names map to `person`, `location`, `event`, or `concept`.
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
- `![[image.png|Alt text]]`, `![Alt](image.png)`, and YAML `image`/`images`
  values become `EncyclopediaImage` objects. Local files are copied beneath
  `data/images/`; HTTP(S) URLs stay remote.
- YAML `aliases`, `tags`, `description`, and `references` are also supported.
  `keyPassages` marks curated citations as `CitationRole.keyPassage`; ordinary
  references default to `CitationRole.mention`.

The reference package performs broad structural validation, not
translation-specific canon or verse-existence validation. Its current source
license is AGPL-3.0, which should be considered before distributing an
application that depends on it.

The checked-in bundle explicitly declares Matthew, Mark, Luke, and John as
covered. Consumers should use `ChapterEntryResults.coverageStatus`; citation
presence is never used to infer coverage.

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

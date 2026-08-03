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
  current Bible chapter.
- A single, platform-neutral runtime bundle for Flutter, web, desktop, and
  server consumers, while retaining one JSON file per page.
- An Obsidian importer that understands `aka` lines, `Mentioned in:`, wiki
  links, Markdown images, Obsidian image embeds, and useful YAML frontmatter.
- A manifest-backed repository with schema, duplicate-ID, metadata, and path
  traversal validation.
- Search and category filtering through `BibleEncyclopedia`.

## Import the notebook

Install dependencies and run the importer from this directory:

```powershell
dart pub get
dart run bible_pedia_dart import `
  --vault "C:\Users\MotyF\OneDrive\Obsidian-Notes\BibleFaceBook" `
  --output data `
  --content-language en `
  --content-version 1.0.0
```

Useful switches:

- `--no-copy-images` keeps local image paths instead of copying files.
- `--language en` restricts reference parsing to English (`he`, `es`, and the
  other package-supported codes also work).
- `--content-language en` records the encyclopedia prose language independently
  of the language used to parse references. It defaults to `und` (undetermined).
- `--content-version 1.0.0` records a caller-controlled content revision in the
  runtime bundle.
- `--strict` returns a failing exit code when the import has warnings.
- `--verbose` prints every warning.
- `--no-pretty` emits compact JSON.

The checked-in initial import contains 328 entries and 3,688 unique Bible
references. The vault currently has no image files, so all generated image
lists are empty. Of those entries, 169 currently have descriptions and 322
have one or more Bible references; empty fields remain explicit rather than
being filled with invented content. The importer reported four useful
source-data warnings:

- two empty notes (`Esau` and `Ishmael`);
- one duplicate reference in `Sin(ner)`;
- one unresolved `[[Miriam]]` link in `Moses`.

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
non-empty directory that it does not recognize as generated Bible Pedia data.

`encyclopedia.bundle.json` contains the same entries in one file, along with
its schema version, content language, and content version. It is the preferred
asset for Flutter and web applications because it avoids hundreds of separate
asset reads.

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

  final john3 = encyclopedia.entriesForChapter(
    book: BibleBookEnum.john,
    chapter: 3,
  );
  for (final match in john3) {
    print(match.entry.title);
    print(match.matchingCitations.map((citation) => citation.sourceText));
  }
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
```

In Flutter, `assetOrNetworkLoader` can simply be
`rootBundle.loadString('assets/bible_pedia/encyclopedia.bundle.json')`.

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
  "title": "Abraham",
  "type": "person",
  "descriptionMarkdown": "Abraham was son of [Terah](entry://person/terah).",
  "aliases": ["Abram"],
  "images": [],
  "bibleReferences": [
    {
      "sourceText": "Matthew 1:1",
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

The reference package performs broad structural validation, not
translation-specific canon or verse-existence validation. Its current source
license is AGPL-3.0, which should be considered before distributing an
application that depends on it.

The checked-in notebook references currently cover Matthew, Mark, Luke, and
John. Consumers should present a normal empty state for chapters outside that
content coverage.

## License

Bible Pedia Dart is licensed under the GNU Affero General Public License,
version 3 only (`AGPL-3.0-only`). See [LICENSE](LICENSE).

## Development

```powershell
dart format .
dart analyze
dart test
```

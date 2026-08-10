## Unreleased

- Add validated immutable entry/category IDs, legacy-ID redirects, explicit
  importer frontmatter, strict release imports, deterministic canonical
  ordering, and collision failures.
- Add editorial coverage, dataset provenance, rights, data-driven category
  descriptors, and citation roles to the backward-compatible bundle contract.
- Add ranked cached plain-text search, structured queries, passage/verse
  matching, traversal helpers, backlinks/graph neighbors, counts, and typed
  retryability-aware errors.
- Add cross-platform runtime export/verification with copied images and a
  SHA-256 manifest, source/bundle consistency validation, plus a
  release-blocking content linter.
- Add repository metadata, minimum/stable SDK CI, pub.dev dry-run validation,
  and reproducible Git-SHA consumer guidance.
- Add a unified `BiblePediaDataset`/`BiblePediaSource` API, canonical versus
  legacy ID resolution, typed relationship edges, UI-grade paged/faceted
  Unicode search, and shared chapter/passage filters.
- Complete authoring for localized categories, structured citation roles,
  release provenance, rich image metadata, canonical Markdown plain text,
  safe `entry://` links, and typed local/remote/data image sources.
- Simplify the pre-1.0 aggregate surface to canonical dataset operations with
  deprecated aliases in extensions, make `BibleEncyclopedia` explicitly
  legacy, and move consolidated JSON serialization into
  `BiblePediaBundleCodec`.
- Return explicit editorial coverage with passage and verse results, model
  loaded datasets as `BiblePediaArtifact` values with manifests and safe
  resource roots, and add localized directional relationship-kind descriptors.
- Add a package-owned parsed Markdown block/inline document tree and link/image
  extraction API so platform renderers share the same parser as canonical
  plain text and search.
- Fix local image discovery for percent-encoded extensions and trailing
  whitespace, including query and fragment suffixes in authored links.
- Bind integrity-checked search cursors to dataset identity, normalized query
  constraints, and ordering; add query/filter `copyWith` APIs and an immutable
  `DatasetIdentity` release value.
- Add a single strict `BiblePediaArtifactCodec` loading boundary with an
  isolate-delegate hook, plus platform-neutral verified resource loading,
  MIME/HTTPS/size policies, manifest hashing, and optional verified-byte
  caching.
- Compile each entry's Markdown document once for search, lint, media
  discovery, authoring rewrites, and UI rendering; add exact link/image source
  spans and a shared typed safe-link policy for canonical entry and HTTPS
  destinations.
- Unify chapter/passage matches as `EntryReferenceMatch`, standardize result
  wrappers on `coverage`, add singular localized category labels, and expose
  stable `BiblePediaErrorCode` values on consumer-facing failures.
- Replace repeated passage and relationship scans with book-keyed citation and
  direct adjacency indexes, and add a synthetic 10,000-entry decode/query
  performance regression.

## 0.1.0

- Add immutable encyclopedia models and manifest-based JSON loading.
- Add chapter-aware entry matching with the citations responsible for each
  match.
- Add a platform-neutral, metadata-bearing consolidated JSON bundle.
- Add an Obsidian vault importer with Bible-reference parsing and image copying.
- Generate the runtime bundle atomically alongside per-entry JSON and expose
  content-language and content-version CLI options.
- Add import and inspect CLI commands.

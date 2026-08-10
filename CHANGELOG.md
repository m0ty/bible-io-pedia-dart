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

## 0.1.0

- Add immutable encyclopedia models and manifest-based JSON loading.
- Add chapter-aware entry matching with the citations responsible for each
  match.
- Add a platform-neutral, metadata-bearing consolidated JSON bundle.
- Add an Obsidian vault importer with Bible-reference parsing and image copying.
- Generate the runtime bundle atomically alongside per-entry JSON and expose
  content-language and content-version CLI options.
- Add import and inspect CLI commands.

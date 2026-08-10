import 'dart:math' as math;

import 'dataset_identity.dart';
import 'encyclopedia_entry.dart';
import 'encyclopedia_query.dart';
import 'entry_type.dart';
import 'passage_traversal.dart';
import 'search_hit.dart';
import 'search_normalization.dart';
import 'search_result.dart';

/// Internal, immutable search index built once per encyclopedia instance.
final class EncyclopediaSearchIndex {
  factory EncyclopediaSearchIndex(
    Iterable<EncyclopediaEntry> entries, {
    required DatasetIdentity identity,
  }) {
    final copiedEntries = List<EncyclopediaEntry>.of(entries);
    final typeCounts = <EntryType, int>{
      for (final type in EntryType.values) type: 0,
    };
    final categoryCounts = <String, int>{};
    final tagCounts = <String, int>{};
    for (final entry in copiedEntries) {
      typeCounts.update(entry.type, (count) => count + 1);
      categoryCounts.update(
        entry.categoryId,
        (count) => count + 1,
        ifAbsent: () => 1,
      );
      for (final tag in entry.tags.map(normalizeFacetText).toSet()) {
        tagCounts.update(tag, (count) => count + 1, ifAbsent: () => 1);
      }
    }
    return EncyclopediaSearchIndex._(
      List<_SearchDocument>.unmodifiable(
        copiedEntries.indexed.map(
          (indexed) => _SearchDocument(indexed.$1, indexed.$2),
        ),
      ),
      Map<EntryType, int>.unmodifiable(typeCounts),
      Map<String, int>.unmodifiable(categoryCounts),
      Map<String, int>.unmodifiable(tagCounts),
      identity,
    );
  }

  const EncyclopediaSearchIndex._(
    this._documents,
    this.typeCounts,
    this.categoryCounts,
    this.tagCounts,
    this.identity,
  );

  final List<_SearchDocument> _documents;

  /// Cached number of entries for every broad type, including zero counts.
  final Map<EntryType, int> typeCounts;

  /// Cached number of entries for each stable category ID that occurs.
  final Map<String, int> categoryCounts;

  /// Cached number of entries for each canonical lowercase tag that occurs.
  final Map<String, int> tagCounts;

  /// Content identity used to validate and create continuation cursors.
  final DatasetIdentity identity;

  /// Backward-compatible hit-only view of [searchResult].
  List<SearchHit> search(EncyclopediaQuery query) => searchResult(query).hits;

  SearchResult searchResult(EncyclopediaQuery query) {
    final normalizedText = normalizeSearchText(query.text);
    final matches = <({SearchHit hit, _SearchDocument document})>[];

    for (final document in _documents) {
      if (!query.filter.matches(document.entry)) continue;
      final bibleReference = query.bibleReference;
      if (bibleReference != null &&
          !document.entry.bibleReferences.any(
            (citation) => citation.overlapsPassage(bibleReference),
          )) {
        continue;
      }

      final match = normalizedText.isEmpty
          ? document.filterOnlyMatch()
          : document.match(normalizedText);
      if (match == null) continue;
      matches.add((hit: match, document: document));
    }

    _sortMatches(matches, query.sort, hasText: normalizedText.isNotEmpty);
    final facets = _buildFacets(matches);
    final totalCount = matches.length;
    final start = query.resolveOffset(identity);
    final limit = query.limit;
    final end = start >= totalCount
        ? start
        : math.min(totalCount, limit == null ? totalCount : start + limit);
    final selected = start >= totalCount
        ? const <({SearchHit hit, _SearchDocument document})>[]
        : matches.sublist(start, end);

    return SearchResult(
      hits: selected.map((value) => value.hit),
      totalCount: totalCount,
      facets: facets,
      offset: start,
      sort: query.sort,
      nextCursor: end < totalCount
          ? encodeSearchCursor(end, identity: identity, query: query)
          : null,
    );
  }
}

void _sortMatches(
  List<({SearchHit hit, _SearchDocument document})> matches,
  SearchSort sort, {
  required bool hasText,
}) {
  matches.sort((left, right) {
    final comparison = switch (sort) {
      SearchSort.relevance when hasText => right.hit.score.compareTo(
        left.hit.score,
      ),
      SearchSort.relevance || SearchSort.sourceOrder => 0,
      SearchSort.titleAscending => left.document.normalizedTitle.compareTo(
        right.document.normalizedTitle,
      ),
      SearchSort.titleDescending => right.document.normalizedTitle.compareTo(
        left.document.normalizedTitle,
      ),
    };
    return comparison != 0
        ? comparison
        : left.document.sourceIndex.compareTo(right.document.sourceIndex);
  });
}

SearchFacets _buildFacets(
  Iterable<({SearchHit hit, _SearchDocument document})> matches,
) {
  final types = <EntryType, int>{for (final type in EntryType.values) type: 0};
  final categories = <String, int>{};
  final tags = <String, int>{};
  for (final match in matches) {
    final entry = match.document.entry;
    types.update(entry.type, (count) => count + 1);
    categories.update(
      entry.categoryId,
      (count) => count + 1,
      ifAbsent: () => 1,
    );
    for (final tag in entry.tags.map(normalizeFacetText).toSet()) {
      tags.update(tag, (count) => count + 1, ifAbsent: () => 1);
    }
  }
  return SearchFacets(types: types, categories: categories, tags: tags);
}

final class _SearchDocument {
  factory _SearchDocument(int sourceIndex, EncyclopediaEntry entry) {
    final description = entry.document.plainText;
    final title = _SearchField(SearchMatchedField.title, entry.title);
    final aliases = [
      for (final alias in entry.aliases)
        _SearchField(SearchMatchedField.alias, alias),
    ];
    final tags = [
      for (final tag in entry.tags) _SearchField(SearchMatchedField.tag, tag),
    ];
    final ids = [
      _SearchField(SearchMatchedField.id, entry.id),
      for (final id in entry.legacyIds) _SearchField(SearchMatchedField.id, id),
    ];
    final descriptionField = _SearchField(
      SearchMatchedField.description,
      description,
      excerpt: true,
    );
    return _SearchDocument._(
      sourceIndex,
      entry,
      title,
      aliases,
      tags,
      ids,
      descriptionField,
      [title, ...aliases, ...tags, ...ids, descriptionField],
    );
  }

  const _SearchDocument._(
    this.sourceIndex,
    this.entry,
    this.title,
    this.aliases,
    this.tags,
    this.ids,
    this.description,
    this.fields,
  );

  final int sourceIndex;
  final EncyclopediaEntry entry;
  final _SearchField title;
  final List<_SearchField> aliases;
  final List<_SearchField> tags;
  final List<_SearchField> ids;
  final _SearchField description;
  final List<_SearchField> fields;

  String get normalizedTitle => title.normalized.value;

  SearchHit filterOnlyMatch() {
    final snippet = description.source.isEmpty
        ? entry.title
        : description.buildSnippet(const []).text;
    return SearchHit(
      entry: entry,
      score: 0,
      matchedField: null,
      snippet: snippet,
    );
  }

  SearchHit? match(String needle) {
    final phrase = _phraseMatch(needle);
    final tokens = needle
        .split(' ')
        .where((token) => token.isNotEmpty)
        .toList();
    final tokenMatch = tokens.length < 2 ? null : _multiTokenMatch(tokens);
    final selected = switch ((phrase, tokenMatch)) {
      (null, null) => null,
      (final _SearchMatch phrase, null) => phrase,
      (null, final _SearchMatch tokenMatch) => tokenMatch,
      (final _SearchMatch phrase, final _SearchMatch tokenMatch) =>
        phrase.score >= tokenMatch.score ? phrase : tokenMatch,
    };
    return selected == null ? null : _toHit(selected);
  }

  _SearchMatch? _multiTokenMatch(List<String> tokens) {
    final occurrencesByField = <_SearchField, List<_FieldOccurrence>>{};
    var bestTokenScore = 0.0;
    for (final token in tokens) {
      _FieldOccurrence? best;
      for (final field in fields) {
        final index = field.normalized.value.indexOf(token);
        if (index < 0) continue;
        final occurrence = _FieldOccurrence(
          field: field,
          start: index,
          end: index + token.length,
          score: _tokenScore(field, token, index),
        );
        occurrencesByField.putIfAbsent(field, () => []).add(occurrence);
        if (best == null || occurrence.score > best.score) best = occurrence;
      }
      if (best == null) return null;
      bestTokenScore += best.score;
    }

    final representative = occurrencesByField.entries.reduce((left, right) {
      if (left.value.length != right.value.length) {
        return left.value.length > right.value.length ? left : right;
      }
      return _fieldWeight(left.key) >= _fieldWeight(right.key) ? left : right;
    });
    return _SearchMatch(
      field: representative.key,
      score: bestTokenScore / tokens.length - 25,
      ranges: [
        for (final occurrence in representative.value)
          (start: occurrence.start, end: occurrence.end),
      ],
    );
  }

  _SearchMatch? _phraseMatch(String needle) {
    _SearchMatch? find(_SearchField field, double score) {
      final index = field.normalized.value.indexOf(needle);
      return index < 0
          ? null
          : _SearchMatch(
              field: field,
              score: score,
              ranges: [(start: index, end: index + needle.length)],
            );
    }

    if (title.normalized.value == needle) return find(title, 1000);
    for (final alias in aliases) {
      if (alias.normalized.value == needle) return find(alias, 950);
    }
    if (title.normalized.value.startsWith(needle)) return find(title, 900);
    for (final alias in aliases) {
      if (alias.normalized.value.startsWith(needle)) return find(alias, 850);
    }
    if (title.normalized.value.contains(needle)) return find(title, 800);
    for (final alias in aliases) {
      if (alias.normalized.value.contains(needle)) return find(alias, 750);
    }
    for (final tag in tags) {
      if (tag.normalized.value == needle) return find(tag, 700);
    }
    for (final tag in tags) {
      if (tag.normalized.value.contains(needle)) return find(tag, 650);
    }
    for (final id in ids) {
      if (id.normalized.value.contains(needle)) return find(id, 500);
    }
    if (description.normalized.value.contains(needle)) {
      return find(description, 300);
    }
    return null;
  }

  SearchHit _toHit(_SearchMatch match) {
    final sourceRanges = [
      for (final range in match.ranges)
        match.field.normalized.sourceRange(range.start, range.end),
    ];
    final snippet = match.field.buildSnippet(sourceRanges);
    return SearchHit.highlighted(
      entry: entry,
      score: match.score,
      matchedField: match.field.kind,
      snippet: snippet.text,
      highlightRanges: snippet.ranges,
    );
  }
}

double _tokenScore(_SearchField field, String token, int index) {
  final value = field.normalized.value;
  final quality = value == token ? 20 : (index == 0 ? 10 : 0);
  return _fieldWeight(field) + quality;
}

double _fieldWeight(_SearchField field) => switch (field.kind) {
  SearchMatchedField.title => 800,
  SearchMatchedField.alias => 750,
  SearchMatchedField.tag => 650,
  SearchMatchedField.id => 500,
  SearchMatchedField.description => 300,
};

final class _SearchField {
  _SearchField(this.kind, this.source, {this.excerpt = false})
    : normalized = NormalizedSearchText(source);

  final SearchMatchedField kind;
  final String source;
  final bool excerpt;
  final NormalizedSearchText normalized;

  ({String text, List<SearchHighlightRange> ranges}) buildSnippet(
    Iterable<({int start, int end})> sourceRanges,
  ) {
    final ranges = _mergeRanges(sourceRanges);
    if (!excerpt || source.length <= _maximumSnippetLength) {
      return (
        text: source,
        ranges: [
          for (final range in ranges)
            SearchHighlightRange(start: range.start, end: range.end),
        ],
      );
    }

    final focus = ranges.isEmpty ? 0 : ranges.first.start;
    var start = math.max(0, focus - _maximumSnippetLength ~/ 2);
    var end = math.min(source.length, start + _maximumSnippetLength);
    if (end - start < _maximumSnippetLength) {
      start = math.max(0, end - _maximumSnippetLength);
    }
    start = _safeUtf16Start(source, start);
    end = _safeUtf16End(source, end);
    while (start < end && _isWhitespaceCodeUnit(source.codeUnitAt(start))) {
      start++;
    }
    while (end > start && _isWhitespaceCodeUnit(source.codeUnitAt(end - 1))) {
      end--;
    }

    final hasPrefix = start > 0;
    final hasSuffix = end < source.length;
    final prefixLength = hasPrefix ? 1 : 0;
    final text =
        '${hasPrefix ? '…' : ''}${source.substring(start, end)}'
        '${hasSuffix ? '…' : ''}';
    final visibleRanges = <SearchHighlightRange>[];
    for (final range in ranges) {
      final clippedStart = math.max(start, range.start);
      final clippedEnd = math.min(end, range.end);
      if (clippedStart >= clippedEnd) continue;
      visibleRanges.add(
        SearchHighlightRange(
          start: prefixLength + clippedStart - start,
          end: prefixLength + clippedEnd - start,
        ),
      );
    }
    return (text: text, ranges: visibleRanges);
  }
}

const _maximumSnippetLength = 140;

int _safeUtf16Start(String source, int offset) {
  if (offset <= 0 || offset >= source.length) return offset;
  return _isLowSurrogate(source.codeUnitAt(offset)) ? offset - 1 : offset;
}

int _safeUtf16End(String source, int offset) {
  if (offset <= 0 || offset >= source.length) return offset;
  return _isLowSurrogate(source.codeUnitAt(offset)) ? offset + 1 : offset;
}

bool _isLowSurrogate(int value) => value >= 0xdc00 && value <= 0xdfff;

bool _isWhitespaceCodeUnit(int value) =>
    String.fromCharCode(value).trim().isEmpty;

List<({int start, int end})> _mergeRanges(
  Iterable<({int start, int end})> values,
) {
  final sorted = List<({int start, int end})>.of(values)
    ..sort((left, right) => left.start.compareTo(right.start));
  if (sorted.isEmpty) return const [];
  final result = <({int start, int end})>[];
  var current = sorted.first;
  for (final next in sorted.skip(1)) {
    if (next.start <= current.end) {
      current = (start: current.start, end: math.max(current.end, next.end));
    } else {
      result.add(current);
      current = next;
    }
  }
  result.add(current);
  return result;
}

final class _FieldOccurrence {
  const _FieldOccurrence({
    required this.field,
    required this.start,
    required this.end,
    required this.score,
  });

  final _SearchField field;
  final int start;
  final int end;
  final double score;
}

final class _SearchMatch {
  const _SearchMatch({
    required this.field,
    required this.score,
    required this.ranges,
  });

  final _SearchField field;
  final double score;
  final List<({int start, int end})> ranges;
}

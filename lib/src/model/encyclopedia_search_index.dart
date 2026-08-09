import 'encyclopedia_entry.dart';
import 'encyclopedia_query.dart';
import 'entry_type.dart';
import 'search_hit.dart';

/// Internal, immutable search index built once per encyclopedia instance.
final class EncyclopediaSearchIndex {
  factory EncyclopediaSearchIndex(Iterable<EncyclopediaEntry> entries) {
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
      for (final tag
          in entry.tags.map((tag) => tag.trim().toLowerCase()).toSet()) {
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
    );
  }

  const EncyclopediaSearchIndex._(
    this._documents,
    this.typeCounts,
    this.categoryCounts,
    this.tagCounts,
  );

  final List<_SearchDocument> _documents;

  /// Cached number of entries for every broad type, including zero counts.
  final Map<EntryType, int> typeCounts;

  /// Cached number of entries for each stable category ID that occurs.
  final Map<String, int> categoryCounts;

  /// Cached number of entries for each normalized tag that occurs.
  final Map<String, int> tagCounts;

  List<SearchHit> search(EncyclopediaQuery query) {
    final normalizedText = query.text.toLowerCase();
    final hits = <({SearchHit hit, int sourceIndex})>[];

    for (final document in _documents) {
      if (query.types.isNotEmpty &&
          !query.types.contains(document.entry.type)) {
        continue;
      }
      if (query.categories.isNotEmpty &&
          !query.categories.contains(document.entry.categoryId)) {
        continue;
      }
      if (query.tags.isNotEmpty &&
          !document.normalizedTags.any(query.tags.contains)) {
        continue;
      }

      final match = normalizedText.isEmpty
          ? _SearchMatch(
              score: 0,
              field: null,
              snippet: document.description.isEmpty
                  ? document.entry.title
                  : _excerpt(document.description, '', matchIndex: 0),
            )
          : document.match(normalizedText);
      if (match == null) continue;

      hits.add((
        hit: SearchHit(
          entry: document.entry,
          score: match.score,
          matchedField: match.field,
          snippet: match.snippet,
        ),
        sourceIndex: document.sourceIndex,
      ));
    }

    if (normalizedText.isNotEmpty) {
      hits.sort((left, right) {
        final scoreComparison = right.hit.score.compareTo(left.hit.score);
        return scoreComparison != 0
            ? scoreComparison
            : left.sourceIndex.compareTo(right.sourceIndex);
      });
    }

    final limit = query.limit;
    final selected = limit == null || limit >= hits.length
        ? hits
        : hits.take(limit);
    return List<SearchHit>.unmodifiable(selected.map((value) => value.hit));
  }
}

final class _SearchDocument {
  factory _SearchDocument(int sourceIndex, EncyclopediaEntry entry) {
    final description = markdownToPlainText(entry.descriptionMarkdown);
    return _SearchDocument._(sourceIndex, entry, description: description);
  }

  _SearchDocument._(this.sourceIndex, this.entry, {required this.description})
    : title = _normalizeSearchText(entry.title),
      aliases = [
        for (final alias in entry.aliases) _normalizeSearchText(alias),
      ],
      normalizedTags = [
        for (final tag in entry.tags) _normalizeSearchText(tag),
      ],
      ids = [entry.id, ...entry.legacyIds],
      normalizedIds = [
        entry.id.toLowerCase(),
        for (final id in entry.legacyIds) id.toLowerCase(),
      ],
      normalizedDescription = _normalizeSearchText(description);

  final int sourceIndex;
  final EncyclopediaEntry entry;
  final String title;
  final List<String> aliases;
  final List<String> normalizedTags;
  final List<String> ids;
  final List<String> normalizedIds;
  final String description;
  final String normalizedDescription;

  _SearchMatch? match(String needle) {
    if (title == needle) {
      return _SearchMatch(
        score: 1000,
        field: SearchMatchedField.title,
        snippet: entry.title,
      );
    }

    final exactAliasIndex = aliases.indexOf(needle);
    if (exactAliasIndex >= 0) {
      return _SearchMatch(
        score: 950,
        field: SearchMatchedField.alias,
        snippet: entry.aliases[exactAliasIndex],
      );
    }

    if (title.startsWith(needle)) {
      return _SearchMatch(
        score: 900,
        field: SearchMatchedField.title,
        snippet: entry.title,
      );
    }

    final aliasPrefixIndex = aliases.indexWhere(
      (alias) => alias.startsWith(needle),
    );
    if (aliasPrefixIndex >= 0) {
      return _SearchMatch(
        score: 850,
        field: SearchMatchedField.alias,
        snippet: entry.aliases[aliasPrefixIndex],
      );
    }

    final titleIndex = title.indexOf(needle);
    if (titleIndex >= 0) {
      return _SearchMatch(
        score: 800,
        field: SearchMatchedField.title,
        snippet: entry.title,
      );
    }

    final aliasIndex = aliases.indexWhere((alias) => alias.contains(needle));
    if (aliasIndex >= 0) {
      return _SearchMatch(
        score: 750,
        field: SearchMatchedField.alias,
        snippet: entry.aliases[aliasIndex],
      );
    }

    final exactTagIndex = normalizedTags.indexOf(needle);
    if (exactTagIndex >= 0) {
      return _SearchMatch(
        score: 700,
        field: SearchMatchedField.tag,
        snippet: entry.tags[exactTagIndex],
      );
    }

    final tagIndex = normalizedTags.indexWhere((tag) => tag.contains(needle));
    if (tagIndex >= 0) {
      return _SearchMatch(
        score: 650,
        field: SearchMatchedField.tag,
        snippet: entry.tags[tagIndex],
      );
    }

    final idIndex = normalizedIds.indexWhere((id) => id.contains(needle));
    if (idIndex >= 0) {
      return _SearchMatch(
        score: 500,
        field: SearchMatchedField.id,
        snippet: ids[idIndex],
      );
    }

    final descriptionIndex = normalizedDescription.indexOf(needle);
    if (descriptionIndex >= 0) {
      return _SearchMatch(
        score: 300,
        field: SearchMatchedField.description,
        snippet: _excerpt(description, needle, matchIndex: descriptionIndex),
      );
    }

    return null;
  }
}

final class _SearchMatch {
  const _SearchMatch({
    required this.score,
    required this.field,
    required this.snippet,
  });

  final double score;
  final SearchMatchedField? field;
  final String snippet;
}

/// Converts the Markdown subset used by encyclopedia descriptions to visible
/// plain text. In particular, link destinations are intentionally discarded.
String markdownToPlainText(String markdown) {
  var value = markdown;
  value = value.replaceAll(
    RegExp(r'^\s*\[[^\]]+\]:\s*\S+.*$', multiLine: true),
    ' ',
  );
  value = value.replaceAllMapped(
    RegExp(r'!?\[([^\]\r\n]*)\]\s*\[[^\]\r\n]*\]'),
    (Match match) => match.group(1) ?? '',
  );
  value = _stripInlineLinkDestinations(value);
  value = value.replaceAll(
    RegExp(r'<(?:https?://|entry://)[^>]+>', caseSensitive: false),
    ' ',
  );
  value = value.replaceAll(RegExp(r'<[^>]+>'), ' ');
  value = value.replaceAll(RegExp(r'[`*_~#>|]'), ' ');
  return value.replaceAll(RegExp(r'\s+'), ' ').trim();
}

String _stripInlineLinkDestinations(String source) {
  final output = StringBuffer();
  var cursor = 0;
  while (cursor < source.length) {
    final image =
        source.codeUnitAt(cursor) == 0x21 &&
        cursor + 1 < source.length &&
        source.codeUnitAt(cursor + 1) == 0x5b;
    final link = source.codeUnitAt(cursor) == 0x5b;
    if (!image && !link) {
      output.writeCharCode(source.codeUnitAt(cursor));
      cursor++;
      continue;
    }

    final labelStart = cursor + (image ? 2 : 1);
    final labelEnd = source.indexOf(']', labelStart);
    if (labelEnd < 0 ||
        labelEnd + 1 >= source.length ||
        source.codeUnitAt(labelEnd + 1) != 0x28) {
      output.writeCharCode(source.codeUnitAt(cursor));
      cursor++;
      continue;
    }

    final destinationStart = labelEnd + 2;
    if (destinationStart < source.length &&
        source.codeUnitAt(destinationStart) == 0x3c) {
      final angleEnd = source.indexOf('>', destinationStart + 1);
      if (angleEnd >= 0 &&
          angleEnd + 1 < source.length &&
          source.codeUnitAt(angleEnd + 1) == 0x29) {
        output.write(source.substring(labelStart, labelEnd));
        cursor = angleEnd + 2;
        continue;
      }
    }

    var depth = 1;
    var end = destinationStart;
    var escaped = false;
    while (end < source.length && depth > 0) {
      final code = source.codeUnitAt(end);
      if (escaped) {
        escaped = false;
      } else if (code == 0x5c) {
        escaped = true;
      } else if (code == 0x28) {
        depth++;
      } else if (code == 0x29) {
        depth--;
      }
      end++;
    }
    if (depth != 0) {
      output.writeCharCode(source.codeUnitAt(cursor));
      cursor++;
      continue;
    }

    output.write(source.substring(labelStart, labelEnd));
    cursor = end;
  }
  return output.toString();
}

String _normalizeSearchText(String value) =>
    value.trim().replaceAll(RegExp(r'\s+'), ' ').toLowerCase();

String _excerpt(String source, String needle, {required int matchIndex}) {
  const maximumLength = 140;
  if (source.length <= maximumLength) return source;

  final halfContext = (maximumLength - needle.length) ~/ 2;
  var start = matchIndex - halfContext;
  if (start < 0) start = 0;
  var end = start + maximumLength;
  if (end > source.length) {
    end = source.length;
    start = end - maximumLength;
  }
  return '${start == 0 ? '' : '…'}${source.substring(start, end).trim()}'
      '${end == source.length ? '' : '…'}';
}

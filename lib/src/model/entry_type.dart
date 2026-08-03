/// The broad category of an encyclopedia entry.
enum EntryType {
  person,
  location,
  event,
  concept,
  other;

  /// Restores an entry type from its stable JSON name.
  static EntryType fromJson(Object? value, {String fieldName = 'type'}) {
    if (value is! String || value.trim().isEmpty) {
      throw FormatException('"$fieldName" must be a non-empty string');
    }

    for (final type in EntryType.values) {
      if (type.name == value) return type;
    }

    throw FormatException(
      '"$fieldName" has unsupported value "$value"; expected one of '
      '${EntryType.values.map((type) => type.name).join(', ')}',
    );
  }

  /// The stable value written to JSON.
  String toJson() => name;
}

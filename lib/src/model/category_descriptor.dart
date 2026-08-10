import 'entry_type.dart';
import 'model_support.dart';
import 'pedia_entry_id.dart';

/// Content-provided presentation metadata for one stable entry category.
final class CategoryDescriptor {
  CategoryDescriptor({
    required String id,
    required String label,
    String? singularLabel,
    required this.entryType,
    this.description,
  }) : pediaCategoryId = _requireCategoryId(id),
       label = requireNonBlankArgument(label, 'label'),
       singularLabel = requireNonBlankArgument(
         singularLabel ?? label,
         'singularLabel',
       ) {
    if (description != null && description!.trim().isEmpty) {
      throw ArgumentError.value(
        description,
        'description',
        'must not be blank when provided',
      );
    }
  }

  factory CategoryDescriptor.fromJson(Map<String, Object?> json) {
    try {
      return CategoryDescriptor(
        id: readRequiredString(json, 'id'),
        label: readRequiredString(json, 'label'),
        singularLabel: readOptionalString(json, 'singularLabel'),
        entryType: EntryType.fromJson(
          json['entryType'],
          fieldName: 'entryType',
        ),
        description: readOptionalString(json, 'description'),
      );
    } on ArgumentError catch (error) {
      throw FormatException('invalid category descriptor: ${error.message}');
    }
  }

  static List<CategoryDescriptor> get broadDefaults =>
      List<CategoryDescriptor>.unmodifiable([
        for (final type in EntryType.values)
          CategoryDescriptor(
            id: type.name,
            label: _defaultLabels[type]!,
            singularLabel: _defaultSingularLabels[type]!,
            entryType: type,
          ),
      ]);

  final PediaCategoryId pediaCategoryId;

  /// Stable category ID retained as a string for convenient JSON/UI use.
  String get id => pediaCategoryId.value;

  /// Localized plural or browse-heading label (for example, "People").
  final String label;

  /// Localized label for one entry (for example, "Person").
  ///
  /// Older JSON that omits this field falls back to [label].
  final String singularLabel;

  /// Explicit browse-oriented spelling for consumers that prefer clarity.
  String get browseLabel => label;

  final EntryType entryType;
  final String? description;

  Map<String, Object?> toJson() => {
    'id': id,
    'label': label,
    if (singularLabel != label) 'singularLabel': singularLabel,
    'entryType': entryType.toJson(),
    if (description != null) 'description': description,
  };

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is CategoryDescriptor &&
          id == other.id &&
          label == other.label &&
          singularLabel == other.singularLabel &&
          entryType == other.entryType &&
          description == other.description;

  @override
  int get hashCode =>
      Object.hash(id, label, singularLabel, entryType, description);
}

PediaCategoryId _requireCategoryId(String value) {
  if (!PediaCategoryId.isValid(value)) {
    throw ArgumentError.value(value, 'id', PediaCategoryId.grammarDescription);
  }
  return PediaCategoryId(value);
}

const _defaultLabels = <EntryType, String>{
  EntryType.person: 'People',
  EntryType.location: 'Locations',
  EntryType.event: 'Events',
  EntryType.concept: 'Concepts',
  EntryType.other: 'Other',
};

const _defaultSingularLabels = <EntryType, String>{
  EntryType.person: 'Person',
  EntryType.location: 'Location',
  EntryType.event: 'Event',
  EntryType.concept: 'Concept',
  EntryType.other: 'Other',
};

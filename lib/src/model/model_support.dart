import 'encyclopedia_errors.dart';

List<T> immutableList<T>(Iterable<T> values) =>
    List<T>.unmodifiable(List<T>.of(values));

List<String> immutableNonBlankStrings(
  Iterable<String> values,
  String argumentName,
) {
  final result = List<String>.of(values);
  for (var index = 0; index < result.length; index++) {
    if (result[index].trim().isEmpty) {
      throw ArgumentError.value(
        result[index],
        '$argumentName[$index]',
        'must not be blank',
      );
    }
  }
  return List<String>.unmodifiable(result);
}

String requireNonBlankArgument(String value, String argumentName) {
  if (value.trim().isEmpty) {
    throw ArgumentError.value(value, argumentName, 'must not be blank');
  }
  return value;
}

String readRequiredString(
  Map<String, Object?> json,
  String key, {
  bool allowEmpty = false,
}) {
  final value = json[key];
  if (value is! String) {
    throw FormatException('"$key" must be a string');
  }
  if (!allowEmpty && value.trim().isEmpty) {
    throw FormatException('"$key" must not be blank');
  }
  return value;
}

String? readOptionalString(Map<String, Object?> json, String key) {
  final value = json[key];
  if (value == null) return null;
  if (value is! String) {
    throw FormatException('"$key" must be a string or null');
  }
  if (value.trim().isEmpty) {
    throw FormatException('"$key" must not be blank when provided');
  }
  return value;
}

int readRequiredInt(Map<String, Object?> json, String key) {
  final value = json[key];
  if (value is! int) {
    throw FormatException('"$key" must be an integer');
  }
  return value;
}

List<Object?> readRequiredList(Map<String, Object?> json, String key) {
  final value = json[key];
  if (value is! List) {
    throw FormatException('"$key" must be an array');
  }
  return List<Object?>.from(value);
}

List<String> readStringList(Map<String, Object?> json, String key) {
  final values = readRequiredList(json, key);
  return List<String>.unmodifiable([
    for (var index = 0; index < values.length; index++)
      switch (values[index]) {
        final String value when value.trim().isNotEmpty => value,
        final String _ => throw FormatException(
          '"$key[$index]" must not be blank',
        ),
        _ => throw FormatException('"$key[$index]" must be a string'),
      },
  ]);
}

Map<String, Object?> requireJsonObject(Object? value, String context) {
  if (value is! Map) {
    throw FormatException('$context must be an object');
  }
  try {
    return Map<String, Object?>.from(value);
  } on TypeError {
    throw FormatException('$context must have string keys');
  }
}

Map<String, Object?> readRequiredObject(
  Map<String, Object?> json,
  String key,
) => requireJsonObject(json[key], '"$key"');

List<T> readObjectList<T>(
  Map<String, Object?> json,
  String key,
  T Function(Map<String, Object?> json) parse,
) {
  final values = readRequiredList(json, key);
  return List<T>.unmodifiable([
    for (var index = 0; index < values.length; index++)
      withFormatContext(
        '"$key[$index]"',
        () => parse(requireJsonObject(values[index], 'value')),
      ),
  ]);
}

T withFormatContext<T>(String context, T Function() callback) {
  try {
    return callback();
  } on EncyclopediaLoadException {
    rethrow;
  } on FormatException catch (error) {
    throw FormatException('$context: ${error.message}');
  }
}

bool listValuesEqual<T>(List<T> left, List<T> right) {
  if (identical(left, right)) return true;
  if (left.length != right.length) return false;
  for (var index = 0; index < left.length; index++) {
    if (left[index] != right[index]) return false;
  }
  return true;
}

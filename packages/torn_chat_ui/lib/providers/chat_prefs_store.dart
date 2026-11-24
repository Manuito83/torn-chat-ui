abstract class ChatPrefsStore {
  const ChatPrefsStore();

  Future<bool> getBool(String key, bool defaultValue);
  Future<void> setBool(String key, bool value);
  Future<int> getInt(String key, int defaultValue);
  Future<void> setInt(String key, int value);
  Future<double> getDouble(String key, double defaultValue);
  Future<void> setDouble(String key, double value);
  Future<String> getString(String key, String defaultValue);
  Future<void> setString(String key, String value);
  Future<List<String>> getStringList(String key, List<String> defaultValue);
  Future<void> setStringList(String key, List<String> value);
}

class MemoryChatPrefsStore extends ChatPrefsStore {
  MemoryChatPrefsStore();

  final Map<String, Object> values = {};

  @override
  Future<bool> getBool(String key, bool defaultValue) async => values[key] as bool? ?? defaultValue;

  @override
  Future<void> setBool(String key, bool value) async => values[key] = value;

  @override
  Future<int> getInt(String key, int defaultValue) async => values[key] as int? ?? defaultValue;

  @override
  Future<void> setInt(String key, int value) async => values[key] = value;

  @override
  Future<double> getDouble(String key, double defaultValue) async => values[key] as double? ?? defaultValue;

  @override
  Future<void> setDouble(String key, double value) async => values[key] = value;

  @override
  Future<String> getString(String key, String defaultValue) async => values[key] as String? ?? defaultValue;

  @override
  Future<void> setString(String key, String value) async => values[key] = value;

  @override
  Future<List<String>> getStringList(String key, List<String> defaultValue) async =>
      List.of(values[key] as List<String>? ?? defaultValue);

  @override
  Future<void> setStringList(String key, List<String> value) async => values[key] = List.of(value);
}

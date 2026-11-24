import 'chat_prefs.dart';

abstract class ChatStatsHost {
  const ChatStatsHost();

  void countStat(String feature, [int by = 1]) {}

  void countSent(String roomId) {}

  void reportNonFatal(String source, String reason, [StackTrace? stack]) {}

  void recordUnknownRoom(String roomId) {}

  void recordHealth(Map<dynamic, dynamic> data) {}

  void recordNotificationOpen(String source, String target) {}

  void reportStats(ChatPrefs prefs, {required bool remote, required bool loaded}) {}
}

class NoopChatStatsHost extends ChatStatsHost {
  const NoopChatStatsHost();
}

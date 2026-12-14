import '../models/chat_models.dart';
import 'chat_controller.dart';

/// Too few known players match [query]
bool chatPlayerNeedsSearch(ChatController chat, String query) =>
    query.length >= 2 && int.tryParse(query) == null && chat.searchPlayers(query).length < 3;

/// Known players first, then Torn's search
List<ChatUser> chatPlayerMatches(ChatController chat, String query) {
  final found = chat.searchQuery == query ? chat.searchResults ?? const <ChatUser>[] : const <ChatUser>[];
  final seen = <int>{};
  return [
    for (final user in [...chat.searchPlayers(query).map((p) => p.$1), ...found])
      if (user.id > 0 && user.id != chat.myUserId && seen.add(user.id)) user,
  ];
}

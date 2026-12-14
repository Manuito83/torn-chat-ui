import 'chat_models.dart';

/// Line split where players are named
List<(String, ChatUser?)> chatRoomLineParts(ChatMessage message) {
  final text = message.content;
  final parts = <(String, ChatUser?)>[];
  var from = 0;
  for (final user in message.people) {
    final at = user.name.isEmpty ? -1 : text.indexOf(user.name, from);
    if (at < 0) continue;
    if (at > from) parts.add((text.substring(from, at), null));
    parts.add((user.name, user));
    from = at + user.name.length;
  }
  if (from < text.length) parts.add((text.substring(from), null));
  return parts;
}

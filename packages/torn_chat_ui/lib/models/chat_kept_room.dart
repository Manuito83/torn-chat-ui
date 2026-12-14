import 'dart:convert';

import 'chat_inbox_snapshot.dart';
import 'chat_models.dart';

class ChatKeptRoom {
  const ChatKeptRoom(this.owner, this.room, this.messages, {this.deleted = false});

  static const int maxMessages = 200;

  final int owner;
  final ChatRoom room;

  /// Oldest first
  final List<ChatMessage> messages;
  final bool deleted;

  bool get hasTalk => messages.any((m) => !m.isSystem);

  ChatKeptRoom asDeleted() => ChatKeptRoom(owner, room, messages, deleted: true);

  String encode() => jsonEncode({
    'owner': owner,
    'room': ChatInboxSnapshot.roomToJson(room),
    if (deleted) 'deleted': true,
    'messages': [for (final m in messages) ChatInboxSnapshot.messageToJson(m, m.content)],
  });

  static ChatKeptRoom? decode(String raw) {
    try {
      final map = jsonDecode(raw) as Map;
      final room = ChatInboxSnapshot.roomFromJson(map['room'])!;
      return ChatKeptRoom(map['owner'] as int, room, [
        for (final m in map['messages'] as List) ?ChatInboxSnapshot.messageFromJson(room.id, m),
      ], deleted: map['deleted'] == true);
    } catch (_) {
      return null;
    }
  }
}

/// Drops room lines first
List<ChatMessage> keptMessages(List<ChatMessage> kept, List<ChatMessage> loaded) {
  final ids = {for (final m in loaded) m.id};
  final all = [...kept.where((m) => !ids.contains(m.id)), ...loaded]
    ..sort((a, b) => a.createdAt.compareTo(b.createdAt));
  var extra = all.length - ChatKeptRoom.maxMessages;
  if (extra <= 0) return all;
  final fitting = all.where((m) => !m.isSystem || extra-- <= 0).toList();
  return extra > 0 ? fitting.sublist(extra) : fitting;
}

/// Whatever the page lacks, Torn deleted
List<ChatMessage> keptAfterPage(
  List<ChatMessage> kept,
  List<ChatMessage> page, {
  bool Function(ChatMessage m)? keepNewer,
}) {
  if (page.isEmpty) return kept;
  final times = [for (final m in page) m.createdAt]..sort();
  bool outside(ChatMessage m) =>
      m.createdAt.isBefore(times.first) || m.createdAt.isAfter(times.last) && (keepNewer?.call(m) ?? true);
  return keptMessages(kept.where(outside).toList(), page);
}

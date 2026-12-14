import 'dart:convert';

import 'chat_models.dart';
import 'chat_short_text.dart';

/// Last inbox the player saw
class ChatInboxSnapshot {
  const ChatInboxSnapshot({required this.owner, required this.rooms, required this.last, required this.unread});

  static const int _maxPreview = 80;

  final int owner;

  final List<ChatRoom> rooms;
  final Map<String, ChatMessage> last;
  final Map<String, int> unread;

  List<String> get order => [for (final r in rooms) r.id];

  String encode() => jsonEncode({
    'owner': owner,
    'rooms': [for (final r in rooms) roomToJson(r)],
    'last': {for (final e in last.entries) e.key: messageToJson(e.value, _preview(e.value))},
    'unread': unread,
  });

  static ChatInboxSnapshot? decode(String? raw, int owner) {
    if (raw == null || raw.isEmpty || owner <= 0) return null;
    try {
      final map = jsonDecode(raw);
      if (map is! Map || map['owner'] != owner) return null;
      final rooms = [for (final r in map['rooms'] as List) ?roomFromJson(r)];
      if (rooms.isEmpty) return null;
      final last = <String, ChatMessage>{};
      for (final e in (map['last'] as Map).entries) {
        if (messageFromJson('${e.key}', e.value) case final m?) last['${e.key}'] = m;
      }
      return ChatInboxSnapshot(
        owner: owner,
        rooms: rooms,
        last: last,
        unread: {for (final e in (map['unread'] as Map).entries) '${e.key}': e.value as int},
      );
    } catch (_) {
      return null;
    }
  }

  static Map<String, Object?> roomToJson(ChatRoom r) => {
    'id': r.id,
    'name': r.name,
    'type': r.type.name,
    if (r.blockers.isNotEmpty) 'blockers': r.blockers,
    'icon': r.icon,
    if (r.emblemUrl case final url?) 'emblem': url,
    if (!r.reportTyping) 'reportTyping': false,
    if (r.color case final color?) 'color': color,
    if (r.description case final about?) 'description': about,
    if (r.access case final access?) 'access': access.name,
    if (r.memberCount case final count?) 'memberCount': count,
    if (r.can.isNotEmpty) 'can': r.can,
    if (r.peer case final p?) 'peer': {'id': p.id, 'name': p.name, 'avatar': p.avatarUrl},
  };

  static ChatRoom? roomFromJson(dynamic json) {
    if (json is! Map || json['id'] is! String || json['name'] is! String) return null;
    final peer = json['peer'];
    return ChatRoom(
      id: json['id'] as String,
      name: json['name'] as String,
      type: ChatRoomType.values.firstWhere((t) => t.name == json['type'], orElse: () => ChatRoomType.official),
      blockers: [
        if (json['blockers'] case final List list) ...list.map((b) => '$b'),
        // Older saves only kept a flag
        if (json['write'] == false && json['blockers'] == null) 'unknown',
      ],
      icon: json['icon'] as String?,
      emblemUrl: json['emblem'] as String?,
      reportTyping: json['reportTyping'] != false,
      color: json['color'] as String?,
      description: json['description'] as String?,
      access: ChatRoomAccess.parse(json['access']),
      memberCount: json['memberCount'] as int?,
      can: [for (final c in json['can'] as List? ?? const []) '$c'],
      peer: peer is Map && peer['id'] is int
          ? ChatUser(id: peer['id'] as int, name: '${peer['name']}', avatarUrl: peer['avatar'] as String?)
          : null,
    );
  }

  static String _preview(ChatMessage m) => switch (chatShortText(m.content, m.createdAt)) {
    final text when text.length > _maxPreview => text.substring(0, _maxPreview),
    final text => text,
  };

  static Map<String, Object?> messageToJson(ChatMessage m, String text) => {
    'id': m.id,
    'sender': {'id': m.sender.id, 'name': m.sender.name, 'avatar': ?m.sender.avatarUrl},
    'text': text,
    'at': m.createdAt.millisecondsSinceEpoch,
    'system': m.isSystem,
    if (m.isJoinOrLeave) 'joins': true,
    if (m.people.isNotEmpty) 'people': [for (final p in m.people) {'id': p.id, 'name': p.name}],
  };

  static ChatMessage? messageFromJson(String roomId, dynamic json) {
    if (json is! Map || json['id'] is! String || json['at'] is! int || json['sender'] is! Map) return null;
    final sender = json['sender'] as Map;
    return ChatMessage(
      id: json['id'] as String,
      roomId: roomId,
      sender: ChatUser(
        id: sender['id'] as int,
        name: '${sender['name']}',
        avatarUrl: sender['avatar'] as String?,
      ),
      content: '${json['text']}',
      createdAt: DateTime.fromMillisecondsSinceEpoch(json['at'] as int),
      isSystem: json['system'] == true,
      isJoinOrLeave: json['joins'] == true,
      people: [
        if (json['people'] case final List people)
          for (final p in people)
            if (p case {'id': final int id, 'name': final String name}) ChatUser(id: id, name: name),
      ],
    );
  }
}

// New rows keep their sorted slot
List<ChatRoom> holdOrder(List<ChatRoom> sorted, List<String> held) {
  final rank = {for (var i = 0; i < held.length; i++) held[i]: i};
  final known = sorted.where((r) => rank.containsKey(r.id)).toList()
    ..sort((a, b) => rank[a.id]!.compareTo(rank[b.id]!));
  var next = 0;
  return [for (final r in sorted) rank.containsKey(r.id) ? known[next++] : r];
}

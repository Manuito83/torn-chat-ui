import 'chat_models.dart';
import 'chat_room_icon_data.dart';

const int chatRoomNameMin = 3;

String? chatRoomNameProblem(String name) {
  final length = name.trim().runes.length;
  if (length >= chatRoomNameMin && length <= chatRoomNameMax) return null;
  return 'Use $chatRoomNameMin to $chatRoomNameMax characters';
}

/// Null when [before] already looks like this
ChatRoomDraft? chatRoomDraft(
  ChatRoom? before, {
  required String name,
  required String description,
  required ChatRoomAccess access,
  String? icon,
  String? color,
}) {
  final about = description.trim();
  final same =
      before != null &&
      before.name == name.trim() &&
      (before.description ?? '') == about &&
      before.access == access &&
      before.icon == icon &&
      before.color == color;
  if (same) return null;
  return ChatRoomDraft(
    name: name,
    // What Torn never sent stays out
    description: before != null && before.description == null && about.isEmpty ? null : about,
    access: before != null && before.access == null ? null : access,
    icon: icon,
    color: color ?? (before?.color == null ? null : ''),
  );
}

/// Null when the player can create one
String? chatRoomCreateBlock(ChatRoomLimits limits) {
  if (limits.maxOwned <= 0) return 'Only donators can create rooms';
  if (limits.ownedCount >= limits.maxOwned) {
    return limits.maxOwned == 1 ? 'You already own a room' : 'You already own ${limits.maxOwned} rooms';
  }
  return limits.canCreate ? null : 'You cannot create a room right now';
}

String chatRoomIconName(String key) => key.replaceAll('_', ' ');

List<String> chatRoomIconsMatching(String query) {
  final words = query.toLowerCase().split(RegExp(r'[\s_]+')).where((w) => w.isNotEmpty).toList();
  if (words.isEmpty) return chatRoomIconData.keys.toList();
  return [
    for (final key in chatRoomIconData.keys)
      if (words.every(key.toLowerCase().contains)) key,
  ];
}

/// Typed id, or "Name [123]"
int? chatPlayerIdIn(String text) {
  final clean = text.trim();
  final bracket = RegExp(r'\[(\d+)\]$').firstMatch(clean);
  final id = int.tryParse(bracket?.group(1) ?? clean);
  return id != null && id > 0 ? id : null;
}

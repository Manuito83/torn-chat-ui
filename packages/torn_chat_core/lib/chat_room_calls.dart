import 'package:torn_chat_core/chat_models.dart';

const int chatRoomNameMax = 25;
const int chatRoomDescriptionMax = 80;

enum ChatRoomRole { owner, operator, member }

class ChatRoomError {
  final String code;
  final String message;

  /// Torn wants the call repeated with it
  final String? confirm;

  /// Next owner when the owner leaves
  final ChatUser? successor;

  const ChatRoomError(this.code, this.message, {this.confirm, this.successor});

  /// One the app raises itself
  ChatRoomError.local(String code) : this(code, chatRoomErrorText(code));

  static const String timeout = 'TIMEOUT';
  static const String unreachable = 'UNREACHABLE';
  static const String unavailable = 'UNAVAILABLE';
  static const String busy = 'BUSY';
  static const String notPending = 'NOT_PENDING';

  bool get needsConfirm => code == 'CONFIRM_REQUIRED' && confirm != null;

  /// Torn may or may not have done it
  bool get outcomeUnknown => code == timeout || code == unreachable;

  /// Deleted, or no longer open to me
  bool get roomGone => code == 'ROOM_NOT_FOUND' || code == 'INVITED_ONLY';

  bool get listStale => code == 'ALREADY_MEMBER' || code == 'NOT_FOUND';

  /// Torn's "{room}" and "{user}" filled in
  String textFor(String roomName) =>
      message.replaceAll('{room}', roomName).replaceAll('{user}', successor?.name ?? 'someone');
}

const Map<String, String> _errorTexts = {
  'NOT_MEMBER': 'You are not a member of this room',
  'ROOM_NOT_FOUND': 'This room no longer exists',
  'INVITED_ONLY': 'This room is invite only',
  'ALREADY_MEMBER': 'You are already in this room',
  'FEATURE_NOT_AVAILABLE': 'Chat rooms are not available for you yet',
  'RATE_LIMITED': 'Too many requests, try again in a moment',
  'YOU_BANNED': 'You are banned from chat',
  'YOU_ROOM_BANNED': 'You have been banned from this room',
  'CHAT_MAINTENANCE': 'Torn chat is under maintenance',
  ChatRoomError.timeout: 'Torn took too long to answer',
  ChatRoomError.unreachable: 'Could not reach the chat',
  ChatRoomError.unavailable: 'Chat rooms are not available here',
  ChatRoomError.busy: 'Still working on this room',
  ChatRoomError.notPending: 'This invitation is no longer pending',
};

/// Torn's own message wins when it sends one
String chatRoomErrorText(String code, [String? fromTorn]) {
  final text = fromTorn?.trim() ?? '';
  return text.isNotEmpty ? text : _errorTexts[code] ?? 'Torn refused this ($code)';
}

class ChatRoomResult<T> {
  final T? value;
  final ChatRoomError? error;

  const ChatRoomResult.ok([this.value]) : error = null;
  const ChatRoomResult.failed(ChatRoomError this.error) : value = null;

  bool get ok => error == null;
}

class ChatRoomPage<T> {
  final List<T> items;
  final int total;
  final bool hasMore;
  const ChatRoomPage(this.items, {required this.total, required this.hasMore});
}

class ChatRoomMember {
  final ChatUser user;
  final ChatRoomRole role;

  /// Invited, not in yet
  final bool invited;
  final DateTime? joinedAt;
  final ChatUser? invitedBy;

  const ChatRoomMember({
    required this.user,
    this.role = ChatRoomRole.member,
    this.invited = false,
    this.joinedAt,
    this.invitedBy,
  });

  ChatRoomMember withRole(ChatRoomRole role) =>
      ChatRoomMember(user: user, role: role, invited: invited, joinedAt: joinedAt, invitedBy: invitedBy);
}

enum ChatMemberAction { promote, demote, remove }

List<ChatMemberAction> chatMemberActions(List<String> can, ChatRoomMember member, int? myUserId) {
  final demote = can.contains('demote') ? const [ChatMemberAction.demote] : const <ChatMemberAction>[];
  if (member.user.id == myUserId) return demote;
  final kick = can.contains('kick');
  if (member.invited) {
    return kick || (myUserId != null && member.invitedBy?.id == myUserId) ? const [ChatMemberAction.remove] : const [];
  }
  if (!kick || member.role == ChatRoomRole.owner) return const [];
  if (member.role == ChatRoomRole.operator) return demote;
  return [if (can.contains('promote')) ChatMemberAction.promote, ChatMemberAction.remove];
}

/// From Torn's "me"
class ChatRoomLimits {
  final bool enabled;
  final bool canCreate;
  final int maxOwned;
  final int ownedCount;
  final int maxJoined;
  final int joinedCount;

  const ChatRoomLimits({
    required this.enabled,
    required this.canCreate,
    required this.maxOwned,
    required this.ownedCount,
    required this.maxJoined,
    required this.joinedCount,
  });
}

/// Null fields stay out of the request
class ChatRoomDraft {
  final String? name;
  final String? description;
  final ChatRoomAccess? access;
  final String? icon;

  /// Empty clears the color
  final String? color;

  const ChatRoomDraft({this.name, this.description, this.access, this.icon, this.color});

  Map<String, String> toJson() => {
    if (name case final v?) 'name': v.trim(),
    if (description case final v?) 'description': v.trim(),
    if (access case final v?) 'accessControl': v.name,
    if (icon case final v?) 'icon': v,
    if (color case final v?) 'color': v,
  };
}

class ChatRoomCalls {
  const ChatRoomCalls();

  static final ChatRoomError _off = ChatRoomError.local(ChatRoomError.unavailable);

  bool get available => false;

  Future<ChatRoomResult<ChatRoomPage<ChatRoom>>> browse({String search = '', int offset = 0}) async =>
      ChatRoomResult.failed(_off);

  Future<ChatRoomResult<ChatRoomLimits>> limits() async => ChatRoomResult.failed(_off);

  /// Hex rows, the first one uncolored
  Future<ChatRoomResult<List<List<String>>>> colors() async => ChatRoomResult.failed(_off);

  /// Also accepts an invitation
  Future<ChatRoomResult<ChatRoom>> join(String roomId) async => ChatRoomResult.failed(_off);

  Future<ChatRoomResult<void>> decline(String roomId) async => ChatRoomResult.failed(_off);

  /// Clears a "removed" or "deleted" notice
  Future<ChatRoomResult<void>> dismiss(String roomId) async => ChatRoomResult.failed(_off);

  Future<ChatRoomResult<void>> leave(String roomId, {String? confirm}) async => ChatRoomResult.failed(_off);

  Future<ChatRoomResult<ChatRoom>> create(ChatRoomDraft draft) async => ChatRoomResult.failed(_off);

  Future<ChatRoomResult<ChatRoom>> update(String roomId, ChatRoomDraft draft) async => ChatRoomResult.failed(_off);

  Future<ChatRoomResult<void>> delete(String roomId) async => ChatRoomResult.failed(_off);

  Future<ChatRoomResult<void>> invite(String roomId, int userId) async => ChatRoomResult.failed(_off);

  Future<ChatRoomResult<ChatRoomPage<ChatRoomMember>>> members(String roomId, {int offset = 0}) async =>
      ChatRoomResult.failed(_off);

  /// Also withdraws a pending invitation
  Future<ChatRoomResult<void>> kick(String roomId, int userId) async => ChatRoomResult.failed(_off);

  Future<ChatRoomResult<void>> promote(String roomId, int userId) async => ChatRoomResult.failed(_off);

  Future<ChatRoomResult<void>> demote(String roomId, int userId, {String? confirm}) async =>
      ChatRoomResult.failed(_off);
}

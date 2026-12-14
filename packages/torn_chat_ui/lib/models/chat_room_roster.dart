import 'chat_models.dart';

enum ChatMemberSort { rank, online, oldest, newest, spoke, name }

enum ChatMemberFilter { online, friends, faction, company }

class ChatRoomRoster {
  const ChatRoomRoster(
    this.members, {
    this.presence = const {},
    this.spoke = const {},
    this.friends = const {},
    this.faction = const {},
    this.company = const {},
  });

  final List<ChatRoomMember> members;
  final Map<int, ChatPresence> presence;

  /// Last loaded message of each one
  final Map<int, DateTime> spoke;
  final Set<int> friends;
  final Set<int> faction;
  final Set<int> company;

  static Map<int, DateTime> lastMessages(List<ChatMessage> messages) {
    final last = <int, DateTime>{};
    for (final m in messages) {
      final known = last[m.sender.id];
      if (!m.isSystem && (known == null || m.createdAt.isAfter(known))) last[m.sender.id] = m.createdAt;
    }
    return last;
  }

  bool fits(ChatRoomMember member, ChatMemberFilter filter) {
    final id = member.user.id;
    return switch (filter) {
      ChatMemberFilter.online => presence[id] == ChatPresence.online,
      ChatMemberFilter.friends => friends.contains(id),
      ChatMemberFilter.faction => faction.contains(id),
      ChatMemberFilter.company => company.contains(id),
    };
  }

  int count(ChatMemberFilter filter) => members.where((m) => fits(m, filter)).length;

  List<ChatRoomMember> pick({
    required bool invited,
    String query = '',
    Set<ChatMemberFilter> filters = const {},
    int? invitedBy,
    ChatMemberSort sort = ChatMemberSort.rank,
  }) {
    final q = query.trim().toLowerCase();
    return members
        .where(
          (m) =>
              m.invited == invited &&
              (q.isEmpty || m.user.name.toLowerCase().contains(q) || '${m.user.id}'.contains(q)) &&
              (invitedBy == null || m.invitedBy?.id == invitedBy) &&
              filters.every((f) => fits(m, f)),
        )
        .toList()
      ..sort((a, b) => _compare(a, b, sort));
  }

  int _compare(ChatRoomMember a, ChatRoomMember b, ChatMemberSort sort) {
    int presenceOf(ChatRoomMember m) => (presence[m.user.id] ?? ChatPresence.offline).index;
    final byPresence = presenceOf(a).compareTo(presenceOf(b));
    final byRole = a.role.index.compareTo(b.role.index);
    final order = switch (sort) {
      ChatMemberSort.rank => [byRole, byPresence],
      ChatMemberSort.online => [byPresence, byRole],
      ChatMemberSort.oldest => [_unknownLast(a.joinedAt, b.joinedAt)],
      ChatMemberSort.newest => [_unknownLast(a.joinedAt, b.joinedAt, newest: true)],
      ChatMemberSort.spoke => [_unknownLast(spoke[a.user.id], spoke[b.user.id], newest: true), byPresence],
      ChatMemberSort.name => const <int>[],
    };
    return order.firstWhere(
      (o) => o != 0,
      orElse: () => a.user.name.toLowerCase().compareTo(b.user.name.toLowerCase()),
    );
  }

  static int _unknownLast(DateTime? a, DateTime? b, {bool newest = false}) {
    if (a == null || b == null) return (a == null ? 1 : 0) - (b == null ? 1 : 0);
    return newest ? b.compareTo(a) : a.compareTo(b);
  }

  List<({ChatUser user, int count})> get inviters {
    final counts = <int, ({ChatUser user, int count})>{};
    for (final m in members) {
      final by = m.invited ? m.invitedBy : null;
      if (by != null) counts[by.id] = (user: by, count: (counts[by.id]?.count ?? 0) + 1);
    }
    return counts.values.toList()..sort((a, b) => b.count.compareTo(a.count));
  }
}

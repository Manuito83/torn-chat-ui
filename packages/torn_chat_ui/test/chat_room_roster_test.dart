import 'package:flutter_test/flutter_test.dart';
import 'package:torn_chat_ui/models/chat_models.dart';
import 'package:torn_chat_ui/models/chat_room_roster.dart';

void main() {
  ChatRoomMember member(int id, String name, {ChatRoomRole role = ChatRoomRole.member, int? day, int? by}) =>
      ChatRoomMember(
        user: ChatUser(id: id, name: name),
        role: role,
        joinedAt: day == null ? null : DateTime(2026, 12, day),
        invited: by != null,
        invitedBy: by == null ? null : ChatUser(id: by, name: '$by'),
      );

  final roster = ChatRoomRoster(
    [
      member(1, 'zoe', day: 3),
      member(2, 'Amy', day: 1),
      member(3, 'Bob', role: ChatRoomRole.operator, day: 2),
      member(4, 'Cat', role: ChatRoomRole.owner),
      member(50, 'Dan', by: 3),
      member(51, 'Eve', by: 4),
      member(52, 'Fay', by: 4),
    ],
    presence: const {1: ChatPresence.online, 3: ChatPresence.idle, 4: ChatPresence.offline, 51: ChatPresence.online},
    spoke: {2: DateTime(2026, 12, 10), 3: DateTime(2026, 12, 12)},
    friends: const {1, 2},
  );

  List<int> ids(ChatMemberSort sort) => [for (final m in roster.pick(invited: false, sort: sort)) m.user.id];

  test('members in each order', () {
    expect(ids(ChatMemberSort.rank), [4, 3, 1, 2]);
    expect(ids(ChatMemberSort.online), [1, 3, 4, 2]);
    expect(ids(ChatMemberSort.oldest), [2, 3, 1, 4]);
    expect(ids(ChatMemberSort.newest), [1, 3, 2, 4]);
    expect(ids(ChatMemberSort.spoke), [3, 2, 1, 4]);
    expect(ids(ChatMemberSort.name), [2, 3, 4, 1]);
  });

  test('search, filters and inviter narrow the list', () {
    Iterable<int> found({bool invited = false, String query = '', Set<ChatMemberFilter> filters = const {}, int? by}) =>
        roster.pick(invited: invited, query: query, filters: filters, invitedBy: by).map((m) => m.user.id);
    expect(found(query: ' ZO'), [1]);
    expect(found(invited: true, query: '5'), [51, 50, 52]);
    expect(found(filters: {ChatMemberFilter.online, ChatMemberFilter.friends}), [1]);
    expect(found(invited: true, by: 4), [51, 52]);
  });

  test('inviters by pending invitations', () {
    expect([for (final i in roster.inviters) (i.user.id, i.count)], [(4, 2), (3, 1)]);
  });
}

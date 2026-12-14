import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:torn_chat_ui/models/chat_models.dart';
import 'package:torn_chat_ui/providers/chat_controller.dart';
import 'package:torn_chat_ui/providers/chat_kept_rooms.dart';
import 'package:torn_chat_ui/providers/chat_player_rooms.dart';
import 'package:torn_chat_ui/providers/chat_prefs.dart';
import 'package:torn_chat_ui/providers/chat_room_members.dart';

import 'chat_fakes.dart';

class _Calls extends ChatRoomCalls {
  static const int pageSize = 20;

  List<ChatRoomMember> inRoom = [];
  final List<String> asked = [];
  final Map<String, ChatRoomError> refuse = {};
  Completer<void>? gate;

  int get pagesAsked => asked.where((a) => a.startsWith('members')).length;

  @override
  bool get available => true;

  @override
  Future<ChatRoomResult<ChatRoomPage<ChatRoomMember>>> members(String roomId, {int offset = 0}) async {
    asked.add('members $offset');
    final error = refuse['members'] ?? refuse['members $offset'];
    final page = inRoom.skip(offset).take(pageSize).toList();
    final total = inRoom.length;
    await gate?.future;
    if (error != null) return ChatRoomResult.failed(error);
    return ChatRoomResult.ok(ChatRoomPage(page, total: total, hasMore: offset + pageSize < total));
  }

  ChatRoomResult<void> _done(String call) {
    asked.add(call);
    final error = refuse[call];
    return error == null ? const ChatRoomResult.ok() : ChatRoomResult.failed(error);
  }

  @override
  Future<ChatRoomResult<void>> kick(String roomId, int userId) async {
    final result = _done('kick $userId');
    if (result.ok) inRoom = [...inRoom.where((m) => m.user.id != userId)];
    return result;
  }

  @override
  Future<ChatRoomResult<void>> promote(String roomId, int userId) async => _done('promote $userId');

  @override
  Future<ChatRoomResult<void>> demote(String roomId, int userId, {String? confirm}) async =>
      _done(['demote $userId', ?confirm].join(' '));
}

void main() {
  useTempPathProvider();

  ChatRoomMember member(int id, [ChatRoomRole role = ChatRoomRole.member]) => ChatRoomMember(
    user: ChatUser(id: id, name: 'P$id'),
    role: role,
  );

  late FakeChatSource source;
  late _Calls calls;
  late ChatPrefs prefs;
  late ChatController chat;
  late ChatPlayerRooms rooms;
  late ChatRoomMembers list;

  List<int> shown() => [for (final m in list.members) m.user.id];

  void load(int count) {
    calls.inRoom = [member(1, ChatRoomRole.owner), for (var id = 2; id <= count; id++) member(id)];
    list = ChatRoomMembers(rooms, 'mine');
  }

  Future<void> open(int count) async {
    load(count);
    await pumpEventQueue();
  }

  void announce(String roomId, {bool joined = false}) => source.emit(
    ChatMessageEvent(
      ChatMessage(
        id: 'line',
        roomId: roomId,
        sender: const ChatUser(id: 0, name: 'Torn'),
        content: 'P9 joined the room',
        createdAt: DateTime(2026),
        isSystem: true,
        isJoinOrLeave: joined,
      ),
      roomLine: true,
    ),
  );

  setUp(() {
    calls = _Calls();
    source = FakeChatSource()..roomCalls = calls;
    prefs = ChatPrefs();
    chat = ChatController(source, prefs);
    rooms = ChatPlayerRooms(source, chat, prefs, ChatKeptRooms(source, chat, prefs));
    source.emit(const ChatReadyEvent(1, myName: 'P1'));
  });

  tearDown(() {
    list.dispose();
    rooms.dispose();
    chat.dispose();
  });

  test('someone joining between pages is not repeated', () async {
    final gate = calls.gate = Completer<void>();
    load(30);
    await pumpEventQueue();
    calls.inRoom.insert(0, member(99));
    gate.complete();
    await pumpEventQueue();
    expect(shown(), [for (var id = 1; id <= 30; id++) id]);
    expect(list.hasMore, isFalse);
  });

  test('a failed page keeps the list and can be asked again', () async {
    calls.refuse['members 20'] = ChatRoomError.local(ChatRoomError.timeout);
    await open(30);
    expect(list.members, hasLength(20));
    expect(list.error?.code, ChatRoomError.timeout);
    calls.refuse.clear();
    await list.loadMore();
    expect(list.members, hasLength(30));
    expect(list.error, isNull);
  });

  test('a second tap on the same member sends nothing', () async {
    await open(3);
    final first = list.promote(list.members[1]);
    expect((await list.remove(list.members[1]))?.code, ChatRoomError.busy);
    expect(await first, isNull);
    expect(calls.asked, ['members 0', 'promote 2']);
    expect(list.members[1].role, ChatRoomRole.operator);
    expect(list.isBusy(2), isFalse);
  });

  test('a removed member goes, a refused one stays', () async {
    await open(3);
    calls.refuse['kick 3'] = const ChatRoomError('FORBIDDEN', 'You cannot remove this member');
    expect(await list.remove(list.members[1]), isNull);
    expect(list.total, 2);
    expect((await list.remove(list.members[1]))?.message, 'You cannot remove this member');
    await pumpEventQueue();
    expect(shown(), [1, 3]);
  });

  test('a list asked before a removal does not bring the member back', () async {
    await open(3);
    final gate = calls.gate = Completer<void>();
    final slow = list.reload();
    calls.inRoom.removeAt(1);
    await list.remove(list.members[1]);
    gate.complete();
    await slow;
    await pumpEventQueue();
    expect(shown(), [1, 3]);
    expect(list.loading, isFalse);
  });

  test('demoting with a confirmation shows the new owner', () async {
    await open(2);
    calls.refuse['demote 1'] = const ChatRoomError('CONFIRM_REQUIRED', '{user} will own {room}', confirm: 'transfer');
    final error = await list.demote(list.members.first);
    expect(error!.needsConfirm, isTrue);
    expect(list.members.first.role, ChatRoomRole.owner);
    expect(calls.pagesAsked, 1);

    calls.inRoom = [member(2, ChatRoomRole.owner), member(1)];
    expect(await list.demote(list.members.first, confirm: error.confirm), isNull);
    expect(calls.asked, contains('demote 1 transfer'));
    expect(shown(), [2, 1]);
    expect(source.count('refreshRooms'), greaterThan(0));
  });

  test('losing the room empties the list', () async {
    await open(3);
    calls.refuse['members'] = const ChatRoomError('NOT_MEMBER', 'Not a member of this room');
    await list.reload();
    expect(list.members, isEmpty);
    expect(list.error?.code, 'NOT_MEMBER');
  });

  test('the inviter is named from the list', () async {
    await open(2);
    ChatRoomMember invited(int by) => ChatRoomMember(
      user: const ChatUser(id: 9, name: 'P9'),
      invited: true,
      invitedBy: ChatUser(id: by, name: '$by'),
    );
    expect(list.inviterOf(invited(1)), 'P1');
    expect(list.inviterOf(invited(50)), isNull);
  });

  testWidgets('changes in this room reload once, keeping what is shown', (tester) async {
    load(30);
    await tester.pump();
    calls.inRoom.removeLast();
    final before = calls.pagesAsked;
    announce('other');
    announce('mine');
    announce('mine');
    expect(list.members, hasLength(30));
    await tester.pump(const Duration(seconds: 4));
    await tester.pump();
    expect(calls.pagesAsked - before, 2);
    expect(list.members, hasLength(29));
  });

  testWidgets('a long list only says it changed', (tester) async {
    load(90);
    await tester.pump();
    expect(list.members, hasLength(90));
    final before = calls.pagesAsked;
    announce('mine');
    await tester.pump(const Duration(seconds: 4));
    expect(calls.pagesAsked, before);
    expect(list.outdated, isTrue);
  });

  test('a failed reload keeps the whole list', () async {
    await open(50);
    calls.refuse['members 20'] = ChatRoomError.local(ChatRoomError.timeout);
    expect((await list.reload())?.code, ChatRoomError.timeout);
    expect(list.members, hasLength(50));
    expect(list.hasMore, isFalse);
    expect(list.outdated, isTrue);
  });

  ChatRoomMember invited(int id) => ChatRoomMember(
    user: ChatUser(id: id, name: 'P$id'),
    invited: true,
  );

  test('cancelling many skips whoever got in meanwhile', () async {
    await open(1);
    calls.inRoom.addAll([invited(2), invited(3), invited(4)]);
    await list.reload();
    calls.inRoom[2] = member(3);
    final result = await list.cancelInvites({2, 3, 4});
    expect(result, (done: 2, error: null));
    expect(calls.asked.where((a) => a.startsWith('kick')), ['kick 2', 'kick 4']);
    expect(shown(), [1, 3]);
    expect(list.cancelling, isNull);
  });

  test('cancelling many leaves who joins halfway', () async {
    await open(1);
    calls.inRoom.addAll([invited(2), invited(3)]);
    await list.reload();
    final running = list.cancelInvites({2, 3});
    await pumpEventQueue();
    calls.inRoom[1] = member(3);
    announce('mine', joined: true);
    expect((await running).done, 1);
    expect(calls.asked, isNot(contains('kick 3')));
  });

  test('cancelling many stops when Torn asks to slow down', () async {
    await open(1);
    calls.inRoom.addAll([invited(2), invited(3), invited(4)]);
    await list.reload();
    calls.refuse['kick 3'] = ChatRoomError.local('RATE_LIMITED');
    final result = await list.cancelInvites({2, 3, 4});
    expect(result.done, 1);
    expect(result.error?.code, 'RATE_LIMITED');
    expect(calls.asked, isNot(contains('kick 4')));
  });

  test('an invitation already accepted is not kicked', () async {
    await open(1);
    calls.inRoom.add(invited(2));
    await list.reload();
    calls.inRoom[1] = member(2);
    announce('mine');
    expect((await list.remove(invited(2)))?.code, ChatRoomError.notPending);
    expect(calls.asked, isNot(contains('kick 2')));
  });

  test('a refused invitation does not reload in the middle', () async {
    await open(1);
    calls.inRoom.addAll([invited(2), invited(3), invited(4)]);
    await list.reload();
    calls.refuse['kick 2'] = const ChatRoomError('FORBIDDEN', 'You cannot do this');
    final before = calls.pagesAsked;
    expect((await list.cancelInvites({2, 3, 4})).done, 2);
    await pumpEventQueue();
    expect(calls.pagesAsked - before, 2);
    expect(shown(), [1, 2]);
  });

  test('an invitation is checked again while the list reloads', () async {
    await open(1);
    calls.inRoom.add(invited(2));
    await list.reload();
    calls.inRoom = [member(1), member(2)];
    unawaited(list.reload());
    expect((await list.remove(invited(2)))?.code, ChatRoomError.notPending);
    expect(calls.asked, isNot(contains('kick 2')));
  });

  test('two invitations cancelled in a row both go', () async {
    await open(1);
    calls.inRoom.addAll([invited(2), invited(3)]);
    await list.reload();
    announce('mine');
    expect(await Future.wait([list.remove(invited(2)), list.remove(invited(3))]), [null, null]);
    expect(shown(), [1]);
  });
}

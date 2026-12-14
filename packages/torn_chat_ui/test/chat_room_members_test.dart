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
    final error = refuse['members'];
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
  Future<ChatRoomResult<void>> kick(String roomId, int userId) async => _done('kick $userId');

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

  void announce(String roomId) => source.emit(
    ChatMessageEvent(
      ChatMessage(
        id: 'line',
        roomId: roomId,
        sender: const ChatUser(id: 0, name: 'Torn'),
        content: 'P9 joined the room',
        createdAt: DateTime(2026),
        isSystem: true,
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
    await open(30);
    calls.inRoom.insert(0, member(99));
    await list.loadMore();
    expect(shown(), [for (var id = 1; id <= 30; id++) id]);
    expect(list.hasMore, isFalse);
  });

  test('a failed page keeps the list and can be asked again', () async {
    await open(30);
    calls.refuse['members'] = ChatRoomError.local(ChatRoomError.timeout);
    await list.loadMore();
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
    calls.inRoom.removeAt(1);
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
    await list.loadMore();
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
    while (list.hasMore) {
      await list.loadMore();
    }
    final before = calls.pagesAsked;
    announce('mine');
    await tester.pump(const Duration(seconds: 4));
    expect(calls.pagesAsked, before);
    expect(list.outdated, isTrue);
  });
}

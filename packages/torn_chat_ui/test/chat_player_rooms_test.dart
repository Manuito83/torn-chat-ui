import 'dart:async';
import 'dart:ui' show Rect;

import 'package:flutter_test/flutter_test.dart';
import 'package:torn_chat_ui/models/chat_models.dart';
import 'package:torn_chat_ui/models/chat_room_form.dart';
import 'package:torn_chat_ui/models/chat_room_icon_data.dart';
import 'package:torn_chat_ui/models/chat_rooms.dart';
import 'package:torn_chat_ui/models/chat_svg_path.dart';
import 'package:torn_chat_ui/providers/chat_controller.dart';
import 'package:torn_chat_ui/providers/chat_kept_rooms.dart';
import 'package:torn_chat_ui/providers/chat_player_rooms.dart';
import 'package:torn_chat_ui/providers/chat_prefs.dart';
import 'package:torn_chat_ui/providers/chat_prefs_store.dart';

import 'chat_fakes.dart';

class _Calls extends ChatRoomCalls {
  final List<String> asked = [];
  final Map<String, ChatRoomError> refuse = {};
  final Map<String, Completer<ChatRoomResult<ChatRoomPage<ChatRoom>>>> held = {};
  List<ChatRoom> public = const [];
  bool sameFirstPage = false;
  Completer<void>? joinGate;

  @override
  bool get available => true;

  ChatRoomResult<void> _done(String call) {
    asked.add(call);
    final error = refuse[call];
    return error == null ? const ChatRoomResult.ok() : ChatRoomResult.failed(error);
  }

  @override
  Future<ChatRoomResult<ChatRoomPage<ChatRoom>>> browse({String search = '', int offset = 0}) {
    asked.add('browse "$search" $offset');
    if (held[search] case final later?) return later.future;
    final matching = public.where((r) => r.name.contains(search)).toList();
    final page = matching.skip(sameFirstPage ? 0 : offset).take(2).toList();
    final hasMore = sameFirstPage || offset + 2 < matching.length;
    return Future.value(ChatRoomResult.ok(ChatRoomPage(page, total: matching.length, hasMore: hasMore)));
  }

  @override
  Future<ChatRoomResult<ChatRoom>> join(String roomId) async {
    await joinGate?.future;
    final done = _done('join $roomId');
    return done.ok ? ChatRoomResult.ok(ChatRoom(id: roomId, name: roomId)) : ChatRoomResult.failed(done.error!);
  }

  @override
  Future<ChatRoomResult<void>> decline(String roomId) async => _done('decline $roomId');

  @override
  Future<ChatRoomResult<void>> dismiss(String roomId) async => _done('dismiss $roomId');

  @override
  Future<ChatRoomResult<void>> leave(String roomId, {String? confirm}) async =>
      _done('leave $roomId${confirm == null ? '' : ' $confirm'}');

  @override
  Future<ChatRoomResult<ChatRoom>> create(ChatRoomDraft draft) async {
    final done = _done('create ${draft.toJson()['name']}');
    return done.ok
        ? const ChatRoomResult.ok(ChatRoom(id: 'new1', name: 'New', type: ChatRoomType.custom))
        : ChatRoomResult.failed(done.error!);
  }
}

void main() {
  useTempPathProvider();

  ChatRoom room(String id, [String? name]) => ChatRoom(id: id, name: name ?? id, type: ChatRoomType.custom);
  const host = ChatUser(id: 3, name: 'Host');

  late FakeChatSource source;
  late _Calls calls;
  late ChatPrefs prefs;
  late ChatController chat;
  late ChatPlayerRooms rooms;

  setUp(() {
    calls = _Calls();
    source = FakeChatSource()..roomCalls = calls;
    prefs = ChatPrefs();
    chat = ChatController(source, prefs);
    rooms = ChatPlayerRooms(source, chat, prefs, ChatKeptRooms(source, chat, prefs));
    source.emit(const ChatReadyEvent(1, myName: 'Me'));
  });

  tearDown(() {
    rooms.dispose();
    chat.dispose();
  });

  void list({List<ChatRoom> joined = const [], List<ChatPendingRoom> pending = const []}) =>
      source.emit(ChatRoomsEvent([const ChatRoom(id: 'faction', name: 'Faction'), ...joined], pending: pending));

  test('invitations and removals are told apart', () {
    list(
      joined: [room('mine')],
      pending: [
        ChatPendingRoom(room('asked'), invitedBy: host),
        ChatPendingRoom(room('kicked'), removedWhy: 'kicked'),
        ChatPendingRoom(room('deleted'), removedWhy: 'room_deleted'),
      ],
    );
    expect(rooms.invites.map((p) => p.room.id), ['asked']);
    expect(rooms.removals.map((p) => p.room.id), ['kicked', 'deleted']);
    expect(chat.conversations.map((r) => r.id), isNot(contains('asked')));
  });

  test('pending invitations count with the player rooms', () {
    list(
      pending: [
        ChatPendingRoom(room('asked'), invitedBy: host),
        ChatPendingRoom(room('other')),
        ChatPendingRoom(room('kicked'), removedWhy: 'kicked'),
      ],
    );
    source.emit(const ChatUnreadEvent({'faction': 1}));
    expect(prefs.bubbleCounts(chat.unreadGroups()), {'faction': 1, ChatRooms.other: 2});
    prefs.setPlayerRoomsOn(false);
    expect(chat.unreadGroups(), {'faction': 1});
    expect(rooms.invites, isEmpty);
  });

  test('accepting clears the invitation before the list answers', () async {
    list(pending: [ChatPendingRoom(room('asked'), invitedBy: host)]);
    expect(await rooms.join('asked'), isNull);
    expect(rooms.invites, isEmpty);
    expect(rooms.isJoined('asked'), isTrue);
    expect(rooms.isListed('asked'), isFalse);
    list(joined: [room('asked')]);
    expect(rooms.isListed('asked'), isTrue);
  });

  test('a second tap while Torn answers changes nothing', () async {
    calls.joinGate = Completer();
    calls.refuse['join pub'] = const ChatRoomError('ROOM_LIMIT', 'You are in too many rooms');
    final first = rooms.join('pub');
    expect((await rooms.join('pub'))?.code, ChatRoomError.busy);
    expect((await rooms.leave('pub'))?.code, ChatRoomError.busy);
    expect(rooms.isJoined('pub'), isFalse);
    calls.joinGate!.complete();
    expect((await first)?.code, 'ROOM_LIMIT');
    expect(rooms.isJoined('pub'), isFalse);
    expect(calls.asked, ['join pub']);
  });

  test('a refused invitation stays, a dead one goes', () async {
    list(pending: [ChatPendingRoom(room('full')), ChatPendingRoom(room('gone'))]);
    calls.refuse['join full'] = const ChatRoomError('ROOM_LIMIT', 'You are in too many rooms');
    calls.refuse['join gone'] = const ChatRoomError('ROOM_NOT_FOUND', 'Room not found');
    expect((await rooms.join('full'))?.message, 'You are in too many rooms');
    expect((await rooms.join('gone'))?.roomGone, isTrue);
    expect(rooms.invites.map((p) => p.room.id), ['full']);
    expect(source.count('refreshRooms'), 1);
  });

  test('an answer that never came asks Torn for the list again', () async {
    calls.refuse['join pub'] = ChatRoomError.local(ChatRoomError.timeout);
    await rooms.join('pub');
    expect(rooms.isJoined('pub'), isFalse);
    expect(source.count('refreshRooms'), 1);
  });

  test('declining and dismissing', () async {
    list(
      pending: [
        ChatPendingRoom(room('asked')),
        ChatPendingRoom(room('kicked'), removedWhy: 'kicked'),
      ],
    );
    await rooms.decline('asked');
    await rooms.dismiss('kicked');
    expect(calls.asked, ['decline asked', 'dismiss kicked']);
    expect(rooms.invites, isEmpty);
    expect(rooms.removals, isEmpty);
  });

  test('leaving waits for the confirmation Torn asks for', () async {
    list(joined: [room('mine')]);
    calls.refuse['leave mine'] = const ChatRoomError(
      'CONFIRM_REQUIRED',
      '{user} becomes the owner of {room}',
      confirm: 'transfer_ownership',
      successor: ChatUser(id: 5, name: 'Next'),
    );
    final first = await rooms.leave('mine');
    expect(first!.needsConfirm, isTrue);
    expect(first.textFor('Traders'), 'Next becomes the owner of Traders');
    expect(rooms.isJoined('mine'), isTrue);

    expect(await rooms.leave('mine', confirm: first.confirm), isNull);
    expect(calls.asked.last, 'leave mine transfer_ownership');
    expect(rooms.isJoined('mine'), isFalse);
    list();
    expect(rooms.isJoined('mine'), isFalse);
  });

  test('joining again right after leaving shows as joined', () async {
    list(joined: [room('mine')]);
    await rooms.leave('mine');
    expect(rooms.isJoined('mine'), isFalse);
    await rooms.join('mine');
    expect(rooms.isJoined('mine'), isTrue);
  });

  test('a created room is mine before the list answers', () async {
    final result = await rooms.create(const ChatRoomDraft(name: 'New'));
    expect(result.value?.id, 'new1');
    expect(rooms.isJoined('new1'), isTrue);
    final listed = rooms.whenListed('new1');
    list(joined: [room('new1')]);
    expect(await listed, isTrue);
    expect(await rooms.whenListed('never', patience: Duration.zero), isFalse);
  });

  test('the explorer pages without repeating rooms', () async {
    calls.public = [room('a', 'War a'), room('b', 'War b'), room('c', 'War c'), room('d', 'Trade d')];
    await rooms.browse();
    expect(rooms.found.map((r) => r.id), ['a', 'b']);
    expect(rooms.hasMore, isTrue);
    calls.public = [room('z', 'War z'), ...calls.public];
    await rooms.browseMore();
    expect(rooms.found.map((r) => r.id), ['a', 'b', 'c']);
    await rooms.browseMore();
    expect(calls.asked.last, 'browse "" 4');
    expect(rooms.hasMore, isFalse);
    expect(rooms.found.map((r) => r.id), ['a', 'b', 'c', 'd']);

    await rooms.browse(' Trade ');
    expect(calls.asked.last, 'browse "Trade" 0');
    expect(rooms.found.map((r) => r.id), ['d']);
  });

  test('a page with nothing new ends the list', () async {
    calls.public = [room('a'), room('b')];
    calls.sameFirstPage = true;
    await rooms.browse();
    expect(rooms.hasMore, isTrue);
    await rooms.browseMore();
    expect(rooms.found.map((r) => r.id), ['a', 'b']);
    expect(rooms.hasMore, isFalse);
  });

  test('a slow search never overwrites a newer one', () async {
    calls.public = [room('a', 'War a'), room('d', 'Trade d')];
    final slow = calls.held['War'] = Completer();
    final first = rooms.browse('War');
    await rooms.browse('Trade');
    slow.complete(ChatRoomResult.ok(ChatRoomPage([room('a', 'War a')], total: 1, hasMore: false)));
    await first;
    expect(rooms.found.map((r) => r.id), ['d']);
    expect(rooms.browsing, isFalse);
  });

  test('a failed page keeps what was loaded', () async {
    calls.public = [room('a'), room('b'), room('c')];
    await rooms.browse();
    calls.held[''] = Completer()..complete(ChatRoomResult.failed(ChatRoomError.local(ChatRoomError.timeout)));
    await rooms.browseMore();
    expect(rooms.found.map((r) => r.id), ['a', 'b']);
    expect(rooms.browseError?.code, ChatRoomError.timeout);
    expect(rooms.hasMore, isTrue);
  });

  test('a room gone while joining leaves the explorer', () async {
    calls.public = [room('a'), room('b')];
    await rooms.browse();
    calls.refuse['join a'] = const ChatRoomError('INVITED_ONLY', 'This room is invite only');
    await rooms.join('a');
    expect(rooms.found.map((r) => r.id), ['b']);
  });

  group('featured rooms', () {
    setUp(() => calls.public = [for (final id in 'abcdefgh'.split('')) room(id)]);

    test('pinned on top and not repeated below', () async {
      prefs.setFeaturedRooms(' b , a ');
      await rooms.browse();
      expect(rooms.featured.map((r) => r.id), ['b', 'a']);
      expect(rooms.found, isEmpty);
      await rooms.browseMore();
      expect(rooms.found.map((r) => r.id), ['c', 'd']);
    });

    test('looked for a few pages down, never further', () async {
      prefs.setFeaturedRooms('f,h');
      await rooms.browse();
      await pumpEventQueue();
      expect(rooms.featured.map((r) => r.id), ['f']);
      expect(rooms.found.map((r) => r.id), ['a', 'b']);
      expect(calls.asked, ['browse "" 0', 'browse "Torn PDA" 0', 'browse "" 2', 'browse "" 4']);
    });

    test('found by name when it is too small for the first pages', () async {
      calls.public = [...calls.public, const ChatRoom(id: 'ours', name: 'Torn PDA', type: ChatRoomType.custom)];
      prefs.setFeaturedRooms('ours');
      await rooms.browse();
      await pumpEventQueue();
      expect(rooms.featured.map((r) => r.id), ['ours']);
      expect(calls.asked, ['browse "" 0', 'browse "Torn PDA" 0']);
    });

    test('scrolling on does not drop the search by name', () async {
      const ours = ChatRoom(id: 'ours', name: 'Torn PDA', type: ChatRoomType.custom);
      prefs.setFeaturedRooms('ours');
      final slow = calls.held['Torn PDA'] = Completer();
      await rooms.browse();
      await rooms.browseMore();
      slow.complete(const ChatRoomResult.ok(ChatRoomPage([ours], total: 1, hasMore: false)));
      await pumpEventQueue();
      expect(rooms.featured.map((r) => r.id), ['ours']);
    });

    test('hidden while searching, and one already joined needs no search', () async {
      prefs.setFeaturedRooms('mine');
      list(joined: [room('mine')]);
      await rooms.browse();
      await pumpEventQueue();
      expect(rooms.featured.map((r) => r.id), ['mine']);
      expect(calls.asked, ['browse "" 0']);
      await rooms.browse('a');
      expect(rooms.featured, isEmpty);
    });
  });

  test('another account starts with nothing of the last one', () async {
    calls.public = [room('a'), room('b')];
    await rooms.browse();
    await rooms.join('a');
    rooms.forgetAccount();
    expect(rooms.found, isEmpty);
    expect(rooms.isJoined('a'), isFalse);
  });

  test('bubble counts player rooms once for saved settings', () async {
    final store = MemoryChatPrefsStore();
    await store.setNativeChatBubbleRooms(['faction', 'dm']);
    final saved = ChatPrefs(store);
    await saved.load();
    expect(saved.bubbleRooms, {'faction', 'dm', ChatRooms.other});

    saved.setBubbleRoom(ChatRooms.other, false);
    final again = ChatPrefs(store);
    await again.load();
    expect(again.bubbleRooms, {'faction', 'dm'});
  });

  test('member actions follow my permissions', () {
    const owner = ChatRoomMember(
      user: ChatUser(id: 1, name: 'Boss'),
      role: ChatRoomRole.owner,
    );
    const op = ChatRoomMember(
      user: ChatUser(id: 2, name: 'Op'),
      role: ChatRoomRole.operator,
    );
    const plain = ChatRoomMember(user: ChatUser(id: 3, name: 'Plain'));
    const guest = ChatRoomMember(
      user: ChatUser(id: 4, name: 'Guest'),
      invited: true,
      invitedBy: ChatUser(id: 9, name: 'Me'),
    );
    const all = ['kick', 'promote', 'demote'];

    expect(chatMemberActions(all, owner, 9), isEmpty);
    expect(chatMemberActions(all, op, 9), [ChatMemberAction.demote]);
    expect(chatMemberActions(all, plain, 9), [ChatMemberAction.promote, ChatMemberAction.remove]);
    expect(chatMemberActions(const ['kick'], plain, 9), [ChatMemberAction.remove]);
    expect(chatMemberActions(all, op, 2), [ChatMemberAction.demote]);
    expect(chatMemberActions(const [], plain, 9), isEmpty);
    expect(chatMemberActions(const [], guest, 9), [ChatMemberAction.remove]);
    expect(chatMemberActions(const [], guest, 5), isEmpty);
  });

  group('room form', () {
    const before = ChatRoom(
      id: 'r1',
      name: 'Traders',
      type: ChatRoomType.custom,
      description: 'Buy and sell',
      access: ChatRoomAccess.private,
      icon: 'coin',
      color: '#2c6fc4',
    );

    ChatRoomDraft? edit({String name = 'Traders', String about = 'Buy and sell', String? color = '#2c6fc4'}) =>
        chatRoomDraft(
          before,
          name: name,
          description: about,
          access: ChatRoomAccess.private,
          icon: 'coin',
          color: color,
        );

    test('nothing to send until something changes', () {
      expect(edit(), isNull);
      expect(edit(name: ' Traders '), isNull);
      expect(edit(about: 'Buy, sell ')!.toJson()['description'], 'Buy, sell');
    });

    test('removing a color tells Torn, a new room without one says nothing', () {
      expect(edit(color: null)!.toJson()['color'], '');
      final fresh = chatRoomDraft(null, name: 'New', description: '', access: ChatRoomAccess.public)!;
      expect(fresh.toJson().containsKey('color'), isFalse);
      expect(fresh.toJson()['accessControl'], 'public');
    });

    test('fields Torn never sent are not overwritten', () {
      const bare = ChatRoom(id: 'abc1234', name: 'Traders', type: ChatRoomType.custom);
      final sent = chatRoomDraft(bare, name: 'Buyers', description: '', access: ChatRoomAccess.public)!.toJson();
      expect(sent, {'name': 'Buyers'});
    });

    test('name length counts trimmed characters', () {
      expect(chatRoomNameProblem('  ab  '), isNotNull);
      expect(chatRoomNameProblem('abc'), isNull);
      expect(chatRoomNameProblem('a' * 25), isNull);
      expect(chatRoomNameProblem('a' * 26), isNotNull);
    });

    test('who can create', () {
      ChatRoomLimits limits(int max, int owned, {bool can = true}) => ChatRoomLimits(
        enabled: true,
        canCreate: can,
        maxOwned: max,
        ownedCount: owned,
        maxJoined: 50,
        joinedCount: 1,
      );
      expect(chatRoomCreateBlock(limits(1, 0)), isNull);
      expect(chatRoomCreateBlock(limits(0, 0, can: false)), contains('donators'));
      expect(chatRoomCreateBlock(limits(2, 2, can: false)), contains('2'));
      expect(chatRoomCreateBlock(limits(2, 1, can: false)), isNotNull);
    });

    test('a player id typed bare or after a name', () {
      expect(chatPlayerIdIn(' 123456 '), 123456);
      expect(chatPlayerIdIn('Alpha [123456]'), 123456);
      expect(chatPlayerIdIn('Alpha'), isNull);
      expect(chatPlayerIdIn('0'), isNull);
    });

    test('icon search matches every word', () {
      expect(chatRoomIconsMatching(''), hasLength(chatRoomIconData.length));
      final found = chatRoomIconsMatching('api dev');
      expect(found, contains('API_development'));
      expect(found.every((k) => k.toLowerCase().contains('api')), isTrue);
      expect(chatRoomIconsMatching('zzzz'), isEmpty);
    });
  });

  group('Torn icons', () {
    test('every icon draws inside its box', () {
      for (final key in chatRoomIconData.keys) {
        final shape = chatRoomIconShape(key);
        expect(shape, isNotNull, reason: key);
        final bounds = shape!.path.getBounds();
        expect(bounds.isEmpty, isFalse, reason: key);
        expect(shape.box.inflate(shape.box.longestSide * 0.1).contains(bounds.center), isTrue, reason: key);
      }
    });

    test('relative, smooth and arc commands', () {
      expect(chatSvgPath('M1,2h3v4H1Z').getBounds(), const Rect.fromLTRB(1, 2, 4, 6));
      expect(chatSvgPath('m2 2 4 0 0 4z').getBounds(), const Rect.fromLTRB(2, 2, 6, 6));
      expect(chatSvgPath('M0 5a5 5 0 1010 0a5 5 0 10-10 0').getBounds(), const Rect.fromLTRB(0, 0, 10, 10));
      expect(chatSvgPath('M0,0c0,10,10,10,10,0s10-10,10,0').getBounds().right, 20);
      expect(() => chatSvgPath('M0 0 L5'), throwsFormatException);
    });
  });
}

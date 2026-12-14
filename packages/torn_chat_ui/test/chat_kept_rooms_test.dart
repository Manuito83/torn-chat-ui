import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter_test/flutter_test.dart';
import 'package:torn_chat_ui/models/chat_kept_room.dart';
import 'package:torn_chat_ui/models/chat_models.dart';
import 'package:torn_chat_ui/models/chat_room_look.dart';
import 'package:torn_chat_ui/providers/chat_backup.dart';
import 'package:torn_chat_ui/providers/chat_controller.dart';
import 'package:torn_chat_ui/providers/chat_kept_rooms.dart';
import 'package:torn_chat_ui/providers/chat_player_rooms.dart';
import 'package:torn_chat_ui/providers/chat_prefs.dart';
import 'package:torn_chat_ui/providers/chat_room_photos.dart';

import 'chat_fakes.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const faction = ChatRoom(id: 'faction', name: 'Faction');
  const club = ChatRoom(id: 'club1', name: 'Club', type: ChatRoomType.custom, icon: 'awards');
  const ann = ChatUser(id: 3, name: 'Ann');

  ChatMessage said(int n, {bool system = false}) => ChatMessage(
    id: 'm$n',
    roomId: 'club1',
    sender: ann,
    content: 'line $n',
    createdAt: DateTime(2026, 12, 15, 10).add(Duration(minutes: n)),
    isSystem: system,
  );

  late Directory dir;
  late FakeChatSource source;
  late ChatPrefs prefs;
  late ChatController chat;
  late ChatKeptRooms kept;

  Future<void> open() async {
    source = FakeChatSource();
    prefs = ChatPrefs();
    chat = ChatController(source, prefs);
    kept = ChatKeptRooms(source, chat, prefs, locate: () async => dir);
    await kept.start();
    source.emit(const ChatReadyEvent(1, myName: 'Me'));
  }

  Future<void> close() async {
    await kept.save();
    kept.dispose();
    chat.dispose();
  }

  void list({List<ChatRoom> joined = const [], List<ChatPendingRoom> pending = const []}) =>
      source.emit(ChatRoomsEvent([faction, ...joined], pending: pending));

  void history(List<ChatMessage> messages) =>
      source.emit(ChatHistoryEvent('club1', messages, hasOlder: false, isOlderPage: false));

  const goneForAll = ChatPendingRoom(club, removedWhy: 'room_deleted');

  setUp(() async {
    dir = Directory.systemTemp.createTempSync('kept_rooms');
    await open();
  });

  tearDown(() async {
    await close();
    dir.deleteSync(recursive: true);
  });

  test('a room deleted while the app is closed is still readable', () async {
    list(joined: [club]);
    history([said(1), said(2)]);
    source.emit(ChatMessageEvent(said(3)));
    await close();

    await open();
    list(pending: [goneForAll]);
    expect(kept.deleted.single.room.name, 'Club');
    expect(kept.deleted.single.messages.map((m) => m.content), ['line 1', 'line 2', 'line 3']);
    await close();

    await open();
    list();
    expect(kept.isDeleted('club1'), isTrue);
    kept.remove('club1');
    await close();

    await open();
    expect(kept.deleted, isEmpty);
  });

  test('nothing is kept after leaving or being kicked', () async {
    for (final leaves in [true, false]) {
      list(joined: [club]);
      history([said(1)]);
      await kept.save();
      if (leaves) {
        kept.leave('club1');
        source.emit(ChatMessageEvent(said(2)));
        list();
      } else {
        list(pending: [const ChatPendingRoom(club, removedWhy: 'kicked')]);
      }
      await kept.save();
      expect(kept.deleted, isEmpty);
      expect(Directory('${dir.path}/chat_kept_rooms').listSync(), isEmpty, reason: 'leaves: $leaves');
    }
  });

  test('a room left elsewhere is dropped', () async {
    list(joined: [club]);
    history([said(1)]);
    await kept.save();
    list();
    await kept.save();
    expect(Directory('${dir.path}/chat_kept_rooms').listSync(), isEmpty);
  });

  test('only system lines leave the plain notice', () {
    final rooms = ChatPlayerRooms(source..roomCalls = _OpenCalls(), chat, prefs, kept);
    addTearDown(rooms.dispose);
    list(joined: [club]);
    history([said(1, system: true)]);
    list(pending: [goneForAll]);
    expect(rooms.deleted, isEmpty);
    expect(rooms.removals.map((p) => p.room.id), ['club1']);
  });

  test('a readable room replaces the notice and answers it when removed', () async {
    final calls = _OpenCalls();
    final rooms = ChatPlayerRooms(source..roomCalls = calls, chat, prefs, kept);
    addTearDown(rooms.dispose);
    list(joined: [club]);
    history([said(1)]);
    list(pending: [goneForAll]);
    expect(rooms.removals, isEmpty);
    await rooms.removeDeleted('club1');
    expect(calls.dismissed, ['club1']);
    expect(rooms.deleted, isEmpty);
    expect(rooms.removals, isEmpty);
  });

  test('messages deleted or edited by Torn change the copy', () {
    list(joined: [club]);
    history([said(1), said(2)]);
    source.emit(const ChatMessageDeletedEvent('club1', 'm1'));
    source.emit(const ChatMessageEditedEvent('club1', 'm2', 'edited'));
    list(pending: [goneForAll]);
    expect(kept.deleted.single.messages.map((m) => m.content), ['edited']);
  });

  test('a paused chat catching up does not bring a room back', () async {
    for (final why in ['room_deleted', 'kicked']) {
      list(joined: [club]);
      history([said(1)]);
      chat.setFrozen(true);
      source.emit(ChatMessageEvent(said(2)));
      list(pending: [ChatPendingRoom(club, removedWhy: why)]);
      chat.setFrozen(false);
      expect(kept.deleted.map((k) => k.messages.length), why == 'kicked' ? isEmpty : [2]);
      kept.remove('club1');
    }
    await kept.save();
    expect(Directory('${dir.path}/chat_kept_rooms').listSync(), isEmpty);
  });

  test('messages Torn deleted while closed leave the copy', () async {
    list(joined: [club]);
    history([said(1), said(2), said(3), said(4)]);
    await close();
    await open();
    list(joined: [club]);
    history([said(2), said(4)]);
    list(pending: [goneForAll]);
    expect(kept.deleted.single.messages.map((m) => m.id), ['m1', 'm2', 'm4']);
  });

  test('the last messages Torn deleted while closed leave the copy too', () async {
    list(joined: [club]);
    history([said(1), said(2), said(3)]);
    await close();
    await open();
    list(joined: [club]);
    source.emit(ChatMessageEvent(said(4)));
    history([said(1), said(2)]);
    list(pending: [goneForAll]);
    expect(kept.deleted.single.messages.map((m) => m.id), ['m1', 'm2', 'm4']);
  });

  test('a live message a page brought leaves when the next one lacks it', () {
    list(joined: [club]);
    source.emit(ChatMessageEvent(said(3)));
    history([said(1), said(2), said(3)]);
    history([said(1), said(2)]);
    list(pending: [goneForAll]);
    expect(kept.deleted.single.messages.map((m) => m.id), ['m1', 'm2']);
  });

  test('joining again after leaving keeps the new messages', () async {
    final rooms = ChatPlayerRooms(source..roomCalls = _OpenCalls(), chat, prefs, kept);
    addTearDown(rooms.dispose);
    list(joined: [club]);
    history([said(1)]);
    list();
    await rooms.leave('club1');
    await rooms.join('club1');
    list(joined: [club]);
    history([said(2)]);
    list(pending: [goneForAll]);
    expect(kept.deleted.single.messages.map((m) => m.id), ['m2']);
  });

  test('another player never sees the copy', () async {
    list(joined: [club]);
    history([said(1)]);
    await close();

    source = FakeChatSource();
    chat = ChatController(source, prefs);
    kept = ChatKeptRooms(source, chat, prefs, locate: () async => dir);
    await kept.start();
    list(pending: [goneForAll]);
    source.emit(const ChatReadyEvent(2, myName: 'Other'));
    list(pending: [goneForAll]);
    await kept.save();
    expect(kept.deleted, isEmpty);
    expect(Directory('${dir.path}/chat_kept_rooms').listSync(), isEmpty);
  });

  test('a broken file does not lose the others', () async {
    list(joined: [club]);
    history([said(1)]);
    await close();
    File('${dir.path}/chat_kept_rooms/bad.json').writeAsStringSync('{"room":');
    File('${dir.path}/chat_kept_rooms/club1.json.new').writeAsStringSync('half');
    await open();
    list(pending: [goneForAll]);
    await kept.save();
    expect(kept.isDeleted('club1'), isTrue);
    expect(Directory('${dir.path}/chat_kept_rooms').listSync(), hasLength(1));
  });

  test('turning it off wipes the phone', () async {
    list(joined: [club]);
    history([said(1)]);
    await kept.save();
    prefs.setKeepDeletedRooms(false);
    await kept.save();
    expect(Directory('${dir.path}/chat_kept_rooms').existsSync(), isFalse);
    history([said(1), said(2)]);
    list(pending: [goneForAll]);
    expect(kept.deleted, isEmpty);
  });

  test('keeps the newest messages', () {
    final old = [for (var i = 0; i < ChatKeptRoom.maxMessages; i++) said(i)];
    final merged = keptMessages(old, [said(199), said(500)]);
    expect(merged, hasLength(ChatKeptRoom.maxMessages));
    expect((merged.first.id, merged.last.id), ('m1', 'm500'));

    final joins = [for (var i = 1; i <= ChatKeptRoom.maxMessages; i++) said(i, system: true)];
    final busy = keptMessages([said(0)], joins);
    expect(busy, hasLength(ChatKeptRoom.maxMessages));
    expect((busy[0].id, busy[1].id), ('m0', 'm2'));
  });

  test('a room look travels in the backup without its picture', () {
    prefs
      ..setRoomLook('club1', const ChatRoomLook(icon: 'tools', color: '#1e88e5', photo: 'a.png'))
      ..setRoomLook('faction', const ChatRoomLook(photo: 'b.png'));
    final back = ChatBackup.parse(ChatBackup.export(prefs, DateTime(2026))).roomLooks!;
    expect(back.keys, ['club1']);
    expect(back['club1']!.toJson(), {'icon': 'tools', 'color': '#1e88e5'});

    for (final replace in [true, false]) {
      final target = ChatPrefs()..setRoomLook('club1', const ChatRoomLook(color: '#e53935', photo: 'mine.png'));
      target.applyBackup(ChatBackup.parse(ChatBackup.export(prefs, DateTime(2026))), replace: replace);
      expect(target.lookOf('club1').photo, 'mine.png');
    }
  });

  test('a picture is cut to its center square', () async {
    final recorder = ui.PictureRecorder();
    ui.Canvas(recorder)
      ..drawColor(const ui.Color(0xFFFF0000), ui.BlendMode.src)
      ..drawRect(const ui.Rect.fromLTWH(300, 0, 300, 300), ui.Paint()..color = const ui.Color(0xFF0000FF));
    final wide = await recorder.endRecording().toImage(900, 300);
    final png = (await wide.toByteData(format: ui.ImageByteFormat.png))!.buffer.asUint8List();
    final small = (await (await ui.instantiateImageCodec(await squarePng(png, side: 64))).getNextFrame()).image;
    expect((small.width, small.height), (64, 64));
    final pixels = (await small.toByteData())!;
    for (final at in [(2, 32), (32, 32), (61, 32)]) {
      final i = (at.$2 * 64 + at.$1) * 4;
      expect([pixels.getUint8(i), pixels.getUint8(i + 2)], [lessThan(60), greaterThan(190)], reason: '$at');
    }
  });

  test('an unreadable picture is refused', () async {
    expect(await ChatRoomPhotos(locate: () async => dir).add(Uint8List.fromList([1, 2, 3])), isNull);
  });
}

class _OpenCalls extends ChatRoomCalls {
  final List<String> dismissed = [];

  @override
  bool get available => true;

  @override
  Future<ChatRoomResult<void>> leave(String roomId, {String? confirm}) async => const ChatRoomResult.ok();

  @override
  Future<ChatRoomResult<ChatRoom>> join(String roomId) async => const ChatRoomResult.ok();

  @override
  Future<ChatRoomResult<void>> dismiss(String roomId) async {
    dismissed.add(roomId);
    return const ChatRoomResult.ok();
  }
}

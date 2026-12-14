import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:torn_chat_ui/models/chat_inbox_snapshot.dart';
import 'package:torn_chat_ui/models/chat_models.dart';
import 'package:torn_chat_ui/models/chat_room_line.dart';
import 'package:torn_chat_ui/providers/chat_prefs.dart';
import 'package:torn_chat_ui/widgets/chat_room_log.dart';
import 'package:torn_chat_ui/widgets/chat_scope.dart';
import 'package:torn_chat_ui/widgets/chat_theme.dart';

import 'chat_fakes.dart';

const _club = ChatRoom(id: 'club1', name: 'Club', type: ChatRoomType.custom);
const _ann = ChatUser(id: 3, name: 'Ann');
const _bob = ChatUser(id: 4, name: 'Bob');

ChatMessage _line(int n, String text, {List<ChatUser> people = const [_ann], bool joins = false, bool system = true}) =>
    ChatMessage(
      id: 'm$n',
      roomId: 'club1',
      sender: _ann,
      content: text,
      createdAt: DateTime(2026, 12, 15, 10, n),
      isSystem: system,
      people: people,
      isJoinOrLeave: joins,
    );

void main() {
  test('names are split in the order they are written', () {
    final both = _line(
      1,
      'Bob made Bobby an operator',
      people: const [
        _bob,
        ChatUser(id: 5, name: 'Bobby'),
      ],
    );
    expect(chatRoomLineParts(both).map((p) => (p.$1, p.$2?.id)), [
      ('Bob', 4),
      (' made ', null),
      ('Bobby', 5),
      (' an operator', null),
    ]);
    expect(chatRoomLineParts(_line(1, 'Room renamed')).map((p) => p.$1), ['Room renamed']);
  });

  test('a stored line keeps its players', () {
    final line = _line(1, 'Ann joined the room', joins: true);
    final back = ChatInboxSnapshot.messageFromJson('club1', ChatInboxSnapshot.messageToJson(line, line.content))!;
    expect(back.isJoinOrLeave, isTrue);
    expect(back.people.single.id, 3);
  });

  group('room', () {
    late FakeChatSource source;

    setUp(() {
      SharedPreferences.setMockInitialValues({});
      source = FakeChatSource();
      resetTestChat(ChatRuntime(apiHost: FakeChatApiHost(), platformHost: FakeChatPlatformHost(), source: source));
      chatRuntime().controller;
      source.emit(const ChatReadyEvent(1, myName: 'Me'));
      source.emit(const ChatRoomsEvent([_club]));
    });

    tearDown(resetTestChat);

    void history(List<ChatMessage> lines, {bool hasOlder = false}) =>
        source.emit(ChatHistoryEvent('club1', lines, hasOlder: hasOlder, isOlderPage: false));

    test('hidden joins leave the room and its preview', () {
      final chat = chatRuntime().controller;
      history([_line(1, 'hi', system: false), _line(2, 'Ann made Bob an operator'), _line(3, 'Ann left', joins: true)]);
      expect(chat.visibleMessagesFor('club1').length, 3);
      chatRuntime().prefs.setShowJoins(false);
      expect(chat.visibleMessagesFor('club1').map((m) => m.id), ['m1', 'm2']);
      expect(chat.lastMessageIn('club1')?.id, 'm2');
    });

    test('the unread mark skips room lines', () {
      final chat = chatRuntime().controller;
      source.emit(const ChatUnreadEvent({'club1': 2}));
      chat.openConversation('club1');
      history([
        _line(1, 'old', system: false),
        _line(2, 'one', system: false),
        _line(3, 'two', system: false),
        _line(4, 'Ann left', joins: true),
        _line(5, 'Ann joined the room', joins: true),
      ]);
      expect(chat.firstUnreadId('club1'), 'm2');
    });

    test('a room can leave the shared place and go back', () {
      final prefs = chatRuntime().prefs..setRoomPlacement('custom', ChatGlobalsPlacement.top);
      expect(prefs.placementOfRoom(_club), ChatGlobalsPlacement.top);
      prefs.setRoomPlacement('club1', ChatGlobalsPlacement.tab);
      expect(prefs.placementOfRoom(_club), ChatGlobalsPlacement.tab);
      prefs.setRoomPlacement('club1', null);
      expect(prefs.placementOfRoom(_club), ChatGlobalsPlacement.top);
    });

    testWidgets('the log lists room lines newest first', (tester) async {
      chatRuntime().prefs.setShowJoins(false);
      history([
        _line(1, 'Ann joined the room', joins: true),
        _line(2, 'hello', system: false),
        _line(3, 'Ann made Bob an operator'),
      ]);
      await tester.pumpWidget(
        MaterialApp(
          home: ChatTheme(
            child: Builder(
              builder: (context) =>
                  TextButton(onPressed: () => showChatRoomLog(context, _club), child: const Text('log')),
            ),
          ),
        ),
      );
      await tester.tap(find.text('log'));
      await tester.pumpAndSettle();
      final lines = tester.widgetList<ChatRoomLineText>(find.byType(ChatRoomLineText)).map((l) => l.message.id);
      expect(lines, ['m3', 'm1']);
      });

    testWidgets('the log waits for the older page', (tester) async {
      history([_line(5, 'hello', system: false)], hasOlder: true);
      await tester.pumpWidget(
        MaterialApp(
          home: ChatTheme(
            child: Builder(
              builder: (context) =>
                  TextButton(onPressed: () => showChatRoomLog(context, _club), child: const Text('log')),
            ),
          ),
        ),
      );
      await tester.tap(find.text('log'));
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pump(const Duration(milliseconds: 400));
      source.emit(
        ChatHistoryEvent('club1', [_line(1, 'Ann joined the room', joins: true)], hasOlder: false, isOlderPage: true),
      );
      await tester.pumpAndSettle();
      expect(source.calls.where((c) => c == 'loadOlder club1').length, 1);
      expect(find.byType(ChatRoomLineText), findsOneWidget);
    });
  });
}

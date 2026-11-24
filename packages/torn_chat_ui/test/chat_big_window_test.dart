import 'dart:async';
import 'dart:math' as math;

import 'package:bot_toast/bot_toast.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:torn_chat_core/split_side.dart';
import 'package:torn_chat_ui/models/chat_models.dart';
import 'package:torn_chat_ui/models/chat_window_frame.dart';
import 'package:torn_chat_ui/pages/chat_conversation_page.dart';
import 'package:torn_chat_ui/pages/chat_page.dart';
import 'package:torn_chat_ui/pages/chat_search_page.dart';
import 'package:torn_chat_ui/pages/chat_settings_page.dart';
import 'package:torn_chat_ui/providers/chat_prefs.dart';
import 'package:torn_chat_ui/widgets/chat_big_window.dart';
import 'package:torn_chat_ui/widgets/chat_icon_menu.dart';
import 'package:torn_chat_ui/widgets/chat_overlay.dart';
import 'package:torn_chat_ui/widgets/chat_slot_sheet.dart';
import 'package:torn_chat_ui/widgets/chat_status_sheet.dart';
import 'package:torn_chat_ui/widgets/chat_windows.dart';
import 'package:torn_chat_ui/widgets/chat_scope.dart';

import 'chat_fakes.dart';

Future<GlobalKey<NavigatorState>> _pumpApp(WidgetTester tester, {Widget home = const Scaffold()}) async {
  final key = GlobalKey<NavigatorState>();
  await tester.pumpWidget(
    MaterialApp(
      navigatorKey: key,
      navigatorObservers: [BotToastNavigatorObserver(), chatRuntime().windows.rootWatch],
      builder: (context, child) => Stack(
        children: [
          BotToastInit()(context, child),
          ChatOverlay(navigatorKey: key),
        ],
      ),
      home: home,
    ),
  );
  await tester.pump(const Duration(milliseconds: 400));
  return key;
}

Future<void> _settle(WidgetTester tester) => tester.pump(const Duration(milliseconds: 400));

Finder get _bigWindowView => find.byType(ChatBigWindowView);

List<String> _minimizedRooms() => chatRuntime().windows.minimized.value.map((m) => m.roomId).toList();

FakeChatPlatformHost get _host => chatRuntime().platformHost as FakeChatPlatformHost;

void main() {
  useTempPathProvider();

  void setDefaults() {
    SharedPreferences.setMockInitialValues({});
    chatRuntime().prefs
      ..introSeen = true
      ..inAppEnabled = true
      ..chosenLauncher = ChatLauncher.bubble
      ..launcherTap = ChatLauncherTap.full
      ..ticker = true
      ..bubbleSpot = []
      ..windows = []
      ..bigWindow = []
      ..drafts = {}
      ..markedUnread = {};
    chatRuntime().session.keyValid.value = true;
    chatRuntime().windows.quickWindows.value = const [];
    chatRuntime().windows.minimized.value = const [];
    chatRuntime().windows.bigWindow.value = null;
    chatRuntime().windows.screenOpen.value = false;
  }

  setUp(() {
    resetTestChat(fakeChatRuntime());
    setDefaults();
  });

  tearDown(() {
    chatRuntime().windows.quickWindows.value = const [];
    chatRuntime().windows.minimized.value = const [];
    chatRuntime().windows.bigWindow.value = null;
    resetTestChat();
  });

  group('room in one place', () {
    test('the big window takes a room from its small one', () {
      chatRuntime().windows.openQuickWindow('dm:1');
      chatRuntime().windows.openQuickWindow('dm:2');
      chatRuntime().prefs.setDraft('dm:2', 'half a message');

      chatRuntime().windows.openBigWindow();
      chatRuntime().windows.setBigWindowRoom('dm:1');
      expect(chatRuntime().windows.quickWindows.value, ['dm:2']);
      expect(chatRuntime().windows.bigWindow.value?.roomId, 'dm:1');

      chatRuntime().windows.setBigWindowRoom('dm:2');
      expect(chatRuntime().windows.quickWindows.value, isEmpty);
      expect(_minimizedRooms(), ['dm:2']);
      expect(chatRuntime().windows.bigWindow.value?.roomId, 'dm:2');
    });

    test('a small window takes the room back and the big one returns to the list', () {
      chatRuntime().windows.openBigWindow();
      chatRuntime().windows.setBigWindowRoom('dm:1');
      chatRuntime().windows.openQuickWindow('dm:1');
      expect(chatRuntime().windows.bigWindow.value?.roomId, isNull);
      expect(chatRuntime().windows.quickWindows.value, ['dm:1']);

      chatRuntime().windows.setBigWindowRoom('faction');
      chatRuntime().windows.openQuickWindow('dm:3');
      expect(chatRuntime().windows.bigWindow.value?.roomId, 'faction');

      chatRuntime().windows.swapQuickWindow('dm:3', 'faction');
      expect(chatRuntime().windows.bigWindow.value?.roomId, isNull);
    });

    test('a minimized big window gives the room up too', () {
      chatRuntime().windows.openBigWindow();
      chatRuntime().windows.setBigWindowRoom('dm:1');
      chatRuntime().windows.minimizeBigWindow();
      chatRuntime().windows.openQuickWindow('dm:1');
      chatRuntime().windows.restoreBigWindow();
      expect(chatRuntime().windows.bigWindow.value?.roomId, isNull);
      expect(chatRuntime().windows.bigWindow.value?.minimized, isFalse);
    });

    test('popping out leaves the list behind', () {
      chatRuntime().windows.openBigWindow();
      chatRuntime().windows.setBigWindowRoom('dm:5');
      chatRuntime().windows.popOutBigWindow();
      expect(chatRuntime().windows.quickWindows.value, ['dm:5']);
      expect(chatRuntime().windows.bigWindow.value?.roomId, isNull);
      expect(chatRuntime().windows.bigWindowShown, isTrue);
    });

    testWidgets('a room that is gone sends the big window to the list', (tester) async {
      await _pumpApp(tester);
      chatRuntime().windows.openBigWindow();
      chatRuntime().windows.setBigWindowRoom('poker');
      chatRuntime().session.onRoomGone(const ChatRoom(id: 'poker', name: 'Poker'));
      await tester.pump(const Duration(seconds: 4));
      expect(chatRuntime().windows.bigWindow.value?.roomId, isNull);
      expect(chatRuntime().windows.bigWindowShown, isTrue);
    });
  });

  group('back and split screen', () {
    testWidgets('back goes to the list, then minimizes, then leaves the window alone', (tester) async {
      final key = await _pumpApp(tester, home: const Scaffold(body: Text('home')));
      key.currentState!.push(MaterialPageRoute<void>(builder: (_) => const Scaffold(body: Text('second'))));
      await _settle(tester);
      await _settle(tester);
      chatRuntime().windows.openBigWindow();
      chatRuntime().windows.setBigWindowRoom('global');
      await _settle(tester);

      await tester.binding.handlePopRoute();
      await _settle(tester);
      expect(chatRuntime().windows.bigWindow.value?.roomId, isNull);
      expect(chatRuntime().windows.bigWindowShown, isTrue);

      await tester.binding.handlePopRoute();
      await _settle(tester);
      expect(chatRuntime().windows.bigWindow.value?.minimized, isTrue);
      expect(find.text('second'), findsOneWidget);

      await tester.binding.handlePopRoute();
      for (var i = 0; i < 4; i++) {
        await _settle(tester);
      }
      expect(find.text('second'), findsNothing);
      expect(chatRuntime().windows.bigWindow.value?.minimized, isTrue);
    });

    testWidgets('the window opens in the panel it was asked for', (tester) async {
      await _pumpApp(tester);
      const divider = Rect.fromLTWH(396, 0, 8, 600);
      _host.splitDivider.value = divider;
      chatRuntime().windows.openBigWindow(side: SplitSide.right);
      await _settle(tester);
      expect(tester.getRect(_bigWindowView).left, greaterThanOrEqualTo(divider.right));

      chatRuntime().windows.closeBigWindow();
      await _settle(tester);
      chatRuntime().windows.openBigWindow(side: SplitSide.left);
      await _settle(tester);
      expect(tester.getRect(_bigWindowView).right, lessThanOrEqualTo(divider.left));
    });
  });

  group('cap and order', () {
    test('the big window does not count for the three small ones', () {
      chatRuntime().windows.openBigWindow();
      for (final room in ['dm:1', 'dm:2', 'dm:3']) {
        chatRuntime().windows.openQuickWindow(room);
      }
      expect(chatRuntime().windows.quickWindows.value, ['dm:1', 'dm:2', 'dm:3']);
      expect(chatRuntime().windows.minimized.value, isEmpty);
      chatRuntime().windows.openQuickWindow('dm:4');
      expect(chatRuntime().windows.quickWindows.value, ['dm:2', 'dm:3', 'dm:4']);
      expect(_minimizedRooms(), ['dm:1']);
      expect(chatRuntime().windows.bigWindowShown, isTrue);
    });

    test('a restored window goes in front', () {
      chatRuntime().windows.openQuickWindow('a');
      chatRuntime().windows.openBigWindow();
      expect(chatRuntime().windows.stackOrder, ['a', ChatWindows.bigWindowId]);
      chatRuntime().windows.minimizeQuickWindow('a');
      chatRuntime().windows.openQuickWindow('a');
      expect(chatRuntime().windows.stackOrder, [ChatWindows.bigWindowId, 'a']);
    });

    test('touching a window puts it in front, the other keeps its place', () {
      chatRuntime().windows.openQuickWindow('a');
      chatRuntime().windows.openQuickWindow('b');
      chatRuntime().windows.openBigWindow();
      expect(chatRuntime().windows.stackOrder, ['a', 'b', ChatWindows.bigWindowId]);

      chatRuntime().windows.focusQuickWindow('a');
      expect(chatRuntime().windows.stackOrder, ['b', ChatWindows.bigWindowId, 'a']);

      chatRuntime().windows.focusBigWindow();
      expect(chatRuntime().windows.stackOrder, ['b', 'a', ChatWindows.bigWindowId]);

      chatRuntime().windows.openQuickWindow('c');
      expect(chatRuntime().windows.stackOrder, ['b', 'a', ChatWindows.bigWindowId, 'c']);

      chatRuntime().windows.focusQuickWindow('b');
      expect(chatRuntime().windows.stackOrder, ['a', ChatWindows.bigWindowId, 'c', 'b']);
    });

    test('a small window already last still passes the big one', () {
      chatRuntime().windows.openQuickWindow('a');
      chatRuntime().windows.openBigWindow();
      expect(chatRuntime().windows.stackOrder.last, ChatWindows.bigWindowId);
      chatRuntime().windows.focusQuickWindow('a');
      expect(chatRuntime().windows.stackOrder, [ChatWindows.bigWindowId, 'a']);
    });

    test('a minimized big window is not in the stack', () {
      chatRuntime().windows.openQuickWindow('a');
      chatRuntime().windows.openBigWindow();
      chatRuntime().windows.minimizeBigWindow();
      expect(chatRuntime().windows.stackOrder, ['a']);
      chatRuntime().windows.restoreBigWindow();
      expect(chatRuntime().windows.stackOrder, ['a', ChatWindows.bigWindowId]);
    });

    test('hiding the small windows folds the big one too', () {
      chatRuntime().windows.openQuickWindow('a');
      chatRuntime().windows.openBigWindow();
      chatRuntime().windows.setBigWindowRoom('dm:9');
      chatRuntime().windows.hideQuickWindows();
      expect(chatRuntime().windows.bigWindow.value?.minimized, isTrue);
      expect(chatRuntime().windows.bigWindow.value?.roomId, 'dm:9');
      expect(chatRuntime().windows.quickWindows.value, isEmpty);
    });
  });

  group('saved state', () {
    test('frame, state and room survive a round trip', () {
      const frame = Rect.fromLTWH(10, 20.5, 300, 400);
      final saved = ChatBigWindow.encode(const ChatBigWindow(roomId: 'dm:7'), frame);
      final back = ChatBigWindow.decode(saved);
      expect(back.frame, frame);
      expect(back.bigWindow?.roomId, 'dm:7');

      expect(ChatBigWindow.decode(ChatBigWindow.encode(null, frame)).bigWindow, isNull);
      expect(ChatBigWindow.decode(ChatBigWindow.encode(null, frame)).frame, frame);
      expect(ChatBigWindow.decode(const ['open', '']).bigWindow?.roomId, isNull);
      expect(ChatBigWindow.decode(const ['open', 'faction', 'x', '1', '2', '3']).frame, isNull);
      expect(ChatBigWindow.decode(const []).bigWindow, isNull);
    });

    test('it comes back as a bubble and never as a room', () {
      chatRuntime().prefs.bigWindow = ChatBigWindow.encode(
        const ChatBigWindow(roomId: 'dm:7'),
        const Rect.fromLTWH(0, 0, 300, 400),
      );
      chatRuntime().windows.loadBigWindow();
      expect(chatRuntime().windows.bigWindow.value?.minimized, isTrue);
      expect(chatRuntime().windows.bigWindow.value?.roomId, 'dm:7');
      expect(chatRuntime().windows.quickWindows.value, isEmpty);
      expect(chatRuntime().windows.minimized.value, isEmpty);
      expect(chatRuntime().prefs.windows, isEmpty);

      chatRuntime().prefs.bigWindow = ChatBigWindow.encode(null, const Rect.fromLTWH(0, 0, 300, 400));
      chatRuntime().windows.loadBigWindow();
      expect(chatRuntime().windows.bigWindow.value, isNull);
    });
  });

  group('window', () {
    testWidgets('full screen fills the area and gives the frame back', (tester) async {
      await _pumpApp(tester);
      chatRuntime().windows.openBigWindow();
      await _settle(tester);
      expect(_bigWindowView, findsOneWidget);
      final frame = tester.getRect(_bigWindowView);
      expect(frame.width, greaterThanOrEqualTo(280));
      expect(frame.height, greaterThanOrEqualTo(360));

      await tester.tap(find.byTooltip('More'));
      await _settle(tester);
      await _settle(tester);
      await tester.tap(find.text('Maximize window'));
      await _settle(tester);
      final full = tester.getRect(_bigWindowView);
      expect(full.width, greaterThan(frame.width));
      expect(full.height, greaterThan(frame.height));

      await tester.tap(find.byTooltip('More'));
      await _settle(tester);
      await _settle(tester);
      await tester.tap(find.text('Restore window size'));
      await _settle(tester);
      expect(tester.getRect(_bigWindowView), frame);
    });

    testWidgets('Chat settings from More minimizes the window', (tester) async {
      await _pumpApp(tester);
      chatRuntime().windows.openBigWindow();
      await _settle(tester);
      await tester.tap(find.byTooltip('More'));
      await _settle(tester);
      await _settle(tester);
      await tester.tap(find.text('Chat settings'));
      await tester.pump(const Duration(seconds: 1));
      await tester.pump(const Duration(seconds: 1));
      expect(find.byType(ChatSettingsPage), findsOneWidget);
      expect(chatRuntime().windows.bigWindow.value?.minimized, isTrue);
    });

    testWidgets('over a rising keyboard it shrinks in place and gets its size back', (tester) async {
      const dpr = 2.625;
      tester.view.physicalSize = const Size(1080, 2424);
      tester.view.devicePixelRatio = dpr;
      addTearDown(tester.view.reset);
      await _pumpApp(tester);
      chatRuntime().windows.openBigWindow();
      await _settle(tester);
      final window = tester.state(_bigWindowView);
      final frame = tester.getRect(_bigWindowView);
      final saved = [...chatRuntime().prefs.bigWindow];
      final screen = tester.view.physicalSize.height / dpr;

      for (var inset = 0.0; inset <= 500; inset += 20) {
        tester.view.viewInsets = FakeViewPadding(bottom: inset * dpr);
        await tester.pump(const Duration(milliseconds: 16));
        final rect = tester.getRect(_bigWindowView);
        expect(rect.top, frame.top);
        expect(rect.bottom, moreOrLessEquals(math.min(frame.bottom, screen - inset - 12)));
        expect(rect.width, frame.width);
      }

      tester.view.viewInsets = FakeViewPadding.zero;
      await _settle(tester);
      expect(tester.getRect(_bigWindowView), frame);
      expect(tester.state(_bigWindowView), same(window));
      expect(chatRuntime().prefs.bigWindow, saved);
    });

    testWidgets('dragged or resized over a keyboard it keeps the saved size', (tester) async {
      const dpr = 2.625;
      tester.view.physicalSize = const Size(1080, 2424);
      tester.view.devicePixelRatio = dpr;
      addTearDown(tester.view.reset);
      await _pumpApp(tester);
      chatRuntime().windows.openBigWindow();
      await _settle(tester);
      final frame = tester.getRect(_bigWindowView);
      double savedHeight() => double.parse(chatRuntime().prefs.bigWindow[5]);

      tester.view.viewInsets = const FakeViewPadding(bottom: 400 * dpr);
      await _settle(tester);
      final shrunk = tester.getRect(_bigWindowView);
      expect(shrunk.height, lessThan(frame.height));

      final drag = await tester.startGesture(shrunk.topLeft + const Offset(40, 20));
      await drag.moveBy(const Offset(0, 30));
      await tester.pump();
      await drag.moveBy(const Offset(0, 30));
      await tester.pump();
      expect(tester.getRect(_bigWindowView).top, moreOrLessEquals(shrunk.top + 60, epsilon: 20));
      await drag.moveBy(const Offset(0, -60));
      await drag.up();
      await _settle(tester);
      await _settle(tester);
      expect(savedHeight(), frame.height);

      await tester.dragFrom(tester.getRect(_bigWindowView).bottomRight - const Offset(8, 8), const Offset(0, -30));
      await _settle(tester);
      tester.view.viewInsets = FakeViewPadding.zero;
      await _settle(tester);
      expect(savedHeight(), moreOrLessEquals(frame.height - 30, epsilon: 20));
      expect(tester.getRect(_bigWindowView).height, savedHeight());
    });

    test('aboveKeyboard shrinks, rises, then fills', () {
      const room = Rect.fromLTRB(8, 16, 400, 400);
      const frame = Rect.fromLTWH(30, 200, 360, 520);
      expect(chatWindowAboveKeyboard(frame, room), const Rect.fromLTRB(30, 150, 390, 400));
      expect(
        chatWindowAboveKeyboard(frame, const Rect.fromLTRB(8, 16, 400, 216)),
        const Rect.fromLTRB(30, 16, 390, 216),
      );
      expect(
        chatWindowAboveKeyboard(const Rect.fromLTWH(30, 100, 360, 260), room),
        const Rect.fromLTWH(30, 100, 360, 260),
      );
    });

    testWidgets('it moves and keeps a size fit for a list', (tester) async {
      await _pumpApp(tester);
      chatRuntime().windows.openBigWindow();
      await _settle(tester);
      final frame = tester.getRect(_bigWindowView);

      await tester.dragFrom(frame.bottomRight - const Offset(8, 8), const Offset(-400, -400));
      await _settle(tester);
      final small = tester.getRect(_bigWindowView);
      expect(small.width, 280);
      expect(small.height, 360);

      await tester.dragFrom(small.topLeft + const Offset(40, 20), const Offset(30, 20));
      await _settle(tester);
      expect(tester.getRect(_bigWindowView).topLeft, small.topLeft + const Offset(30, 20));
    });

    testWidgets('minimized, it waits as a bubble and comes back', (tester) async {
      chatRuntime().prefs.chosenLauncher = ChatLauncher.browser;
      await _pumpApp(tester);
      chatRuntime().windows.openBigWindow();
      chatRuntime().windows.setBigWindowRoom('global');
      chatRuntime().windows.toggleBigWindowFull();
      await _settle(tester);
      expect(find.byType(ChatConversationPage), findsOneWidget);
      final full = tester.getRect(_bigWindowView);

      await tester.tap(find.byTooltip('Minimize'));
      await _settle(tester);
      expect(_bigWindowView, findsNothing);
      final bubble = find.byKey(const ValueKey('mini:${ChatWindows.bigWindowId}'));
      expect(bubble, findsOneWidget);
      expect(chatRuntime().windows.bigWindow.value?.roomId, 'global');

      await tester.tap(bubble);
      await _settle(tester);
      expect(find.byType(ChatConversationPage), findsOneWidget);
      expect(tester.getRect(_bigWindowView), full);
      expect(bubble, findsNothing);
    });

    testWidgets('with the bubble launcher, the bubble holds it and brings it back', (tester) async {
      await _pumpApp(tester);
      chatRuntime().windows.openBigWindow();
      chatRuntime().windows.setBigWindowRoom('global');
      await _settle(tester);
      expect(find.byIcon(Icons.web_asset_rounded), findsNothing);

      chatRuntime().windows.minimizeBigWindow();
      await _settle(tester);
      expect(_bigWindowView, findsNothing);
      expect(find.byKey(const ValueKey('mini:${ChatWindows.bigWindowId}')), findsNothing);
      expect(find.byIcon(Icons.forum_rounded), findsOneWidget);
      expect(find.byIcon(Icons.web_asset_rounded), findsOneWidget);

      await tester.tap(find.byIcon(Icons.forum_rounded));
      await _settle(tester);
      expect(chatRuntime().windows.bigWindowHolds('global'), isTrue);
      expect(_bigWindowView, findsOneWidget);
      expect(find.byIcon(Icons.web_asset_rounded), findsNothing);
    });

    testWidgets('pop out hands the room to a small window and the list returns', (tester) async {
      await _pumpApp(tester);
      chatRuntime().windows.openBigWindow();
      chatRuntime().windows.setBigWindowRoom('global');
      await _settle(tester);

      await tester.tap(find.byTooltip('Open in a small window'));
      await _settle(tester);
      expect(chatRuntime().windows.quickWindows.value, ['global']);
      expect(find.byType(ChatConversationPage), findsNothing);
      expect(_bigWindowView, findsOneWidget);
    });

    testWidgets('paused, it waits in the notice and X closes it', (tester) async {
      await _pumpApp(tester);
      chatRuntime().windows.openBigWindow();
      await _settle(tester);
      _host.browserTabMissing.value = true;
      await _settle(tester);
      expect(_bigWindowView, findsNothing);
      expect(find.text('Chat paused'), findsOneWidget);

      _host.browserTabMissing.value = false;
      await _settle(tester);
      expect(_bigWindowView, findsOneWidget);
      expect(find.text('Chat paused'), findsNothing);

      _host.browserTabMissing.value = true;
      await _settle(tester);
      await tester.tap(find.byTooltip('Close chat windows'));
      await _settle(tester);
      expect(chatRuntime().windows.bigWindow.value, isNull);
      _host.browserTabMissing.value = false;
      await _settle(tester);
      expect(_bigWindowView, findsNothing);
    });

    testWidgets('the status sheet from the window closes the keyboard', (tester) async {
      resetTestChat(fakeChatRuntime());
      setDefaults();
      final typing = FocusNode();
      addTearDown(typing.dispose);
      await _pumpApp(tester, home: Scaffold(body: TextField(focusNode: typing, autofocus: true)));
      chatRuntime().windows.openBigWindow();
      await _settle(tester);
      expect(typing.hasFocus, isTrue);

      unawaited(showChatStatusSheet(tester.element(_bigWindowView), (_) {}));
      await _settle(tester);
      expect(find.text('Insert my status'), findsOneWidget);
      expect(typing.hasFocus, isFalse);
    });

    testWidgets('a sheet with its own field keeps the keyboard', (tester) async {
      await _pumpApp(tester, home: const Scaffold(body: TextField(autofocus: true)));
      chatRuntime().windows.openBigWindow();
      await _settle(tester);

      unawaited(showChatSlotSheet(tester.element(_bigWindowView), 'Hi {name}', const {}, const ['name']));
      await _settle(tester);
      final field = tester.widget<EditableText>(
        find.descendant(of: find.byType(ChatSlotSheet), matching: find.byType(EditableText)),
      );
      expect(field.focusNode.hasFocus, isTrue);
    });
  });

  group('page and window', () {
    testWidgets('opening the page folds the window and the window closes the page', (tester) async {
      final key = await _pumpApp(tester);
      chatRuntime().windows.openBigWindow();
      chatRuntime().windows.setBigWindowRoom('global');
      await _settle(tester);

      unawaited(chatRuntime().windows.open(key.currentState!));
      await tester.pump(const Duration(seconds: 1));
      await tester.pump(const Duration(seconds: 1));
      expect(chatRuntime().windows.screenOpen.value, isTrue);
      expect(find.byType(ChatPage), findsOneWidget);
      expect(chatRuntime().windows.bigWindow.value?.minimized, isTrue);
      expect(_bigWindowView, findsNothing);

      chatRuntime().windows.openBigWindow();
      await tester.pump(const Duration(seconds: 1));
      await tester.pump(const Duration(seconds: 1));
      expect(find.byType(ChatPage), findsNothing);
      expect(chatRuntime().windows.screenOpen.value, isFalse);
      expect(chatRuntime().windows.bigWindowShown, isTrue);
      expect(_bigWindowView, findsOneWidget);
    });
  });

  group('browser icon', () {
    final icon = Scaffold(
      appBar: AppBar(
        actions: [
          ChatIconButton(
            color: Colors.white,
            hiddenInTab: false,
            hiddenEverywhere: false,
            onHideInTab: (_) {},
            onHideEverywhere: (_) {},
          ),
        ],
      ),
    );

    testWidgets('a tap opens what the setting says', (tester) async {
      chatRuntime().prefs.launcherTap = ChatLauncherTap.window;
      await _pumpApp(tester, home: icon);
      await tester.tap(find.byType(ChatIconButton));
      await _settle(tester);
      expect(_bigWindowView, findsOneWidget);
      expect(chatRuntime().windows.screenOpen.value, isFalse);
      await tester.tap(find.byType(ChatIconButton));
      await _settle(tester);
      expect(chatRuntime().windows.bigWindow.value, isNull);

      chatRuntime().prefs.launcherTap = ChatLauncherTap.full;
      await tester.tap(find.byType(ChatIconButton));
      await tester.pump(const Duration(seconds: 1));
      await tester.pump(const Duration(seconds: 1));
      expect(find.byType(ChatPage), findsOneWidget);
      expect(_bigWindowView, findsNothing);
    });

    testWidgets('paused, a tap opens the window and the notice shows', (tester) async {
      chatRuntime().prefs.launcherTap = ChatLauncherTap.window;
      await _pumpApp(tester, home: icon);
      _host.browserTabMissing.value = true;
      await _settle(tester);
      await tester.tap(find.byType(ChatIconButton));
      await _settle(tester);
      expect(chatRuntime().windows.bigWindowShown, isTrue);
      expect(_bigWindowView, findsNothing);
      expect(find.text('Chat paused'), findsOneWidget);
    });

    for (final perTab in [true, false]) {
      testWidgets('the menu ${perTab ? 'offers' : 'leaves out'} hiding in this tab', (tester) async {
        _host.webChatPerTab = perTab;
        await _pumpApp(
          tester,
          home: Scaffold(
            appBar: AppBar(
              actions: [
                ChatIconButton(
                  color: Colors.white,
                  hiddenInTab: false,
                  hiddenEverywhere: false,
                  onHideInTab: (_) {},
                  onHideEverywhere: (_) {},
                ),
              ],
            ),
          ),
        );
        await tester.longPress(find.byType(ChatIconButton));
        await _settle(tester);
        final shown = perTab ? findsOneWidget : findsNothing;
        expect(find.text('Hide chat in this tab'), shown);
        expect(find.text('Double tap'), shown);
        expect(find.text('Hide chat in every tab'), findsOneWidget);
      });
    }

    testWidgets('the long press menu opens the window, the page and the settings', (tester) async {
      await _pumpApp(tester, home: icon);
      await tester.longPress(find.byType(ChatIconButton));
      await _settle(tester);
      await tester.tap(find.text('Window'));
      await _settle(tester);
      expect(_bigWindowView, findsOneWidget);

      chatRuntime().windows.closeBigWindow();
      await tester.longPress(find.byType(ChatIconButton));
      await _settle(tester);
      await tester.tap(find.text('Chat settings'));
      await tester.pump(const Duration(seconds: 1));
      await tester.pump(const Duration(seconds: 1));
      expect(find.byType(ChatSettingsPage), findsOneWidget);
      await tester.pageBack();
      await _settle(tester);
      await _settle(tester);

      await tester.longPress(find.byType(ChatIconButton));
      await _settle(tester);
      await tester.tap(find.text('Full chat'));
      await tester.pump(const Duration(seconds: 1));
      await tester.pump(const Duration(seconds: 1));
      expect(chatRuntime().windows.screenOpen.value, isTrue);
      expect(find.byType(ChatPage), findsOneWidget);
    });
  });

  group('saved', () {
    testWidgets('leaving for the saved search closes the window', (tester) async {
      await _pumpApp(tester);
      chatRuntime().windows.openBigWindow();
      await _settle(tester);

      chatRuntime().windows.expandBigWindow(saved: true);
      await tester.pump(const Duration(seconds: 1));
      await tester.pump(const Duration(seconds: 1));
      await tester.pump(const Duration(seconds: 1));
      expect(chatRuntime().windows.bigWindow.value, isNull);
      expect(find.byType(ChatPage), findsOneWidget);
      expect(find.byType(ChatSearchPage, skipOffstage: false), findsOneWidget);
    });
  });

  testWidgets('a small window over the full chat opens its room when expanded', (tester) async {
    final key = await _pumpApp(tester);
    unawaited(chatRuntime().windows.open(key.currentState!));
    await _settle(tester);
    chatRuntime().windows.openQuickWindow('dm:7');
    await _settle(tester);

    chatRuntime().windows.expandQuickWindow('dm:7');
    for (var i = 0; i < 3; i++) {
      await _settle(tester);
    }
    expect(chatRuntime().windows.quickWindows.value, isEmpty);
    expect(find.byWidgetPredicate((w) => w is ChatConversationPage && w.roomId == 'dm:7'), findsOneWidget);
    expect(chatRuntime().controller.isOnScreen('dm:7'), isTrue);

    key.currentState!.popUntil((route) => route.isFirst);
    await _settle(tester);
  });

  testWidgets('chat with someone whose small window is over the full chat opens their room', (tester) async {
    final key = await _pumpApp(tester);
    unawaited(chatRuntime().windows.open(key.currentState!));
    await _settle(tester);
    chatRuntime().windows.openQuickWindow('dm:7');
    await _settle(tester);

    unawaited(chatRuntime().windows.openDm(const ChatUser(id: 7, name: 'Seven')));
    for (var i = 0; i < 3; i++) {
      await _settle(tester);
    }
    expect(chatRuntime().windows.quickWindows.value, isEmpty);
    expect(_minimizedRooms(), isNot(contains('dm:7')));
    expect(find.byWidgetPredicate((w) => w is ChatConversationPage && w.roomId == 'dm:7'), findsOneWidget);

    key.currentState!.popUntil((route) => route.isFirst);
    await _settle(tester);
  });
}

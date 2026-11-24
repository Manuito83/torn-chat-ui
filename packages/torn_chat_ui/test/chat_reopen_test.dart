import 'dart:async';

import 'package:bot_toast/bot_toast.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:torn_chat_ui/models/chat_window_frame.dart';
import 'package:torn_chat_ui/pages/chat_page.dart';
import 'package:torn_chat_ui/providers/chat_prefs.dart';
import 'package:torn_chat_ui/widgets/chat_overlay.dart';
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

Future<void> _closeAll(WidgetTester tester) async {
  chatRuntime().windows.closeQuickWindow();
  chatRuntime().windows.closeBigWindow();
  chatRuntime().windows.minimized.value = const [];
  await tester.pump();
  await tester.pump(const Duration(seconds: 21));
}

const _frame = Rect.fromLTWH(20, 40, 340, 440);

/// What a closed app left behind
void _leftOpen(List<String> onScreen, {List<String> windows = const [], String? bigRoom}) {
  chatRuntime().prefs
    ..onScreen = onScreen
    ..windows = [for (final id in windows) encodeChatWindow(id, _frame, ChatWindowSize.m)]
    ..bigWindow = onScreen.contains(ChatWindows.bigWindowId) || bigRoom != null
        ? ChatBigWindow.encode(ChatBigWindow(roomId: bigRoom), const Rect.fromLTWH(200, 40, 360, 520))
        : [];
}

void main() {
  useTempPathProvider();
  var ready = false;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    resetTestChat(fakeChatRuntime());
    chatRuntime().prefs
      ..introSeen = true
      ..inAppEnabled = true
      ..chosenLauncher = ChatLauncher.bubble
      ..launcherTap = ChatLauncherTap.full
      ..miniBubbles = true
      ..reopenChats = true
      ..onScreen = []
      ..windows = []
      ..bigWindow = []
      ..archived = {}
      ..ignored = {}
      ..drafts = {};
    ready = false;
    chatRuntime().sessionOk = () => ready;
    chatRuntime().session.keyValid.value = true;
    chatRuntime().windows.quickWindows.value = const [];
    chatRuntime().windows.minimized.value = const [];
    chatRuntime().windows.bigWindow.value = null;
    chatRuntime().windows.screenOpen.value = false;
  });

  tearDown(() {
    chatRuntime().windows.quickWindows.value = const [];
    chatRuntime().windows.minimized.value = const [];
    chatRuntime().windows.bigWindow.value = null;
    chatRuntime().sessionOk = () => true;
    chatRuntime().isUnlisted = (id) => chatRuntime().controller.isUnlisted(id);
    resetTestChat();
  });

  group('saved', () {
    test('saves open windows back to front', () {
      chatRuntime().windows.openQuickWindow('global');
      chatRuntime().windows.openBigWindow();
      chatRuntime().windows.setBigWindowRoom('dm:7');
      chatRuntime().windows.toggleBigWindowFull();
      chatRuntime().windows.openQuickWindow('faction');
      chatRuntime().windows.saveOnScreen();
      final back = ChatOnScreen.decode(chatRuntime().prefs.onScreen);
      expect(back.stack, ['global', ChatWindows.bigWindowId, 'faction']);
      expect(back.bigFull, isTrue);
      expect(back.page, isFalse);

      chatRuntime().windows.screenOpen.value = true;
      chatRuntime().windows.saveOnScreen();
      expect(ChatOnScreen.decode(chatRuntime().prefs.onScreen).page, isTrue);
      expect(ChatOnScreen.decode(chatRuntime().prefs.onScreen).pageRoom, isNull);
    });

    test('room ids with colons survive, junk is dropped', () {
      const shown = ChatOnScreen(stack: ['dm:7', ChatWindows.bigWindowId], page: true, pageRoom: 'dm:9');
      final back = ChatOnScreen.decode([...shown.encode(), '', ':other', 'dm:7']);
      expect(back.stack, ['dm:7', ChatWindows.bigWindowId]);
      expect(back.pageRoom, 'dm:9');
      expect(back.bigFull, isFalse);
      expect(ChatOnScreen.decode(const []).isEmpty, isTrue);
    });
  });

  group('reopen', () {
    testWidgets('off, open windows come back as bubbles only', (tester) async {
      chatRuntime().prefs.reopenChats = false;
      _leftOpen(['global', ChatWindows.bigWindowId], windows: ['global'], bigRoom: 'dm:7');
      await _pumpApp(tester);
      chatRuntime().windows.restoreWindows();
      ready = true;
      chatRuntime().windows.tryReopen();
      await tester.pump(const Duration(milliseconds: 400));
      expect(chatRuntime().windows.quickWindows.value, isEmpty);
      expect(chatRuntime().windows.bigWindow.value?.minimized, isTrue);
      expect(chatRuntime().windows.minimized.value.map((m) => m.roomId), ['global']);
    });

    testWidgets('bubbles while the chat connects, then windows as they were', (tester) async {
      _leftOpen(['global', ChatWindows.bigWindowId, 'dm:3'], windows: ['trade', 'global', 'dm:3'], bigRoom: 'dm:7');
      await _pumpApp(tester);
      chatRuntime().windows.restoreWindows();
      await tester.pump(const Duration(seconds: 5));
      expect(chatRuntime().windows.quickWindows.value, isEmpty);
      expect(chatRuntime().windows.minimized.value.map((m) => m.roomId), ['trade', 'global', 'dm:3']);

      ready = true;
      chatRuntime().windows.tryReopen();
      await tester.pump(const Duration(milliseconds: 400));
      expect(chatRuntime().windows.quickWindows.value, ['global', 'dm:3']);
      expect(chatRuntime().windows.stackOrder, ['global', ChatWindows.bigWindowId, 'dm:3']);
      expect(chatRuntime().windows.bigWindow.value?.roomId, 'dm:7');
      expect(chatRuntime().windows.minimized.value.map((m) => m.roomId), ['trade']);
      await _closeAll(tester);
    });

    testWidgets('past the wait it stays as bubbles and never opens late', (tester) async {
      _leftOpen(['global'], windows: ['global']);
      await _pumpApp(tester);
      chatRuntime().windows.restoreWindows();
      await tester.pump(const Duration(seconds: 21));
      ready = true;
      chatRuntime().windows.tryReopen();
      await tester.pump(const Duration(milliseconds: 400));
      expect(chatRuntime().windows.quickWindows.value, isEmpty);
      expect(chatRuntime().windows.minimized.value.map((m) => m.roomId), ['global']);
    });

    testWidgets('nothing is saved over it until the player changes something', (tester) async {
      _leftOpen(['global'], windows: ['global']);
      await _pumpApp(tester);
      chatRuntime().windows.restoreWindows();
      chatRuntime().windows.saveOnScreen();
      expect(chatRuntime().prefs.onScreen, ['global']);
      await tester.pump(const Duration(seconds: 21));
      chatRuntime().windows.saveOnScreen();
      expect(chatRuntime().prefs.onScreen, ['global']);

      chatRuntime().windows.openQuickWindow('dm:3');
      expect(chatRuntime().prefs.onScreen, ['dm:3']);
      await _closeAll(tester);
    });

    testWidgets('a room Torn no longer lists stays closed', (tester) async {
      chatRuntime().isUnlisted = (id) => id == 'poker';
      _leftOpen(['poker', 'global'], windows: ['poker', 'global']);
      await _pumpApp(tester);
      chatRuntime().windows.restoreWindows();
      ready = true;
      chatRuntime().windows.tryReopen();
      await tester.pump(const Duration(milliseconds: 400));
      expect(chatRuntime().windows.quickWindows.value, ['global']);
      await _closeAll(tester);
    });

    testWidgets('without small bubbles the window keeps its saved place', (tester) async {
      chatRuntime().prefs
        ..chosenLauncher = ChatLauncher.menuHeader
        ..miniBubbles = false;
      _leftOpen(['global'], windows: ['global']);
      await _pumpApp(tester);
      chatRuntime().windows.restoreWindows();
      expect(chatRuntime().windows.minimized.value, isEmpty);
      chatRuntime().windows.openQuickWindow('dm:3');
      await tester.pump(const Duration(milliseconds: 400));
      expect(chatRuntime().prefs.windows.map((e) => decodeChatWindow(e).frame), contains(_frame));

      ready = true;
      chatRuntime().windows.tryReopen();
      await tester.pump(const Duration(milliseconds: 400));
      expect(chatRuntime().windows.quickWindows.value, ['global', 'dm:3']);
      await _closeAll(tester);
    });

    testWidgets('a window asked meanwhile stays in front and the cap holds', (tester) async {
      _leftOpen(['global', 'dm:3', 'trade'], windows: ['global', 'dm:3', 'trade']);
      await _pumpApp(tester);
      chatRuntime().windows.restoreWindows();
      chatRuntime().windows.openQuickWindow('dm:5');
      ready = true;
      chatRuntime().windows.tryReopen();
      await tester.pump(const Duration(milliseconds: 400));
      expect(chatRuntime().windows.quickWindows.value, ['dm:3', 'trade', 'dm:5']);
      expect(chatRuntime().windows.minimized.value.map((m) => m.roomId), contains('global'));
      await _closeAll(tester);
    });

    testWidgets('archived and ignored private chats reopen', (tester) async {
      chatRuntime().prefs
        ..archived = {'dm:7'}
        ..ignored = {8: 'someone'};
      _leftOpen(['dm:7', 'dm:8'], windows: ['dm:7', 'dm:8']);
      await _pumpApp(tester);
      chatRuntime().windows.restoreWindows();
      ready = true;
      chatRuntime().windows.tryReopen();
      await tester.pump(const Duration(milliseconds: 400));
      expect(chatRuntime().windows.quickWindows.value, ['dm:7', 'dm:8']);
      await _closeAll(tester);
    });

    testWidgets('the full chat reopens on its room once dialogs are gone', (tester) async {
      _leftOpen(const ChatOnScreen(page: true, pageRoom: 'dm:3').encode());
      final key = await _pumpApp(tester);
      chatRuntime().windows.restoreWindows();
      unawaited(showDialog<void>(context: key.currentContext!, builder: (_) => const AlertDialog(content: Text('news'))));
      await tester.pump(const Duration(milliseconds: 400));
      ready = true;
      chatRuntime().windows.tryReopen();
      await tester.pump(const Duration(milliseconds: 400));
      expect(chatRuntime().windows.screenOpen.value, isFalse);

      key.currentState!.pop();
      await tester.pump(const Duration(milliseconds: 400));
      expect(chatRuntime().windows.screenOpen.value, isTrue);
      expect(tester.widget<ChatPage>(find.byType(ChatPage, skipOffstage: false)).initialRoomId, 'dm:3');
      key.currentState!.pop();
      await tester.pump(const Duration(milliseconds: 400));
    });

    testWidgets('the full chat waits for a dialog in the side menu navigator', (tester) async {
      _leftOpen(const ChatOnScreen(page: true).encode());
      final inner = GlobalKey<NavigatorState>();
      final key = await _pumpApp(
        tester,
        home: Navigator(
          key: inner,
          observers: [chatRuntime().windows.homeWatch],
          onGenerateRoute: (_) => MaterialPageRoute<void>(builder: (_) => const Scaffold()),
        ),
      );
      chatRuntime().windows.restoreWindows();
      unawaited(
        showDialog<void>(
          context: inner.currentContext!,
          useRootNavigator: false,
          builder: (_) => const AlertDialog(content: Text('news')),
        ),
      );
      await tester.pump(const Duration(milliseconds: 400));
      ready = true;
      chatRuntime().windows.tryReopen();
      await tester.pump(const Duration(milliseconds: 400));
      expect(chatRuntime().windows.screenOpen.value, isFalse);

      inner.currentState!.pop();
      await tester.pump(const Duration(milliseconds: 400));
      expect(chatRuntime().windows.screenOpen.value, isTrue);
      key.currentState!.pop();
      await tester.pump(const Duration(milliseconds: 400));
    });

    testWidgets('a chat opened from a notification wins over the saved one', (tester) async {
      _leftOpen(['global'], windows: ['global']);
      final key = await _pumpApp(tester);
      chatRuntime().windows.restoreWindows();
      unawaited(chatRuntime().windows.open(key.currentState!, roomId: 'dm:3'));
      await tester.pump(const Duration(milliseconds: 400));
      ready = true;
      chatRuntime().windows.tryReopen();
      await tester.pump(const Duration(milliseconds: 400));
      expect(chatRuntime().windows.quickWindows.value, isEmpty);
      key.currentState!.pop();
      await tester.pump(const Duration(milliseconds: 400));
    });
  });
}

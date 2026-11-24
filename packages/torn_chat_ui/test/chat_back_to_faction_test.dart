import 'package:bot_toast/bot_toast.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:torn_chat_ui/pages/chat_conversation_page.dart';
import 'package:torn_chat_ui/pages/chat_page.dart';
import 'package:torn_chat_ui/providers/chat_prefs.dart';
import 'package:torn_chat_ui/widgets/chat_scope.dart';

import 'chat_fakes.dart';

void main() {
  useTempPathProvider();

  setUp(() {
    resetTestChat(fakeChatRuntime());
    chatRuntime().prefs
      ..inAppEnabled = true
      ..chosenLauncher = ChatLauncher.browser
      ..miniBubbles = false
      ..reopenChats = false
      ..onScreen = []
      ..windows = []
      ..bigWindow = [];
    chatRuntime().session.keyValid.value = true;
    chatRuntime().windows.restoreWindows();
  });

  tearDown(() {
    chatRuntime().windows.closeBigWindow();
    chatRuntime().windows.closeQuickWindow();
    chatRuntime().windows.minimized.value = const [];
  });

  Future<GlobalKey<NavigatorState>> start(WidgetTester tester) async {
    final key = GlobalKey<NavigatorState>();
    chatRuntime().windows.navigatorKey = key;
    addTearDown(() => chatRuntime().windows.navigatorKey = null);
    await tester.pumpWidget(
      MaterialApp(
        navigatorKey: key,
        navigatorObservers: [BotToastNavigatorObserver()],
        builder: BotToastInit(),
        home: const SizedBox(),
      ),
    );
    return key;
  }

  Future<void> settle(WidgetTester tester) async {
    await tester.pump(const Duration(seconds: 1));
    await tester.pump(const Duration(seconds: 1));
    await tester.pump();
  }

  testWidgets('after leaving for an attack, the full chat opens Faction once', (tester) async {
    addTearDown(resetTestChat);
    final key = await start(tester);
    chatRuntime().prefs.launcherTap = ChatLauncherTap.full;
    chatRuntime().windows.leaveForBrowser(backTo: 'faction');

    chatRuntime().windows.launch(key.currentState!);
    await settle(tester);
    expect(find.byType(ChatConversationPage), findsOneWidget);
    expect(chatRuntime().controller.currentRoomId, 'faction');

    key.currentState!.popUntil((route) => route.isFirst);
    await settle(tester);
    expect(chatRuntime().windows.screenOpen.value, isFalse);

    chatRuntime().windows.launch(key.currentState!);
    await settle(tester);
    expect(find.byType(ChatPage), findsOneWidget);
    expect(find.byType(ChatConversationPage), findsNothing);

    key.currentState!.popUntil((route) => route.isFirst);
    await settle(tester);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('the chat window does the same', (tester) async {
    final key = await start(tester);
    chatRuntime().prefs.launcherTap = ChatLauncherTap.window;
    chatRuntime().windows.leaveForBrowser(backTo: 'faction');

    chatRuntime().windows.launch(key.currentState!);
    await tester.pump();
    expect(chatRuntime().windows.bigWindow.value?.roomId, 'faction');

    chatRuntime().windows.closeBigWindow();
    await tester.pump();
    chatRuntime().windows.launch(key.currentState!);
    await tester.pump();
    expect(chatRuntime().windows.bigWindowShown, isTrue);
    expect(chatRuntime().windows.bigWindow.value?.roomId, isNull);
  });
}

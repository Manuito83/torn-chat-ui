import 'dart:async';

import 'package:bot_toast/bot_toast.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:torn_chat_ui/pages/chat_settings_page.dart';
import 'package:torn_chat_ui/providers/chat_prefs.dart';
import 'package:torn_chat_ui/widgets/chat_overlay.dart';
import 'package:torn_chat_ui/widgets/chat_quick_window.dart';
import 'package:torn_chat_ui/widgets/chat_scope.dart';

import 'chat_fakes.dart';

Future<void> _pumpApp(WidgetTester tester, {GlobalKey<NavigatorState>? navigator, Widget? home}) async {
  final key = navigator ?? GlobalKey<NavigatorState>();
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
      home: home ?? const Scaffold(body: Center(child: Text('page below'))),
    ),
  );
  await _settle(tester);
}

Future<void> _settle(WidgetTester tester) => tester.pump(const Duration(milliseconds: 400));

Set<String> _actions(SemanticsNode node) => {
  for (final id in node.getSemanticsData().customSemanticsActionIds ?? const <int>[])
    ?CustomSemanticsAction.getAction(id)?.label,
};

FinderBase<SemanticsNode> _offering(String action) =>
    find.semantics.byPredicate((node) => _actions(node).contains(action));

final _page = find.semantics.byLabel('page below');

void main() {
  useTempPathProvider();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    resetTestChat(fakeChatRuntime());
    chatRuntime().prefs
      ..introSeen = true
      ..inAppEnabled = true
      ..chosenLauncher = ChatLauncher.bubble
      ..miniBubbles = true
      ..bubbleSpot = []
      ..windows = []
      ..windowFrame = [];
    chatRuntime().session.keyValid.value = true;
    chatRuntime().windows.quickWindows.value = const [];
    chatRuntime().windows.minimized.value = const [];
    chatRuntime().windows.bigWindow.value = null;
    chatRuntime().windows.screenOpen.value = false;
    chatRuntime().windows.drawerOpen.value = false;
  });

  tearDown(() {
    chatRuntime().windows.quickWindows.value = const [];
    chatRuntime().windows.minimized.value = const [];
    chatRuntime().windows.bigWindow.value = null;
    chatRuntime().windows.dialOpen.value = false;
    chatRuntime().controller.heldToast.value = null;
    resetTestChat();
  });

  test('a nudge takes half the free room, then stops at the edge', () {
    const area = Rect.fromLTWH(0, 0, 400, 800);
    const frame = Rect.fromLTWH(30, 200, 340, 400);
    var moved = frame;
    Map<String?, VoidCallback> moves(Rect from) => {
      for (final e in chatWindowMoves(from, area, (to) => moved = to).entries) e.key.label: e.value,
    };
    expect(moves(frame).keys, ['Move up', 'Move down', 'Move left', 'Move right']);

    moves(frame)['Move up']!();
    final up = moved;
    expect(up, const Rect.fromLTWH(30, 0, 340, 400));
    expect(moves(up).keys, isNot(contains('Move up')));

    final down = chatWindowNudge(up, area, const Offset(0, 1));
    expect(down.top, 200);
    expect(chatWindowNudge(down, area, const Offset(0, 1)).bottom, 800);
    expect(chatWindowNudge(frame, area, const Offset(1, 0)).right, 400);
  });

  testWidgets('an open window hides the page below until back puts it away', (tester) async {
    final semantics = tester.ensureSemantics();
    await _pumpApp(tester);
    expect(_page, findsOne);

    chatRuntime().windows.quickWindows.value = ['global'];
    await _settle(tester);
    expect(_page, findsNothing);
    expect(find.semantics.byLabel(RegExp(r'^Chat, ')), findsNothing);
    expect(find.semantics.byLabel(RegExp(r'chat window$')), findsOne);

    await tester.binding.handlePopRoute();
    await _settle(tester);
    expect(chatRuntime().windows.quickWindows.value, isEmpty);
    expect(chatRuntime().windows.minimized.value.map((m) => m.roomId), ['global']);
    expect(_page, findsOne);

    chatRuntime().windows.quickWindows.value = ['global'];
    await _settle(tester);
    tester.semantics.dismiss(find.semantics.byLabel(RegExp(r'chat window$')));
    await _settle(tester);
    expect(chatRuntime().windows.quickWindows.value, isEmpty);
    expect(_page, findsOne);
    semantics.dispose();
  });

  testWidgets('without bubbles to land in, back closes the window', (tester) async {
    chatRuntime().prefs
      ..chosenLauncher = ChatLauncher.menuBar
      ..miniBubbles = false;
    await _pumpApp(tester);
    chatRuntime().windows.quickWindows.value = ['global', 'trade'];
    await _settle(tester);

    await tester.binding.handlePopRoute();
    await _settle(tester);
    expect(chatRuntime().windows.quickWindows.value, ['global']);
    expect(chatRuntime().windows.minimized.value, isEmpty);
    chatRuntime().windows.closeQuickWindow();
    await tester.pump(const Duration(seconds: 21));
  });

  testWidgets('a dialog over an open window stays reachable', (tester) async {
    final semantics = tester.ensureSemantics();
    final key = GlobalKey<NavigatorState>();
    await _pumpApp(tester, navigator: key);
    chatRuntime().windows.quickWindows.value = ['global'];
    await _settle(tester);
    expect(_page, findsNothing);

    unawaited(
      showDialog<void>(
        context: key.currentContext!,
        builder: (_) => const AlertDialog(content: Text('a dialog')),
      ),
    );
    await _settle(tester);
    await _settle(tester);
    expect(find.semantics.byLabel('a dialog'), findsOne);

    key.currentState!.pop();
    await _settle(tester);
    expect(_page, findsNothing);
    semantics.dispose();
  });

  testWidgets('window and bubble move without dragging', (tester) async {
    final semantics = tester.ensureSemantics();
    await _pumpApp(tester);
    chatRuntime().windows.quickWindows.value = ['global'];
    await _settle(tester);
    final before = tester.getRect(find.byType(ChatQuickWindow));

    tester.semantics.customAction(_offering('Move up'), const CustomSemanticsAction(label: 'Move up'));
    await _settle(tester);
    final after = tester.getRect(find.byType(ChatQuickWindow));
    expect(after.top, lessThan(before.top));
    expect(after.left, before.left);
    expect(_offering('Move up'), findsNothing);
    expect(_offering('Move down'), findsOne);

    chatRuntime().windows.closeQuickWindow();
    await _settle(tester);
    final bubble = find.semantics.byLabel(RegExp(r'^Chat, '));
    Future<List<String>> move(String label) async {
      tester.semantics.customAction(bubble, CustomSemanticsAction(label: label));
      await _settle(tester);
      return chatRuntime().prefs.bubbleSpot.take(2).toList();
    }

    Iterable<String> moves() => _actions(bubble.evaluate().single).where((a) => a.startsWith('Move'));
    expect(moves(), unorderedEquals(['Move up', 'Move down', 'Move left']));
    expect(await move('Move left'), ['0.500', '0.700']);
    expect(await move('Move left'), ['0.000', '0.700']);
    expect(moves(), isNot(contains('Move left')));
    expect(await move('Move right'), ['0.500', '0.700']);
    expect(await move('Move right'), ['1.000', '0.700']);
    expect(await move('Move down'), ['1.000', '1.000']);
    expect(await move('Move up'), ['1.000', '0.500']);
    expect(await move('Move up'), ['1.000', '0.000']);
    semantics.dispose();
  });

  testWidgets('the full chat, chat settings and the speed dial stay readable under a window', (tester) async {
    final semantics = tester.ensureSemantics();
    final key = GlobalKey<NavigatorState>();
    // Like the drawer's own navigator
    final drawer = Navigator(
      onGenerateRoute: (_) => MaterialPageRoute<void>(
        builder: (_) => const Scaffold(body: Center(child: Text('page below'))),
      ),
    );
    await _pumpApp(tester, navigator: key, home: drawer);
    chatRuntime().windows.quickWindows.value = ['global'];
    await _settle(tester);
    expect(_page, findsNothing);

    unawaited(chatRuntime().windows.open(key.currentState!));
    await tester.pump(const Duration(seconds: 1));
    await tester.pump(const Duration(seconds: 1));
    expect(chatRuntime().windows.quickWindows.value, ['global']);
    expect(find.semantics.byPredicate((node) => node.tooltip == 'Open in a window'), findsOne);

    key.currentState!.pop();
    await _settle(tester);
    await _settle(tester);
    expect(_page, findsNothing);
    unawaited(showChatSettingsFrom(tester.element(find.text('page below'))));
    await _settle(tester);
    await _settle(tester);
    expect(find.semantics.byLabel(RegExp('^In-app chat')), findsOne);

    key.currentState!.pop();
    await _settle(tester);
    await _settle(tester);
    chatRuntime().windows.dialOpen.value = true;
    await _settle(tester);
    expect(_page, findsOne);
    semantics.dispose();
  });

  testWidgets(
    'on iOS only the big window takes the back swipe',
    variant: TargetPlatformVariant.only(TargetPlatform.iOS),
    (tester) async {
      final key = GlobalKey<NavigatorState>();
      await _pumpApp(tester, navigator: key);
      final route = MaterialPageRoute<void>(builder: (_) => const Scaffold());
      unawaited(key.currentState!.push(route));
      await _settle(tester);
      await _settle(tester);
      chatRuntime().windows.quickWindows.value = ['global'];
      await _settle(tester);
      expect(route.popGestureEnabled, isTrue);

      chatRuntime().windows.openBigWindow();
      await _settle(tester);
      expect(route.popGestureEnabled, isFalse);
    },
  );

  testWidgets('with a screen reader, Mark all as read goes out after 10 s', (tester) async {
    final semantics = tester.ensureSemantics();
    tester.platformDispatcher.accessibilityFeaturesTestValue = const FakeAccessibilityFeatures(
      accessibleNavigation: true,
    );
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    final key = GlobalKey<NavigatorState>();
    chatRuntime().prefs.markedUnread = {};
    chatRuntime().prefs.setMarkedUnread('faction', true);
    await _pumpApp(tester, navigator: key);
    void markAll() => tester.semantics.customAction(
      find.semantics.byLabel(RegExp(r'^Chat, ')),
      const CustomSemanticsAction(label: 'Mark all as read'),
    );

    markAll();
    await tester.pump(const Duration(seconds: 9));
    expect(chatRuntime().prefs.markedUnread, contains('faction'));
    await tester.pump(const Duration(seconds: 2));
    expect(chatRuntime().prefs.markedUnread, isNot(contains('faction')));
    expect(find.text('1 chat marked as read'), findsNothing);

    chatRuntime().prefs.setMarkedUnread('faction', true);
    markAll();
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('1 chat marked as read'), findsOne);
    unawaited(key.currentState!.push(MaterialPageRoute<void>(builder: (_) => const Scaffold())));
    await _settle(tester);
    expect(find.text('1 chat marked as read'), findsNothing);
    key.currentState!.pop();
    await _settle(tester);

    chatRuntime().prefs.setMarkedUnread('faction', true);
    markAll();
    await tester.pump();
    tester.semantics.tap(find.semantics.byLabel('Undo'));
    await tester.pump(const Duration(seconds: 11));
    expect(chatRuntime().prefs.markedUnread, contains('faction'));
    semantics.dispose();
  });
}

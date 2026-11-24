import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:torn_chat_ui/pages/chat_settings_page.dart';
import 'package:torn_chat_ui/pages/settings/chat_alerts_settings_page.dart';
import 'package:torn_chat_ui/providers/chat_prefs_keys.dart';
import 'package:torn_chat_ui/widgets/chat_alert_row.dart';
import 'package:torn_chat_ui/widgets/chat_session.dart';
import 'package:torn_chat_ui/widgets/chat_theme.dart';
import 'package:torn_chat_ui/widgets/chat_scope.dart';

import 'chat_fakes.dart';

Finder _barTitle(String title) => find.descendant(of: find.byType(AppBar), matching: find.text(title));

void main() {
  useTempPathProvider();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    resetTestChat(fakeChatRuntime());
  });

  tearDown(resetTestChat);

  Future<void> openSettings(WidgetTester tester) async {
    tester.view.physicalSize = const Size(800, 3000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(const MaterialApp(home: ChatTheme(child: ChatSettingsPage())));
  }

  testWidgets('alerts summary follows mentions, ticker and quiet hours', (tester) async {
    chatRuntime().prefs
      ..setMentions(false)
      ..setTickerTop(false)
      ..setQuietHours(true);
    await openSettings(tester);
    expect(find.textContaining('Mentions off - Ticker bottom - Quiet'), findsOneWidget);

    chatRuntime().prefs
      ..setTicker(false)
      ..setAlertNotify(false);
    await tester.pump();
    expect(find.text('Mentions off - Ticker off'), findsOneWidget);
  });

  testWidgets('chat settings stays under alerts', (tester) async {
    late NavigatorState navigator;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) {
            navigator = Navigator.of(context);
            return const SizedBox();
          },
        ),
      ),
    );
    showChatSettings(navigator, alerts: true);
    await tester.pumpAndSettle();
    expect(_barTitle('Alerts'), findsOneWidget);

    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(_barTitle('Chat settings'), findsOneWidget);
  });

  testWidgets('DM notifications without a Torn login warn but stay usable', (tester) async {
    await chatRuntime().prefs.store.setNativeChatRemoteEnabled(false);
    final login = ValueNotifier<ChatLogin>((none: true, playerId: null));
    await chatRuntime().session.start(login: login);
    chatRuntime().prefs.setDmPush(true);
    await tester.pumpWidget(const MaterialApp(home: ChatTheme(child: ChatAlertsSettingsPage())));
    final warning = find.textContaining('No Torn login');
    expect(warning, findsOneWidget);

    await tester.tap(find.byType(DmPushRow));
    await tester.pump();
    expect(chatRuntime().prefs.dmPush, isFalse);
    expect(warning, findsNothing);

    chatRuntime().prefs.setDmPush(true);
    login.value = (none: false, playerId: 1);
    await tester.pump();
    expect(warning, findsNothing);
  });
}

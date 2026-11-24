import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:torn_chat_ui/testing/chat_fakes.dart';
import 'package:torn_chat_ui/torn_chat_ui.dart';

class _BrowserHost extends FakeChatPlatformHost {
  _BrowserHost({this.menu = true});

  final bool menu;

  @override
  bool get hasBrowser => true;
  @override
  bool get hasSideMenu => menu;
  @override
  Listenable? get browserTabsChanges => ValueNotifier(0);
  @override
  bool? get webChatHidden => false;
  @override
  ({bool enabled, List<String> words, int color})? get browserHighlight => (enabled: true, words: [], color: 0);
  @override
  bool get sharesToChat => true;
  @override
  String? get loginSettingsPath => 'Settings > Sign in';
  @override
  String? get sideMenuSettingsPath => 'Settings > Side menu';
  @override
  String? get highlightSettingsPath => 'Settings > Browser';
}

class _MenuHost extends FakeChatPlatformHost {
  @override
  bool get hasSideMenu => true;
}

// App without settings paths
class _NoPathsHost extends _BrowserHost {
  @override
  String? get loginSettingsPath => null;
  @override
  String? get sideMenuSettingsPath => null;
  @override
  String? get highlightSettingsPath => null;
}

ChatRuntime _app({ChatFeatureSlots slots = const ChatFeatureSlots(), ChatPlatformHost? host}) => ChatRuntime(
  apiHost: FakeChatApiHost(),
  platformHost: host ?? FakeChatPlatformHost(),
  source: FakeChatSource()..available = false,
  slots: slots,
);

final _fullSlots = ChatFeatureSlots(
  factionTitlePillsBuilder: (c, r, b, {chainOnly = false}) => const SizedBox(),
  specialMessageBuilder: (c, m, {required foreground, required isMine}) => null,
  getAppPlayerNote: (id) => null,
  playerActionChipsBuilder: (c, id) => const [],
  onOpenAppIconMenu: (c) => () {},
  listBrowserTabs: (c) async => const [],
  listInstalledScripts: (c) => const [],
);

List<String> _titles() => [for (final e in chatHelpShown()) e.title];

void main() {
  test('an app with everything shows every entry', () {
    resetTestChat(_app(slots: _fullSlots, host: _BrowserHost()));
    expect(chatHelpShown(), hasLength(chatHelp.length));
    expect(_titles(), containsAll(['Chain and war', 'Faction room', 'Share tab or script', 'App icon shortcuts']));
    final login = chatHelpShown().firstWhere((e) => e.title == 'Logging in');
    expect(login.text, contains('Sign in at Settings > Sign in with Google'));
  });

  test('a settings path is named when the app has it and left out when not', () {
    String text(String title) => chatHelpShown().firstWhere((e) => e.title == title).text;

    resetTestChat(_app(host: _BrowserHost()));
    expect(text('The chat in the side menu'), contains('instead, and Settings > Side menu moves it. Tap'));
    expect(text('Highlight words'), startsWith('Words you add in Settings > Browser > Highlight words also show'));

    resetTestChat(_app(host: _NoPathsHost()));
    expect(_titles(), containsAll(['The chat in the side menu', 'Highlight words']));
    expect(text('The chat in the side menu'), contains('above Profile instead. Tap'));
    expect(text('Highlight words'), startsWith('In Chat settings > Alerts > Highlight words, the bell'));
  });

  test('an app with nothing hides what it lacks and keeps what is left', () {
    resetTestChat(_app());
    final titles = _titles();
    const hidden = {
      'The chat icon in the browser',
      'The chat in the side menu',
      'Hide Torn\'s web chat',
      'Share tab or script',
      'Chain and war',
      'Chain watch',
      'Faction room',
      'App icon shortcuts',
      'Chat notes',
      'Watch, targets and friends',
      'Share from Torn App',
      'Logging in',
    };
    expect(titles.where(hidden.contains), isEmpty);
    expect(titles, containsAll(['The bubble', 'Chat note', 'Chat friends', 'Highlight words', 'Faction news']));
    final highlight = chatHelpShown().firstWhere((e) => e.title == 'Highlight words');
    expect(highlight.text, isNot(contains('Settings > Browser')));
    final bubble = chatHelpShown().firstWhere((e) => e.title == 'The bubble');
    expect(bubble.text, endsWith('not connected'));
  });

  test('the bubble names only the chat buttons the app has', () {
    String bubble(ChatPlatformHost host) {
      resetTestChat(_app(host: host));
      return chatHelpShown().firstWhere((e) => e.title == 'The bubble').text;
    }

    expect(
      bubble(_BrowserHost()),
      endsWith('instead, pick Browser, Menu header or Menu bar in Chat settings > Chat button'),
    );
    expect(bubble(_BrowserHost(menu: false)), endsWith('browser instead, pick Browser in Chat settings > Chat button'));
    expect(
      bubble(_MenuHost()),
      endsWith('side menu instead, pick Menu header or Menu bar in Chat settings > Chat button'),
    );
    resetTestChat(_app(host: _MenuHost()));
    expect(_titles(), contains('The chat in the side menu'));
    expect(_titles(), isNot(contains('The chat icon in the browser')));
  });

  for (final (name, host, offered) in [
    ('everything', _BrowserHost(), ['Bubble', 'Browser', 'Menu header', 'Menu bar']),
    ('only the browser', _BrowserHost(menu: false), ['Bubble', 'Browser']),
    ('only the menu', _MenuHost(), ['Bubble', 'Menu header', 'Menu bar']),
    ('nothing', FakeChatPlatformHost(), ['Bubble']),
  ]) {
    testWidgets('the launcher picker with $name', (tester) async {
      resetTestChat(_app(host: host));
      await tester.pumpWidget(const MaterialApp(home: Scaffold(body: ChatLauncherPicker())));
      for (final label in ['Bubble', 'Browser', 'Menu header', 'Menu bar']) {
        expect(find.text(label), offered.contains(label) ? findsOneWidget : findsNothing);
      }
    });
  }

  group('screens outside the help', () {
    for (final (name, host, has) in [('has', _BrowserHost(), true), ('lacks', FakeChatPlatformHost(), false)]) {
      testWidgets('the login message when the app $name a sign-in path', (tester) async {
        resetTestChat(_app(host: host));
        await tester.pumpWidget(
          const MaterialApp(
            home: Scaffold(body: ChatSessionMessage(state: ChatConnection.noSession)),
          ),
        );
        expect(
          find.textContaining('Go to Settings > Sign in and sign in with Google'),
          has ? findsOneWidget : findsNothing,
        );
        expect(find.textContaining('Settings >'), has ? findsOneWidget : findsNothing);
        expect(find.textContaining('with Google'), findsOneWidget);
      });

      testWidgets('the highlight words page when the app $name a browser list', (tester) async {
        tester.view.physicalSize = const Size(800, 6000);
        addTearDown(tester.view.reset);
        resetTestChat(_app(host: host));
        await tester.pumpWidget(const MaterialApp(home: ChatAlertsSettingsPage()));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Highlight words').first);
        await tester.pumpAndSettle();
        expect(find.textContaining('Same list as Settings > Browser'), has ? findsOneWidget : findsNothing);
        expect(find.textContaining('Words that highlight in the chat'), has ? findsNothing : findsOneWidget);
      });
    }
  });

  test('the browser icon help names hiding in a tab only when the app has it', () {
    String text(FakeChatPlatformHost host) {
      resetTestChat(_app(host: host));
      return chatHelpShown().firstWhere((e) => e.title == 'The chat icon in the browser').text;
    }

    final perTab = text(_BrowserHost());
    expect(perTab, contains('Double tap it to hide or show Torn\'s own chat in that tab. Long press it for Window'));
    expect(perTab, contains('hiding Torn\'s chat in every tab. With Browser picked'));

    final global = text(_BrowserHost()..webChatPerTab = false);
    expect(global, isNot(contains('Double tap')));
    expect(global, contains('menu when the in-app chat is off. Long press it for Window'));
  });

  group('a saved launcher the app lacks', () {
    test('uses the bubble while the pick stays saved', () async {
      final store = MemoryChatPrefsStore();
      await store.setNativeChatLauncher('menuBar');
      final noMenu = ChatPrefs(store, () => FakeChatPlatformHost().launchers);
      addTearDown(noMenu.dispose);
      await noMenu.load();
      expect(noMenu.launcher, ChatLauncher.bubble);
      expect(noMenu.chosenLauncher, ChatLauncher.menuBar);

      final withMenu = ChatPrefs(store, () => _MenuHost().launchers);
      addTearDown(withMenu.dispose);
      await withMenu.load();
      expect(withMenu.launcher, ChatLauncher.menuBar);
    });

    test('is saved as picked even when not offered', () async {
      final store = MemoryChatPrefsStore();
      final prefs = ChatPrefs(store, () => _BrowserHost(menu: false).launchers);
      addTearDown(prefs.dispose);
      prefs.setLauncher(ChatLauncher.menuHeader);
      expect(prefs.launcher, ChatLauncher.bubble);
      expect(prefs.chosenLauncher, ChatLauncher.menuHeader);
      expect(await store.getNativeChatLauncher(), 'menuHeader');
    });

    test('a restored backup keeps its pick and exports it back', () {
      final prefs = ChatPrefs(MemoryChatPrefsStore(), () => FakeChatPlatformHost().launchers);
      addTearDown(prefs.dispose);
      final backup = ChatBackup.parse('{"version":1,"prefs":{"launcher":"browser"}}');
      prefs.applyBackup(backup, replace: true);
      expect(prefs.launcher, ChatLauncher.bubble);
      expect(prefs.chosenLauncher, ChatLauncher.browser);
      expect(ChatBackup.parse(ChatBackup.export(prefs, DateTime(2026))).launcher, ChatLauncher.browser);
    });
  });

  group('launchers that change while the app runs', () {
    test('the pick is used again when the app offers it, and listeners hear it', () {
      final host = FakeChatPlatformHost();
      final prefs = ChatPrefs(MemoryChatPrefsStore(), () => host.launchers, host.launchersChanges)
        ..chosenLauncher = ChatLauncher.browser;
      addTearDown(prefs.dispose);
      var heard = 0;
      prefs.addListener(() => heard++);
      expect(prefs.launcher, ChatLauncher.bubble);

      host.offeredLaunchers.value = {ChatLauncher.bubble, ChatLauncher.browser};
      expect(prefs.launcher, ChatLauncher.browser);
      expect(heard, 1);

      host.offeredLaunchers.value = {ChatLauncher.bubble};
      expect(prefs.launcher, ChatLauncher.bubble);
      expect(prefs.chosenLauncher, ChatLauncher.browser);
      expect(heard, 2);
    });

    testWidgets('the picker follows what is offered now and marks the one in use', (tester) async {
      final host = FakeChatPlatformHost()..offeredLaunchers.value = {ChatLauncher.bubble, ChatLauncher.browser};
      resetTestChat(_app(host: host));
      chatRuntime().prefs.setLauncher(ChatLauncher.browser);
      await tester.pumpWidget(const MaterialApp(home: Scaffold(body: ChatLauncherPicker())));
      expect(find.text('Browser'), findsOneWidget);
      SegmentedButton<ChatLauncher> picker() => tester.widget(find.byType(SegmentedButton<ChatLauncher>));
      expect(picker().selected, {ChatLauncher.browser});

      host.offeredLaunchers.value = {ChatLauncher.bubble};
      await tester.pump();
      expect(find.text('Browser'), findsNothing);
      expect(picker().selected, {ChatLauncher.bubble});
      expect(chatRuntime().prefs.chosenLauncher, ChatLauncher.browser);
    });
  });

  test('one of tabs or scripts is enough to share links', () {
    resetTestChat(_app(slots: ChatFeatureSlots(listInstalledScripts: (c) => const [])));
    expect(_titles(), contains('Share tab or script'));
  });

  test('the quick guide follows the app', () {
    resetTestChat(_app());
    final guide = quickGuide(order: ['tab', 'script', 'status'], rows: [ChatQuickRow.actions], isOff: (_) => false);
    expect([for (final e in guide.rows.first) e.title], ['Status']);
  });
}

import 'package:bot_toast/bot_toast.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:torn_chat_ui/models/chat_links.dart';
import 'package:torn_chat_ui/widgets/chat_link_widgets.dart';
import 'package:torn_chat_ui/widgets/chat_link_window.dart';
import 'package:torn_chat_ui/widgets/chat_overlay.dart';
import 'package:torn_chat_ui/widgets/chat_youtube_player.dart';
import 'package:torn_chat_ui/widgets/chat_scope.dart';

import 'chat_fakes.dart';

class _FakeWebPlatform extends InAppWebViewPlatform {
  int created = 0;
  int disposed = 0;

  @override
  PlatformInAppWebViewWidget createPlatformInAppWebViewWidget(PlatformInAppWebViewWidgetCreationParams params) {
    created++;
    return _FakeWebView(params, this);
  }
}

class _FakeWebView extends PlatformInAppWebViewWidget {
  _FakeWebView(super.params, this.platform) : super.implementation();

  final _FakeWebPlatform platform;

  @override
  Widget build(BuildContext context) => const ColoredBox(color: Colors.white, child: SizedBox.expand());

  @override
  T controllerFromPlatform<T>(PlatformInAppWebViewController controller) => throw UnimplementedError();

  @override
  void dispose() => platform.disposed++;
}

void main() {
  useTempPathProvider();

  const String link = 'https://www.torn.com/forums.php';
  late _FakeWebPlatform platform;

  setUp(() {
    platform = _FakeWebPlatform();
    InAppWebViewPlatform.instance = platform;
    resetTestChat(fakeChatRuntime());
    chatRuntime().prefs
      ..inAppEnabled = true
      ..bubbleSpot = ['0.5', '0.5', '0']
      ..windows = []
      ..linkWindow = true
      ..linkNewTab = false;
    chatRuntime().session.keyValid.value = true;
    chatRuntime().windows.linkWindow.value = null;
    chatRuntime().windows.minimized.value = const [];
    chatRuntime().windows.quickWindows.value = const [];
    chatRuntime().windows.shownPages.clear();
    chatRuntime().windows.screenOpen.value = false;
  });

  tearDown(() => chatRuntime().windows.navigatorKey = null);

  test('chat links go to one preview window', () async {
    var heard = 0;
    void listener() => heard++;
    chatRuntime().windows.linkWindow.addListener(listener);
    addTearDown(() => chatRuntime().windows.linkWindow.removeListener(listener));

    await chatRuntime().windows.openLink(link);
    await chatRuntime().windows.openLink(link);
    expect(heard, 2);
    expect(chatRuntime().windows.linkWindow.value?.url, link);
    chatRuntime().windows.closeLinkWindow();
    expect(chatRuntime().windows.linkWindow.value, isNull);

    chatRuntime().prefs.linkWindow = false;
    await chatRuntime().windows.openLink(link);
    expect(chatRuntime().windows.linkWindow.value, isNull);
  });

  group('the window', () {
    var backs = 0;

    setUp(() => backs = 0);

    Future<GlobalKey<NavigatorState>> pumpApp(WidgetTester tester) async {
      tester.view.physicalSize = const Size(1290, 2796);
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);
      final key = GlobalKey<NavigatorState>();
      await tester.pumpWidget(
        MaterialApp(
          navigatorKey: key,
          navigatorObservers: [chatRuntime().windows.rootWatch],
          builder: (context, child) => Stack(
            children: [
              child!,
              ChatOverlay(navigatorKey: key),
            ],
          ),
          home: PopScope(canPop: false, onPopInvokedWithResult: (didPop, _) => backs++, child: const Scaffold()),
        ),
      );
      await tester.pump(const Duration(milliseconds: 400));
      return key;
    }

    Future<void> open(WidgetTester tester, String url) async {
      await chatRuntime().windows.openLink(url);
      await tester.pump();
      await tester.pump();
    }

    testWidgets('one window, reused, closed by its button or by back', (tester) async {
      await pumpApp(tester);
      await open(tester, link);
      expect(find.byType(ChatLinkWindow), findsOneWidget);
      await open(tester, 'https://example.org/page');
      expect(find.byType(InAppWebView), findsOneWidget);
      expect(platform.created - platform.disposed, 1);

      await tester.tap(find.byTooltip('Close'));
      await tester.pump();
      expect(find.byType(ChatLinkWindow), findsNothing);
      expect(platform.disposed, platform.created);

      await open(tester, link);
      await tester.binding.handlePopRoute();
      await tester.pump();
      expect(chatRuntime().windows.linkWindow.value, isNull);
      expect(backs, 0);
      await tester.binding.handlePopRoute();
      await tester.pump();
      expect(backs, 1);
    });

    testWidgets('the window moves, enlarges and swipes down to close', (tester) async {
      await pumpApp(tester);
      await open(tester, link);
      Rect window() => tester.getRect(find.bySemanticsLabel('Link preview'));
      final before = window();
      expect(before.width, ChatLinkWindow.size.width);

      await tester.drag(find.text('www.torn.com').first, const Offset(-60, 0));
      await tester.pump();
      expect(chatRuntime().windows.linkWindow.value, isNotNull);
      expect(window().left, isNot(before.left));

      await tester.tap(find.byTooltip('Enlarge'));
      await tester.pump();
      expect(window().width, greaterThan(ChatLinkWindow.size.width));
      expect(window().top, greaterThan(0));
      await tester.tap(find.byTooltip('Shrink'));
      await tester.pump();
      expect(window().width, ChatLinkWindow.size.width);

      await tester.fling(find.text('www.torn.com').first, const Offset(0, 250), 1500);
      await tester.pump();
      expect(chatRuntime().windows.linkWindow.value, isNull);
    });
  });

  group('link taps', () {
    setUp(() {
      resetTestChat(fakeChatRuntime());
      chatRuntime().previews.resetForTests();
      chatRuntime().playerCards.resetForTests();
      chatRuntime().playerCards.fetch =(id) async => {
        'profile': {
          'status': {'state': 'Okay'},
        },
      };
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        (call) async => null,
      );
    });

    tearDown(
      () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        null,
      ),
    );

    Widget host(Widget child) => MaterialApp(
      builder: BotToastInit(),
      navigatorObservers: [BotToastNavigatorObserver()],
      home: Scaffold(body: child),
    );

    testWidgets('one YouTube video plays at a time', (tester) async {
      chatRuntime().windows.playingVideo.value = null;
      final first = ChatLink.parse('https://www.youtube.com/watch?v=dQw4w9WgXcQ')!;
      final second = ChatLink.parse('https://youtu.be/9bZkp7q19f0')!;
      await tester.pumpWidget(
        host(
          Column(
            children: [
              ChatLinkCard(link: first, color: Colors.black),
              ChatLinkCard(link: second, color: Colors.black),
            ],
          ),
        ),
      );
      Finder card(ChatLink link) => find.byWidgetPredicate((w) => w is ChatLinkCard && w.link == link);
      Finder player(ChatLink link) => find.descendant(of: card(link), matching: find.byType(ChatYoutubePlayer));

      await tester.tap(card(first));
      await tester.pump();
      expect(player(first), findsOneWidget);
      expect(chatRuntime().windows.linkWindow.value, isNull);

      await tester.tap(card(second));
      await tester.pump();
      expect(player(first), findsNothing);
      expect(player(second), findsOneWidget);

      await tester.tap(find.byTooltip('Stop the video'));
      await tester.pump();
      expect(find.byType(ChatYoutubePlayer), findsNothing);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('a playing video can scroll away', (tester) async {
      chatRuntime().windows.playingVideo.value = null;
      final video = ChatLink.parse('https://www.youtube.com/watch?v=dQw4w9WgXcQ')!;
      final other = ChatLink.parse('https://youtu.be/9bZkp7q19f0')!;
      Widget page(List<ChatLink> links) => host(
        Column(
          children: [for (final l in links) ChatLinkCard(link: l, color: Colors.black)],
        ),
      );
      await tester.pumpWidget(page([video, other]));
      await tester.tap(find.byType(ChatLinkCard).first);
      await tester.pump();
      expect(find.byType(ChatYoutubePlayer), findsOneWidget);

      await tester.pumpWidget(page([other]));
      expect(tester.takeException(), isNull);
      expect(chatRuntime().windows.playingVideo.value, isNull);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('a profile link opens the player sheet', (tester) async {
      for (final url in ['https://www.torn.com/profiles.php?XID=42', 'https://torn.com/profiles.php?XID=42']) {
        final profile = ChatLink.parse(url)!;
        await tester.pumpWidget(
          host(
            Builder(
              builder: (context) =>
                  TextButton(onPressed: () => openChatLink(context, profile), child: const Text('go')),
            ),
          ),
        );
        await tester.tap(find.text('go'));
        await tester.pumpAndSettle();
        expect(find.byType(BottomSheet), findsOneWidget);
        expect(chatRuntime().windows.linkWindow.value, isNull);
        await tester.pumpWidget(const SizedBox());
      }
    });
  });
}

import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:torn_chat_ui/models/chat_faction_headlines.dart';
import 'package:torn_chat_ui/models/chat_models.dart';
import 'package:torn_chat_ui/providers/chat_controller.dart';
import 'package:torn_chat_ui/providers/chat_faction_headlines.dart';
import 'package:torn_chat_ui/providers/chat_prefs.dart';

import 'chat_fakes.dart';

void main() {
  useTempPathProvider();

  int seconds(DateTime at) => at.millisecondsSinceEpoch ~/ 1000;

  Map<String, dynamic> row(int id, {String importance = 'normal', int startIn = -3600, int endIn = 3600}) => {
    'id': id,
    'headline': 'Headline $id',
    'link': null,
    'type': 'faction',
    'importance': importance,
    'start_at': seconds(chatNow) + startIn,
    'end_at': seconds(chatNow) + endIn,
    'has_countdown': false,
  };

  List<ChatFactionHeadline> parse(List<Map<String, dynamic>> rows) => ChatFactionHeadline.parse({'headlines': rows})!;

  test('only live headlines show, urgent first then newest', () {
    final all = parse([
      row(1, startIn: -7200),
      row(2, startIn: -60),
      row(3, importance: 'urgent', startIn: -9000),
      row(4, startIn: 600),
      row(5, endIn: -1),
      row(6, endIn: 0),
    ]);
    expect([for (final h in chatHeadlinesShown(all, now: chatNow)) h.id], [3, 2, 1]);
    expect(
      [
        for (final h in chatHeadlinesShown(all, now: chatNow, closed: {3})) h.id,
      ],
      [2, 1],
    );
  });

  test('urgent only hides the normal ones, and everything once urgent ones close', () {
    final all = parse([row(1), row(2, importance: 'urgent'), row(3, importance: 'urgent', endIn: -1)]);
    expect([for (final h in chatHeadlinesShown(all, now: chatNow, urgentOnly: true)) h.id], [2]);
    expect(chatHeadlinesShown(all, now: chatNow, closed: {2}, urgentOnly: true), isEmpty);
  });

  test('the banner wakes at the next start or end', () {
    final all = parse([row(1, endIn: 900), row(2, startIn: 600), row(3, endIn: -60)]);
    expect(chatHeadlinesNextChange(all, chatNow), chatNow.add(const Duration(seconds: 600)));
    expect(
      chatHeadlinesNextChange(all, chatNow.add(const Duration(seconds: 700))),
      chatNow.add(const Duration(seconds: 900)),
    );
    expect(chatHeadlinesNextChange(all, chatNow.add(const Duration(hours: 1))), isNull);
  });

  test('countdowns wake when the shown minute changes, then every second', () {
    Map<String, dynamic> countdown(int id, int endIn) => {...row(id, endIn: endIn), 'has_countdown': true};
    expect(chatHeadlinesTick(parse([row(1, endIn: 30)]), chatNow), isNull);
    expect(chatHeadlinesTick(parse([countdown(1, 3725)]), chatNow), const Duration(seconds: 6));
    expect(chatHeadlinesTick(parse([countdown(1, 3730), countdown(2, 125)]), chatNow), const Duration(seconds: 6));
    expect(chatHeadlinesTick(parse([countdown(1, 60)]), chatNow), const Duration(seconds: 1));
    expect(chatHeadlinesTick(parse([countdown(1, 45)]), chatNow), const Duration(seconds: 1));
  });

  test('closed ids Torn stopped sending are forgotten', () {
    final all = parse([row(1), row(2)]);
    expect(chatHeadlinesClosedKept({1, 9}, all), {1});
  });

  test('rows without text or times are skipped, Torn links made absolute', () {
    final all = parse([
      {...row(1), 'link': '/factions.php?step=your#/tab=info'},
      {...row(2), 'headline': '   '},
      {...row(3), 'end_at': null},
      {...row(4), 'link': 'javascript:alert(1)'},
    ]);
    expect([for (final h in all) h.id], [1, 4]);
    expect(all.first.url, 'https://www.torn.com/factions.php?step=your#/tab=info');
    expect(all.last.url, isNull);
  });

  group('provider', () {
    late FakeChatSource source;
    late ChatPrefs prefs;
    late ChatController chat;

    setUp(() {
      source = FakeChatSource();
      prefs = ChatPrefs();
      chat = ChatController(source, prefs);
      source.emit(const ChatReadyEvent(1, myName: 'Me'));
    });

    tearDown(() => chat.dispose());

    test('an answer for the last account is dropped', () async {
      final answer = Completer<Map<String, dynamic>?>();
      prefs.closedHeadlines = {7};
      final headlines = ChatFactionHeadlines(
        chat,
        prefs,
        FakeChatApiHost(),
        fetch: () => answer.future,
        clock: () => chatNow,
      );
      chat.openConversation('faction');
      headlines.sync();
      source.emit(const ChatReadyEvent(2, myName: 'Other'));
      answer.complete({
        'headlines': [row(1)],
      });
      await Future<void>.delayed(Duration.zero);
      expect(headlines.shown, isEmpty);
      expect(prefs.closedHeadlines, {7});
    });

    test('a key without faction access stops asking', () async {
      var asked = 0;
      var now = chatNow;
      final headlines = ChatFactionHeadlines(
        chat,
        prefs,
        FakeChatApiHost(),
        fetch: () async {
          asked++;
          return {
            'error': {'code': 16, 'error': 'Access level of this key is not high enough'},
          };
        },
        clock: () => now,
      );
      chat.openConversation('faction');
      headlines.sync();
      await Future<void>.delayed(Duration.zero);
      now = now.add(const Duration(minutes: 11));
      headlines.sync();
      await Future<void>.delayed(Duration.zero);
      expect(asked, 1);
      expect(headlines.shown, isEmpty);
    });

    test('asks again after ten minutes and drops stale closed ids', () async {
      var asked = 0;
      var now = chatNow;
      prefs.closedHeadlines = {1, 7};
      final headlines = ChatFactionHeadlines(
        chat,
        prefs,
        FakeChatApiHost(),
        fetch: () async {
          asked++;
          return {
            'headlines': [row(1), row(2)],
          };
        },
        clock: () => now,
      );
      chat.openConversation('faction');
      headlines.sync();
      await Future<void>.delayed(Duration.zero);
      expect([for (final h in headlines.shown) h.id], [2]);
      expect(prefs.closedHeadlines, {1});

      now = now.add(const Duration(minutes: 5));
      headlines.sync();
      now = now.add(const Duration(minutes: 6));
      headlines.sync();
      await Future<void>.delayed(Duration.zero);
      expect(asked, 2);
    });
  });
}

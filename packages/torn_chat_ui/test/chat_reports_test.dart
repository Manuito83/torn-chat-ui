import 'package:flutter_test/flutter_test.dart';
import 'package:torn_chat_ui/models/chat_chain_report.dart';
import 'package:torn_chat_ui/models/chat_link_info.dart';
import 'package:torn_chat_ui/models/chat_links.dart';

import 'chat_fakes.dart';

const _code = 'd51ad4fe6be884b309b142e2d1d4f807';

Map<String, dynamic> _action(String action, int at, {Map? attacker, Map? defender, String text = ''}) => {
  'text': text,
  'timestamp': at,
  'action': action,
  'icon': 'x',
  'attacker': attacker,
  'defender': defender,
};

void main() {
  useTempPathProvider();

  ChatLink link(String url) => ChatLink.parse(url)!;

  group('report links', () {
    test('attack logs, chain reports and war reports carry their id', () {
      final log = link('https://www.torn.com/loader.php?sid=attackLog&ID=$_code');
      expect(log.kind, ChatLinkKind.attackLog);
      expect(log.logCode, _code);
      expect(link('torn.com/loader.php?sid=attacklog&id=${_code.toUpperCase()}').logCode, _code);
      expect(link('https://www.torn.com/page.php?sid=attackLog&ID=$_code').logCode, _code);

      final chain = link('https://www.torn.com/factions.php?step=chainreport&chainID=20946793');
      expect((chain.kind, chain.id), (ChatLinkKind.chainReport, 20946793));
      expect(link('https://www.torn.com/factions.php?chainid=7&step=ChainReport').id, 7);
      final real = link('https://www.torn.com/war.php?step=chainreport&chainID=71562373');
      expect((real.kind, real.id), (ChatLinkKind.chainReport, 71562373));

      final war = link('https://www.torn.com/war.php?step=rankreport&rankID=25579');
      expect((war.kind, war.id), (ChatLinkKind.warReport, 25579));
    });

    test('other pages on the same scripts stay generic', () {
      expect(link('https://www.torn.com/loader.php?sid=attackLog&ID=abc').kind, ChatLinkKind.torn);
      expect(link('https://www.torn.com/loader.php?sid=crimes').kind, ChatLinkKind.torn);
      expect(link('https://www.torn.com/war.php?step=rankreport').kind, ChatLinkKind.torn);
      expect(link('https://www.torn.com/factions.php?step=profile&ID=12').kind, ChatLinkKind.faction);
    });
  });

  group('report cards', () {
    test('an attack log shows the last action by time, with the totals', () {
      final duke = {'id': 4, 'name': 'Duke'};
      final bob = {'id': 5, 'name': 'Bob'};
      final info = ChatLinkInfo.attackLog({
        'attacklog': {
          'log': [
            _action('hosp', 120, attacker: duke, defender: bob),
            _action('hit', 100, attacker: duke, defender: bob),
            _action('missed', 110, attacker: duke, defender: bob),
          ],
          'summary': [
            {'id': 4, 'name': 'Duke', 'hits': 9, 'misses': 2, 'damage': 48210},
            {'id': 5, 'name': 'Bob', 'hits': 0, 'misses': 0, 'damage': 0},
          ],
        },
      })!;
      expect(info.title, 'Duke [4] hospitalized Bob [5]');
      expect(info.detail, '9 hits, 2 missed - 48,210 dmg');
    });

    test('attack log falls back to its text', () {
      final stealth = ChatLinkInfo.attackLog({
        'attacklog': {
          'log': [
            _action('mug', 5, defender: {'id': 5, 'name': 'Bob'}),
          ],
          'summary': const [],
        },
      })!;
      expect(stealth.title, 'Someone mugged Bob [5]');
      expect(stealth.detail, isNull);

      final ended = ChatLinkInfo.attackLog({
        'attacklog': {
          'log': [_action('stalemate', 5, text: 'Duke and Bob stalemated')],
          'summary': const [],
        },
      })!;
      expect(ended.title, 'Duke and Bob stalemated');
      expect(
        ChatLinkInfo.attackLog({
          'attacklog': {'log': [], 'summary': []},
        }),
        isNull,
      );
    });

    test('a lost attack names the loser first', () {
      ChatLinkInfo lost(Map winner, Map loser, String text) => ChatLinkInfo.attackLog({
        'attacklog': {
          'log': [_action('lost', 5, attacker: winner, defender: loser, text: text)],
          'summary': const [],
        },
      })!;
      final bob = {'id': 5, 'name': 'Bob'};
      expect(lost({'id': 4, 'name': 'Duke'}, bob, 'Bob lost to Duke').title, 'Bob [5] lost to Duke [4]');
      expect(lost({'id': 4, 'name': null}, bob, 'Bob lost to Someone').title, 'Bob lost to Someone');
    });

    test('a chain report shows hits, respect, length and who took part', () {
      final report = ChatChainReport.parse(chainReportJson()['chainreport'])!;
      final info = ChatLinkInfo.chainReport(report, DateTime.fromMillisecondsSinceEpoch(1700100000 * 1000));
      expect(info.title, 'Chain 250 - 1,842 respect - 3h 12m');
      expect(info.detail, '32 attackers - best hit 48.2');
      expect(info.settled, isTrue);
      expect(ChatLinkInfo.chainReport(report, DateTime.fromMillisecondsSinceEpoch(1700011600 * 1000)).settled, isFalse);
      expect(ChatChainReport.parse(<String, dynamic>{}), isNull);
    });

    test('attackers sort by each column', () {
      ChatChainAttacker who(int id, double respect, int hits, {double best = 0}) => ChatChainAttacker(
        id: id,
        respect: respect,
        average: respect / hits,
        best: best,
        hits: ChatChainHits(total: hits, leave: hits),
      );
      final list = [who(1, 30, 10, best: 9), who(2, 90, 40, best: 2), who(3, 50, 40, best: 5), who(4, 70, 10, best: 1)];
      List<int> ids(ChatAttackerSort by, bool down) => [for (final a in sortAttackers(list, by, down)) a.id];

      expect(ids(ChatAttackerSort.hits, true), [2, 3, 4, 1]);
      expect(ids(ChatAttackerSort.hits, false), [1, 4, 3, 2]);
      expect(ids(ChatAttackerSort.respect, true), [2, 4, 3, 1]);
      expect(ids(ChatAttackerSort.best, true), [1, 3, 2, 4]);
      expect(ids(ChatAttackerSort.average, true), [4, 1, 2, 3]);
      expect(list.map((a) => a.id), [1, 2, 3, 4]);
    });

    test('a war report names the winner and the rank change', () {
      Map<String, dynamic> side(int id, String name, int score, String before, String after) => {
        'id': id,
        'name': name,
        'score': score,
        'rank': {'before': before, 'after': after},
      };
      final report = {
        'rankedwarreport': {
          'id': 25579,
          'end': 1700000000,
          'winner': 111,
          'forfeit': false,
          'factions': [
            side(111, 'Natural Selection', 3120, 'Platinum', 'Diamond'),
            side(222, 'Umbrella', 2980, 'Platinum', 'Gold'),
          ],
        },
      };
      final info = ChatLinkInfo.warReport(report)!;
      expect(info.title, 'Natural Selection 3,120 : 2,980 Umbrella');
      expect(info.detail, 'Natural Selection won - Platinum to Diamond');
      expect(info.settled, isTrue);
    });
  });
}

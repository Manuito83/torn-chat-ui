import 'package:flutter_test/flutter_test.dart';
import 'package:torn_chat_ui/models/chat_price_check.dart';
import 'package:torn_chat_ui/models/chat_price_trend.dart';
import 'package:torn_chat_ui/widgets/chat_scope.dart';

import 'chat_fakes.dart';

Map<String, dynamic> _history(String key, List<int> newestFirst) => {
  key: [
    for (final (i, price) in newestFirst.indexed)
      {'timestamp': 1797638400 - i * 86400, 'price': price, 'circulation': 9671498},
  ],
};

void main() {
  test('change runs from the oldest day to the newest', () {
    final trend = ChatPriceTrend.parse(_history('itemhistory', [920000, 950000, 1000000]), 'itemhistory')!;
    expect(trend.prices, [1000000, 950000, 920000]);
    expect(trend.changeText, '3d: -8.0%');
    expect(trend.average, 956667);
  });

  test('a rise gets a plus, a tiny drop reads as flat', () {
    expect(ChatPriceTrend.parse(_history('x', [33500, 33000]), 'x')!.changeText, '2d: +1.5%');
    expect(ChatPriceTrend.parse(_history('x', [99999, 100000]), 'x')!.changeText, '2d: 0.0%');
  });

  test('one usable day is no trend', () {
    expect(ChatPriceTrend.parse(_history('itemhistory', [834411, 0]), 'itemhistory'), isNull);
    expect(ChatPriceTrend.parse({'error': 'x'}, 'itemhistory'), isNull);
  });

  test('points ask their own history once in a while', () async {
    final api = FakeChatApiHost()..tornV2 = _history('pointshistory', [33344, 33186]);
    resetTestChat(fakeChatRuntime(apiHost: api));
    addTearDown(resetTestChat);
    final previews = chatRuntime().previews..resetForTests();
    addTearDown(previews.resetForTests);

    final first = await previews.priceTrend(ChatPriceCheck.pointsId, () => true);
    final again = await previews.priceTrend(ChatPriceCheck.pointsId, () => true);
    expect(first?.prices, [33186, 33344]);
    expect(identical(first, again), isTrue);
    expect(api.calls, ['tornV2 /market/pointshistory']);
  });
}

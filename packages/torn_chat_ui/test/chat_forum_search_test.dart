import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:torn_chat_ui/models/chat_forum_search.dart';
import 'package:torn_chat_ui/widgets/chat_forum_search.dart';
import 'package:torn_chat_ui/widgets/chat_scope.dart';

import 'chat_fakes.dart';

Map<String, dynamic> _hit(int id, String title, {int thread = 16626032}) => {
  'id': id,
  'thread_id': thread,
  'author': {'id': 4218690, 'username': 'Lines', 'karma': 8},
  'is_topic': false,
  'created_time': 1797763307,
  'content': 'Update v3.15.5 is live!\n\nFixed travel detection',
  'likes': 0,
  'dislikes': 0,
  'thread_title': title,
  'forum_id': 67,
};

Map<String, dynamic> _page(List<Map<String, dynamic>> hits, {String? next}) => {
  'search': hits,
  '_metadata': {
    'links': {'prev': null, 'next': next},
    'total': 36,
  },
};

void main() {
  test('a page keeps its hits and the next cursor', () {
    final page = ChatForumSearchPage.fromJson(
      _page([
        _hit(1, 'War HUD'),
        {'id': 'bad'},
      ], next: 'https://api.torn.com/v2/forum/search?&target=4218690&stripTags=true&cursor=eyJpZCI6Mjc3NjQ2NDF9'),
    )!;
    expect(
      [for (final h in page.hits) (h.post.id, h.threadId, h.forumId, h.post.author)],
      [(1, 16626032, 67, 'Lines')],
    );
    expect(page.next, 'eyJpZCI6Mjc3NjQ2NDF9');
    expect(page.total, 36);
    expect(ChatForumSearchPage.fromJson(_page([]))!.next, isNull);
    expect(ChatForumSearchPage.fromJson({'error': 'x'}), isNull);
  });

  test('search needs words or an author', () {
    expect(ChatForumSearch.query(text: '  '), isNull);
    expect(ChatForumSearch.query(author: 7), {'target': '7'});
    expect(ChatForumSearch.query(text: ' +war -hud ', author: 7), {'name': '+war -hud', 'target': '7'});
  });

  test('later pages skip posts already shown', () {
    final first = ChatForumSearchPage.fromJson(_page([_hit(1, 'A'), _hit(2, 'B')]))!.hits;
    final more = ChatForumSearchPage.fromJson(_page([_hit(2, 'B'), _hit(3, 'C')]))!.hits;
    expect([for (final h in ChatForumSearch.merge(first, more)) h.post.id], [1, 2, 3]);
  });

  test('snippet is one line cut at a word', () {
    final hit = ChatForumHit.fromJson({..._hit(1, 'A'), 'content': 'one two\n\nthree four five'})!;
    expect(hit.snippet(), 'one two three four five');
    expect(hit.snippet(14), 'one two three...');
  });

  testWidgets('load more repeats the search with its cursor, a spent limit keeps the results', (tester) async {
    final api = FakeChatApiHost()
      ..tornV2 = _page([_hit(1, 'War HUD')], next: 'https://api.torn.com/v2/forum/search?name=hud&cursor=next1');
    resetTestChat(fakeChatRuntime(apiHost: api));
    addTearDown(resetTestChat);
    addTearDown(() => chatRuntime().previews.resetForTests());
    String? added;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => showChatForumSearch(context, text: 'hud', onInsert: (link) => added = link),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(api.lastQuery, {'name': 'hud'});
    expect(find.text('War HUD'), findsOneWidget);

    api.tornV2 = {
      'error': {'code': 5, 'error': 'Too many requests'},
    };
    await tester.enterText(find.byType(TextField), 'typed later');
    await tester.tap(find.text('Load more'));
    await tester.pumpAndSettle();
    expect(api.lastQuery, {'name': 'hud', 'cursor': 'next1'});
    expect(find.text('War HUD'), findsOneWidget);
    expect(find.textContaining('Too many forum searches'), findsOneWidget);

    await tester.tap(find.byTooltip('Add link to message'));
    expect(added, 'https://www.torn.com/forums.php#/p=threads&f=67&t=16626032&b=0&a=0&to=1');
  });
}

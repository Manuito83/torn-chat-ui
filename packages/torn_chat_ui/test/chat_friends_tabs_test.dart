import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:torn_chat_ui/models/chat_faction_roster.dart';
import 'package:torn_chat_ui/models/chat_models.dart';
import 'package:torn_chat_ui/models/chat_status.dart';
import 'package:torn_chat_ui/providers/chat_api.dart';
import 'package:torn_chat_ui/providers/chat_controller.dart';
import 'package:torn_chat_ui/widgets/chat_friends_sheet.dart';
import 'package:torn_chat_ui/widgets/chat_scope.dart';

import 'chat_fakes.dart';

final _now = DateTime.now();

ChatFactionMember _member(
  int id,
  String name,
  String action, {
  String state = 'Okay',
  String description = 'Okay',
  Duration? left,
}) => ChatFactionMember(
  id: id,
  name: name,
  position: 'Member',
  level: 50,
  daysInFaction: 100,
  lastAction: (status: action, timestamp: 1760000000, relative: 'x'),
  status: (
    state: state,
    description: description,
    details: '',
    until: left == null ? 0 : _now.add(left).millisecondsSinceEpoch ~/ 1000,
  ),
);

class _Rosters implements ChatApi {
  _Rosters([this.members]);

  final List<ChatFactionMember>? members;
  final asked = <String>[];

  @override
  Future<List<(ChatUser, ChatLastAction)>?> roster(String roomId) async {
    asked.add(roomId);
    if (roomId == 'faction') {
      chatRuntime().roster.setMembers(
        members ?? [_member(1, 'Zed', 'Offline'), _member(2, 'Amy', 'Online'), _member(3, 'Bob', 'Online')],
      );
    }
    return [(const ChatUser(id: 9, name: 'Worker'), const ChatLastAction(ChatPresence.online, null))];
  }

  @override
  Future<List<(ChatUser, ChatLastAction)>?> friends() async => [];

  @override
  Future<ChatLastAction?> lastAction(int userId) async => null;
}

Future<void> _open(WidgetTester tester, _Rosters api, String tab, {bool settle = true}) async {
  chatRuntime().prefs.friendsTab = tab;
  tester.view.physicalSize = const Size(1080, 2400);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final chat = ChatController(FakeChatSource(), null, api);
  addTearDown(chat.dispose);
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: ChangeNotifierProvider<ChatController>.value(
          value: chat,
          child: ChatFriendsSheet(api: api),
        ),
      ),
    ),
  );
  // Settling never ends once a countdown ticks
  if (settle) {
    await tester.pumpAndSettle();
  } else {
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
  }
}

Iterable<String?> _names(WidgetTester tester) => tester
    .widgetList<ListTile>(find.byType(ListTile))
    .map((t) => ((t.title as Row).children.first as Expanded).child)
    .map((w) => (w as Text).data);

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    chatRuntime().api.companyCache = null;
    chatRuntime().prefs.friendsSort = 'status';
    chatRuntime().roster.members = const [];
    chatRuntime().roster.membersAt = null;
  });

  testWidgets('faction tab lists its members online first', (tester) async {
    final api = _Rosters();
    await _open(tester, api, 'faction');
    expect(api.asked, ['faction']);
    expect(_names(tester), ['Amy', 'Bob', 'Zed']);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('company is asked only when opened, once within the cache', (tester) async {
    final api = _Rosters();
    await _open(tester, api, 'torn');
    expect(api.asked, isEmpty);

    await tester.tap(find.text('Company'));
    await tester.pumpAndSettle();
    expect(api.asked, ['company']);
    expect(find.text('Worker'), findsOneWidget);

    await tester.tap(find.text('Chat'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Company'));
    await tester.pumpAndSettle();
    expect(api.asked, ['company']);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('fresh faction data is not asked again', (tester) async {
    final api = _Rosters();
    chatRuntime().roster.setMembers([_member(2, 'Amy', 'Online')]);
    await _open(tester, api, 'faction');
    expect(api.asked, isEmpty);
    expect(find.text('Amy'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  final mixed = [
    _member(1, 'Zed', 'Offline', state: 'Hospital', left: const Duration(hours: 1)),
    _member(2, 'Amy', 'Online'),
    _member(3, 'Bob', 'Offline'),
    _member(4, 'Cal', 'Online', state: 'Traveling', description: 'Traveling to Japan'),
    _member(5, 'Dan', 'Online', state: 'Hospital', left: const Duration(minutes: 5)),
    _member(6, 'Eve', 'Idle', state: 'Jail', left: const Duration(minutes: 20)),
    _member(7, 'Fay', 'Online', state: 'Abroad', description: 'In Japan'),
  ];

  testWidgets('status order', (tester) async {
    final api = _Rosters(mixed);
    await _open(tester, api, 'faction', settle: false);
    expect(_names(tester), ['Amy', 'Bob', 'Dan', 'Zed', 'Eve', 'Cal', 'Fay']);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('remembers the chosen order', (tester) async {
    final calm = [
      _member(2, 'Amy', 'Online'),
      _member(3, 'Bob', 'Offline'),
      _member(4, 'Cal', 'Online', state: 'Traveling', description: 'Traveling to Japan'),
      _member(7, 'Fay', 'Online', state: 'Abroad', description: 'In Japan'),
    ];
    await _open(tester, _Rosters(calm), 'faction');
    expect(_names(tester), ['Amy', 'Bob', 'Cal', 'Fay']);
    await tester.tap(find.byTooltip('Sort by'));
    await tester.pumpAndSettle();
    await tester.tap(find.descendant(of: find.byType(PopupMenuItem<String>), matching: find.text('Online')));
    await tester.pumpAndSettle();
    expect(_names(tester), ['Amy', 'Cal', 'Fay', 'Bob']);
    await tester.pumpWidget(const SizedBox());

    await _open(tester, _Rosters(calm), 'faction');
    expect(_names(tester), ['Amy', 'Cal', 'Fay', 'Bob']);
    await tester.pumpWidget(const SizedBox());
  });

  test('past until', () {
    final now = DateTime.utc(2026, 10, 19, 12);
    final out = ChatPlayerStatus.from('Hospital', 'In hospital', now.millisecondsSinceEpoch ~/ 1000 - 10)!;
    final still = ChatPlayerStatus.from('Hospital', 'In hospital', now.millisecondsSinceEpoch ~/ 1000 + 90)!;
    expect(out.left(now), isNull);
    expect(out.label(now), 'Hospital');
    expect(still.label(now), 'Hospital 1m 30s');
    expect(ChatPlayerStatus.compare(still, out, now), isNegative);
    expect(ChatPlayerStatus.compare(out, ChatPlayerStatus.from('Okay', 'Okay', null), now), isPositive);
  });

  test('a flight back says where it comes from', () {
    final now = DateTime.utc(2026, 11, 6);
    expect(ChatPlayerStatus.from('Traveling', 'Traveling from UAE to Torn', null)!.label(now), 'From UAE');
  });

  test('short trip line', () {
    expect(ChatPlayerStatus.trip('Traveling from Torn to Japan'), 'Traveling to Japan');
    expect(ChatPlayerStatus.trip('Traveling to Mexico'), 'Traveling to Mexico');
    expect(ChatPlayerStatus.trip('Returning to Torn from Switzerland'), 'Traveling from Switzerland');
    expect(ChatPlayerStatus.trip('Traveling from United Kingdom to Torn'), 'Traveling from United Kingdom');
    expect(ChatPlayerStatus.trip('In Mexico'), isNull);
  });
}

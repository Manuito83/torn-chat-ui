import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:get/get.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../models/chat_faction_events.dart';
import '../models/chat_faction_roster.dart';
import '../models/chat_forum.dart';
import '../models/chat_item_price.dart';
import '../models/chat_models.dart';
import '../models/chat_source.dart';
import '../models/chat_status.dart';
import '../providers/chat_api_host.dart';
import '../providers/chat_platform_host.dart';
import '../providers/chat_prefs.dart';
import '../widgets/chat_feature_slots.dart';
import '../widgets/chat_scope.dart';

final chatNow = DateTime(2026, 10, 14, 12);

class FakeChatSource implements ChatSource {
  FakeChatSource({bool sync = true}) : _events = StreamController<ChatEvent>.broadcast(sync: sync);

  final StreamController<ChatEvent> _events;
  final List<String> calls = [];
  final List<({String roomId, String content, String reqId})> sent = [];
  Object? olderError;
  bool tornAccepts = true;

  void emit(ChatEvent event) => _events.add(event);

  int count(String call) => calls.where((c) => c == call || c.startsWith('$call ')).length;

  @override
  bool available = true;

  @override
  ChatRoomCalls roomCalls = const ChatRoomCalls();

  @override
  Stream<ChatEvent> get events => _events.stream;

  @override
  Future<void> loadOlder(String roomId, DateTime before) async {
    calls.add('loadOlder $roomId');
    if (olderError != null) throw olderError!;
  }

  @override
  Future<void> send(String roomId, String content, String reqId) async {
    calls.add('send $roomId');
    sent.add((roomId: roomId, content: content, reqId: reqId));
  }

  @override
  Future<bool> block(int userId) async {
    calls.add('block $userId');
    return tornAccepts;
  }

  @override
  Future<bool> unblock(int userId) async {
    calls.add('unblock $userId');
    return tornAccepts;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) {
    final name = invocation.memberName.toString().split('"')[1];
    calls.add([name, ...invocation.positionalArguments].join(' '));
    return Future<void>.value();
  }
}

ChatMessage chatMessage(
  String id,
  String roomId, {
  int sender = 2,
  String name = 'Bravo',
  String? text,
  DateTime? at,
  String? reqId,
  ChatMessageState state = ChatMessageState.sent,
}) => ChatMessage(
  id: id,
  reqId: reqId,
  roomId: roomId,
  sender: ChatUser(id: sender, name: name),
  content: text ?? 'text $id',
  createdAt: at ?? chatNow,
  state: state,
);

Map<String, dynamic> _attacker(int id, double total, int hits) => {
  'id': id,
  'respect': {'total': total, 'average': total / hits, 'best': total / hits},
  'attacks': {'total': hits},
};

Map<String, dynamic> chainReportJson({int id = 20946793, int start = 1700000000, int end = 1700011520, int me = 7}) => {
  'chainreport': {
    'id': id,
    'faction_id': 10,
    'start': start,
    'end': end,
    'details': {'chain': 250, 'respect': 1842.4, 'best': 48.2},
    'attackers': [for (var i = 0; i < 32; i++) _attacker(i == 3 ? me : 100 + i, 300.0 - i * 5, 30 - i ~/ 2)],
    'non_attackers': [5],
  },
};

class FakeChatApiHost extends ChatApiHost {
  @override
  int playerId = 0;

  final List<String> calls = [];
  ({Map<String, dynamic>? data, int? errorId}) profile = (data: null, errorId: null);
  ({Map<String, dynamic>? data, int? errorId}) bazaar = (data: null, errorId: null);
  Map<String, dynamic>? tornV2;
  Map<String, String>? lastQuery;
  ChatItemCatalog? catalog;
  List<ChatFactionMember>? members;
  ({List<ChatFactionNewsItem>? news, int? errorId}) news = (news: null, errorId: null);
  ({int hits, int timeout, int? errorId})? enemyChain;
  ChatForumThreadInfo? forumThread;
  Map<int, ChatForumSectionInfo>? forumSections;
  ({List<Object> listings, int? cacheTimestamp})? marketItem;
  List<(ChatUser, ChatLastAction)>? employees;
  List<(ChatUser, ChatLastAction)>? friends;
  ChatPlayerBars? bars;

  @override
  Future<({Map<String, dynamic>? data, int? errorId})> fetchPlayerProfile(int id, {required String selections}) async {
    calls.add('profile $id $selections');
    return profile;
  }

  @override
  Future<({Map<String, dynamic>? data, int? errorId})> fetchBazaar(int sellerId) async {
    calls.add('bazaar $sellerId');
    return bazaar;
  }

  @override
  Future<Map<String, dynamic>?> fetchTornV2(
    String path, {
    String? selections,
    Map<String, String>? query,
    bool keepError = false,
  }) async {
    calls.add('tornV2 $path${selections == null ? '' : '?$selections'}');
    lastQuery = query;
    return tornV2;
  }

  @override
  Future<ChatItemCatalog?> fetchItemsCatalog() async {
    calls.add('catalog');
    return catalog;
  }

  @override
  Future<List<ChatFactionMember>?> fetchFactionMembers(int factionId, {bool fresh = false}) async {
    calls.add('members $factionId');
    return members;
  }

  @override
  Future<({List<ChatFactionNewsItem>? news, int? errorId})> fetchOwnFactionNews() async {
    calls.add('news');
    return news;
  }

  @override
  Future<({int hits, int timeout, int? errorId})?> fetchEnemyChain(int enemyFactionId) async {
    calls.add('chain $enemyFactionId');
    return enemyChain;
  }

  @override
  Future<ChatForumThreadInfo?> fetchForumThread(int threadId) async {
    calls.add('thread $threadId');
    return forumThread;
  }

  @override
  Future<Map<int, ChatForumSectionInfo>?> fetchForumSections() async {
    calls.add('sections');
    return forumSections;
  }

  @override
  Future<({List<Object> listings, int? cacheTimestamp})?> fetchMarketItem(int itemId) async {
    calls.add('market $itemId');
    return marketItem;
  }

  @override
  Future<List<(ChatUser, ChatLastAction)>?> fetchCompanyEmployees() async {
    calls.add('employees');
    return employees;
  }

  @override
  Future<List<(ChatUser, ChatLastAction)>?> fetchTornFriends() async {
    calls.add('friends');
    return friends;
  }

  /// Empty cache, only forced calls answer
  @override
  Future<ChatPlayerBars?> fetchOwnBars({bool force = false}) async {
    calls.add(force ? 'bars force' : 'bars');
    return force ? bars : null;
  }
}

class FakeChatPlatformHost extends ChatPlatformHost {
  final ValueNotifier<Rect?> splitDivider = ValueNotifier(null);
  bool _engineOn = false;

  /// Null keeps what the base host offers
  final ValueNotifier<Set<ChatLauncher>?> offeredLaunchers = ValueNotifier(null);

  @override
  Set<ChatLauncher> get launchers => offeredLaunchers.value ?? super.launchers;

  @override
  Listenable? get launchersChanges => offeredLaunchers;

  @override
  bool webChatPerTab = true;

  @override
  String get appName => 'Torn App';

  @override
  bool get engineEnabled => true;

  @override
  bool get engineActive => _engineOn;

  @override
  void startEngine() => _engineOn = true;

  @override
  Future<void> stopEngine() async => _engineOn = false;

  @override
  final GlobalKey<NavigatorState> navigatorKey = GlobalKey<NavigatorState>();

  @override
  final ValueNotifier<bool> browserTabMissing = ValueNotifier(false);

  @override
  final ValueNotifier<bool> browserTabExists = ValueNotifier(false);

  @override
  Future<void> openUrl(String url, {bool newTab = false, bool longTap = false, bool forceApp = false}) async {}

  @override
  Future<void> openTornHome({bool keepChat = false}) async {}

  @override
  Future<void> openSharedLink(String url) async {}

  @override
  ChatWebViewConfig webViewConfigOf(BuildContext context) => (
    hardwareAcceleration: false,
    userAgent: '',
    androidScale: 0,
    iosPinch: false,
    remoteDebugging: false,
    renderProcessGone: false,
  );

  @override
  ValueListenable<Rect?> splitDividerOf(BuildContext context) => splitDivider;

  @override
  ChatAppTheme themeOf(BuildContext context, {bool listen = true}) =>
      Theme.of(context).brightness == Brightness.light ? ChatAppTheme.light : ChatAppTheme.dark;

  final ValueNotifier<({bool tornTime, bool h12})> clockSetting = ValueNotifier((tornTime: false, h12: false));

  /// Listening needs it in a ChangeNotifierProvider
  @override
  ({bool tornTime, bool h12}) clockSettingOf(BuildContext context, {bool listen = true}) => listen
      ? context.select<ValueNotifier<({bool tornTime, bool h12})>?, ({bool tornTime, bool h12})>(
          (n) => n?.value ?? clockSetting.value,
        )
      : clockSetting.value;
}

/// Temp folder answering path_provider calls
class FakeTempPathDir {
  static const channel = MethodChannel('plugins.flutter.io/path_provider');

  late Directory dir;

  void create() => dir = Directory.systemTemp.createTempSync('chat_test');

  Future<Object?> answer(MethodCall call) async => dir.path;

  void delete() => dir.deleteSync(recursive: true);
}

ChatRuntime resetTestChat([ChatRuntime? chat]) {
  Get.reset();
  // ignore: invalid_use_of_visible_for_testing_member
  return registerChatRuntime(chat ?? fakeChatRuntime())..session.engineOverride = true;
}

/// Chat on fakes, engine never started
ChatRuntime fakeChatRuntime({ChatApiHost? apiHost, ChatPlatformHost? platformHost, ChatFeatureSlots? slots}) =>
    ChatRuntime(
      apiHost: apiHost ?? FakeChatApiHost(),
      platformHost: platformHost ?? (FakeChatPlatformHost()..offeredLaunchers.value = ChatLauncher.values.toSet()),
      slots: slots,
      source: FakeChatSource()..available = false,
    );

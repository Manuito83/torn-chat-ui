import 'package:flutter/foundation.dart';

import '../models/chat_faction_events.dart';
import '../models/chat_faction_roster.dart';
import '../models/chat_forum.dart';
import '../models/chat_item_price.dart';
import '../models/chat_models.dart';
import '../models/chat_status.dart';

abstract class ChatApiHost {
  const ChatApiHost();

  int get playerId;

  /// Null blocks the chat until a user exists
  int? get factionId => null;

  int? get companyId => null;

  int? get companyType => null;

  String? get ownApiKey => null;

  String? get factionName => null;

  /// Null blocks the chat until a user exists
  ValueListenable<bool>? get apiKeyValid => ValueNotifier(true);

  Future<String?> fetchOwnFactionEmblem() async => null;

  /// Own chain, zeros when idle
  ({int current, int seconds}) get ownChain => (current: 0, seconds: 0);

  /// Last minute's call count, at each call
  Stream<int> get apiCallCounts => const Stream.empty();

  Future<({Map<String, dynamic>? data, int? errorId})> fetchPlayerProfile(int id, {required String selections});

  Future<({Map<String, dynamic>? data, int? errorId})> fetchBazaar(int sellerId);

  /// Errors as {error: {code, error}} with keepError
  Future<Map<String, dynamic>?> fetchTornV2(
    String path, {
    String? selections,
    Map<String, String>? query,
    bool keepError = false,
  });

  Future<ChatItemCatalog?> fetchItemsCatalog();

  /// Any faction, or ours with ChatLink.ownFaction
  Future<List<ChatFactionMember>?> fetchFactionMembers(int factionId, {bool fresh = false});

  Future<({List<ChatFactionNewsItem>? news, int? errorId})> fetchOwnFactionNews();

  /// Null without an answer
  Future<({int hits, int timeout, int? errorId})?> fetchEnemyChain(int enemyFactionId);

  Future<ChatForumThreadInfo?> fetchForumThread(int threadId);

  Future<Map<int, ChatForumSectionInfo>?> fetchForumSections();

  Future<({List<Object> listings, int? cacheTimestamp})?> fetchMarketItem(int itemId);

  Future<List<(ChatUser, ChatLastAction)>?> fetchCompanyEmployees();

  Future<List<(ChatUser, ChatLastAction)>?> fetchTornFriends();

  /// Cached bars, or a fresh call with force
  Future<ChatPlayerBars?> fetchOwnBars({bool force = false});
}

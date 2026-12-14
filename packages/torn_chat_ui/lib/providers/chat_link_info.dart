import 'dart:async';
import 'dart:collection';
import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:get/get.dart' hide Response;
import 'package:torn_chat_core/chat_time.dart' show dataAgeText;

import '../models/chat_chain_report.dart';
import '../models/chat_forum.dart';
import '../models/chat_forum_search.dart';
import '../models/chat_item_aliases.dart';
import '../models/chat_item_price.dart';
import '../models/chat_link_info.dart';
import '../models/chat_links.dart';
import '../models/chat_price_check.dart';
import '../models/chat_price_trend.dart';
import 'chat_api_host.dart';
import 'chat_bazaar_controller.dart';
import 'chat_player_card.dart';
import 'chat_stats_host.dart';

class _Job<T> {
  final Future<T?> Function() task;
  final List<bool Function()> wanted;
  final Completer<T?> done = Completer();
  bool dropped = false;

  _Job(this.task, bool Function() first) : wanted = [first];

  bool get alive => wanted.any((w) => w());
}

// Expiring value, retried after failure
class _Cached<T> {
  _Cached(this.life, this.fetch, {this.keepStale = false});

  final Duration life;
  final Future<T?> Function() fetch;
  final bool keepStale;
  (DateTime, T)? _known;
  Future<T?>? _loading;
  DateTime? _retry;

  Future<T?> get() async {
    final known = _known;
    if (known != null && DateTime.now().isBefore(known.$1)) return known.$2;
    final stale = keepStale ? known?.$2 : null;
    final retry = _retry;
    if (retry != null && DateTime.now().isBefore(retry)) return stale;
    return _loading ??= _refresh(stale).whenComplete(() => _loading = null);
  }

  Future<T?> _refresh(T? stale) async {
    T? value;
    try {
      value = await fetch();
    } catch (_) {}
    final now = DateTime.now();
    if (value != null) _known = (now.add(life), value);
    _retry = value == null ? now.add(const Duration(minutes: 5)) : null;
    return value ?? stale;
  }

  void reset() {
    _known = null;
    _loading = null;
    _retry = null;
  }
}

class _Queue {
  Duration gap;
  int perMinute;
  final ListQueue<_Job> _jobs = ListQueue();
  final ListQueue<DateTime> _recent = ListQueue();
  bool _running = false;
  int _epoch = 0;

  _Queue(this.gap, this.perMinute);

  void add(_Job job) {
    _jobs.addFirst(job);
    if (!_running) _run();
  }

  /// Pending jobs end as dropped
  void reset(Duration gap, int perMinute) {
    this.gap = gap;
    this.perMinute = perMinute;
    for (final job in _jobs) {
      job.dropped = true;
      job.done.complete(null);
    }
    _jobs.clear();
    _recent.clear();
    _epoch++;
    _running = false;
  }

  Future<void> _run() async {
    final epoch = _epoch;
    _running = true;
    while (_jobs.isNotEmpty && epoch == _epoch) {
      final job = _jobs.removeFirst();
      if (!job.alive) {
        job.dropped = true;
        job.done.complete(null);
        continue;
      }
      while (_recent.isNotEmpty && DateTime.now().difference(_recent.first) > const Duration(minutes: 1)) {
        _recent.removeFirst();
      }
      if (_recent.length >= perMinute) {
        _jobs.addFirst(job);
        await Future.delayed(const Duration(minutes: 1) - DateTime.now().difference(_recent.first));
        continue;
      }
      _recent.add(DateTime.now());
      try {
        job.done.complete(await job.task());
      } catch (e, trace) {
        job.done.completeError(e, trace);
      }
      await Future.delayed(gap);
    }
    if (epoch == _epoch) _running = false;
  }
}

/// Item names and nicknames, once per catalog
class ChatCatalogCache {
  (ChatItemCatalog, List<(String, int, ChatCatalogItem)>)? _names;
  (ChatItemCatalog, List<ChatItemAlias>, List<(String, int, ChatCatalogItem)>)? _aliases;

  ChatItemCatalog? get loadedCatalog => _names?.$1;

  ChatCatalogLookup lookup(ChatItemCatalog catalog, List<ChatItemAlias> aliases) {
    var names = _names;
    if (names == null || !identical(names.$1, catalog)) _names = names = (catalog, ChatPriceCheck.sortedNames(catalog));
    var found = _aliases;
    if (found == null || !identical(found.$1, catalog) || !identical(found.$2, aliases)) {
      _aliases = found = (catalog, aliases, ChatItemAliases.entries(aliases, catalog));
    }
    return (names: names.$2, aliases: found.$3);
  }
}

class ChatLinkPreviews {
  ChatLinkPreviews(this._api, this._playerCards, this._stats);

  static const int _maxEntries = 400;
  static const int _pageBytes = 256 * 1024;

  final ChatApiHost _api;
  final ChatPlayerCards _playerCards;
  final ChatStatsHost _stats;
  final ChatCatalogCache catalogCache = ChatCatalogCache();

  late Future<Map<String, dynamic>?> Function(int id) fetchFaction = _faction;
  late Future<Map<String, dynamic>?> Function(int id) fetchCompany = _company;
  late Future<ChatItemCatalog?> Function() fetchItems = _api.fetchItemsCatalog;
  late Future<Map<int, ChatForumSectionInfo>?> Function() fetchForumSections = _api.fetchForumSections;
  late Future<ChatForumThreadInfo?> Function(int id) fetchThread = _api.fetchForumThread;
  Future<String?> Function(Uri uri) fetchPage = _page;
  Future<Map<String, dynamic>?> Function(String id) fetchVideo = _video;
  late Future<(List<Object>, int?)?> Function(int id) fetchMarket = _market;
  late Future<ChatPriceTrend?> Function(int id) fetchTrend = _trend;
  late Future<Map<String, dynamic>?> Function(String code) fetchAttackLog = _attackLog;
  late Future<Map<String, dynamic>?> Function(int id) fetchChainReport = _chainReport;
  late Future<Map<String, dynamic>?> Function(int id) fetchWarReport = _warReport;
  late Future<Map<String, dynamic>?> Function() fetchOwnChainReport = _ownChainReport;
  late Future<Map<String, dynamic>?> Function() fetchOwnWars = _ownWars;

  final LinkedHashMap<String, (DateTime, ChatLinkInfo?)> _cache = LinkedHashMap();
  final Map<String, _Job<ChatLinkInfo>> _loading = {};
  final Map<int, DateTime> _ffAsked = {};
  final Map<int, (DateTime, List<Object>?, int?)> _markets = {};
  final Map<int, _Job<(List<Object>, int?)>> _marketLoading = {};
  final Map<int, (DateTime, ChatPriceTrend?)> _trends = {};
  final Map<int, _Job<ChatPriceTrend>> _trendLoading = {};
  final Map<String, DateTime> _inventoryTried = {};
  final Map<String, Future<void>> _inventoryRunning = {};
  int _generation = 0;
  late final _sections = _Cached<Map<int, ChatForumSectionInfo>>(
    const Duration(hours: 12),
    () => fetchForumSections(),
    keepStale: true,
  );
  late final _catalog = _Cached<ChatItemCatalog>(const Duration(hours: 1), () => fetchItems());

  final _Queue _torn = _Queue(const Duration(milliseconds: 1200), 20);
  final _Queue _web = _Queue(const Duration(milliseconds: 300), 30);
  final _Queue _ff = _Queue(const Duration(milliseconds: 500), 20);

  final Set<String> asked = {};

  static const int _busyCalls = 70;

  late int Function() pdaCalls = _pdaCalls;
  final ListQueue<DateTime> _pdaRecent = ListQueue();
  StreamSubscription<int>? _pdaWatch;

  bool get busy => pdaCalls() > _busyCalls;

  int _pdaCalls() {
    if (_pdaWatch == null) {
      var replay = true;
      _pdaWatch = _api.apiCallCounts.listen((count) {
        final now = DateTime.now();
        // First value is the minute so far
        for (var i = replay ? count : 1; i > 0; i--) {
          _pdaRecent.add(now);
        }
        replay = false;
      }, onDone: () => _pdaWatch = null);
    }
    final now = DateTime.now();
    while (_pdaRecent.isNotEmpty && now.difference(_pdaRecent.first) >= const Duration(minutes: 1)) {
      _pdaRecent.removeFirst();
    }
    return _pdaRecent.length;
  }

  static final Dio _dio = Dio(
    BaseOptions(
      connectTimeout: const Duration(seconds: 8),
      receiveTimeout: const Duration(seconds: 10),
      responseType: ResponseType.stream,
      maxRedirects: 3,
      headers: {'User-Agent': 'Mozilla/5.0 (compatible; TornPDA link preview)', 'Accept': 'text/html'},
    ),
  );

  static String? keyOf(ChatLink link) => switch (link.kind) {
    ChatLinkKind.player ||
    ChatLinkKind.attack ||
    ChatLinkKind.bazaar ||
    ChatLinkKind.faction ||
    ChatLinkKind.company ||
    ChatLinkKind.chainReport ||
    ChatLinkKind.warReport when link.id != null => '${link.kind.name}:${link.id}',
    ChatLinkKind.forum when link.id != null => 'forum:${link.id}${_forumPageKey(link)}',
    ChatLinkKind.forum when link.forumId != null => 'forumSection:${link.forumId}',
    ChatLinkKind.attackLog when link.logCode != null => 'attackLog:${link.logCode}',
    ChatLinkKind.item when link.id != null || !link.title.startsWith('Item') => 'item:${link.id ?? link.title}',
    ChatLinkKind.external when link.videoId != null => 'video:${link.videoId}',
    ChatLinkKind.external when link.warning == null => 'web:${link.url}',
    _ => null,
  };

  static Duration _ttl(ChatLink link, ChatLinkInfo? info) => info == null
      ? const Duration(minutes: 5)
      : switch (link.kind) {
          ChatLinkKind.external => const Duration(minutes: 30),
          ChatLinkKind.item => const Duration(hours: 1),
          ChatLinkKind.forum => link.id == null ? const Duration(hours: 6) : const Duration(minutes: 15),
          ChatLinkKind.attackLog ||
          ChatLinkKind.chainReport ||
          ChatLinkKind.warReport when info.settled => const Duration(hours: 2),
          _ => const Duration(minutes: 3),
        };

  (ChatLinkInfo?,)? cached(ChatLink link) {
    final key = keyOf(link);
    if (key == null) return null;
    final hit = _cache.remove(key);
    if (hit == null || DateTime.now().isAfter(hit.$1)) return null;
    _cache[key] = hit;
    return (hit.$2,);
  }

  Future<ChatLinkInfo?> load(ChatLink link, bool Function() wanted) {
    final key = keyOf(link);
    if (key == null) return Future.value();
    final hit = cached(link);
    if (hit != null) return Future.value(hit.$1);
    final running = _loading[key];
    if (running != null) {
      running.wanted.add(wanted);
      return running.done.future;
    }
    final job = _Job<ChatLinkInfo>(() => _resolve(link), wanted);
    _loading[key] = job;
    (link.isTorn ? _torn : _web).add(job);
    return _settle(job, (info) => _store(key, link, info), () => _loading.remove(key));
  }

  Future<T?> _settle<T>(_Job<T> job, void Function(T?) store, void Function() done) {
    final generation = _generation;
    return job.done.future
        .then(
          (value) {
            if (!job.dropped && generation == _generation) store(value);
            return value;
          },
          onError: (_) {
            if (generation == _generation) store(null);
            return null;
          },
        )
        .whenComplete(() {
          if (generation == _generation) done();
        });
  }

  Future<T?> queued<T>(Future<T?> Function() task, bool Function() wanted) async {
    T? result;
    final job = _Job(() async {
      result = await task();
      return null;
    }, wanted);
    _torn.add(job);
    try {
      await job.done.future;
    } catch (_) {
      return null;
    }
    return result;
  }

  void _store(String key, ChatLink link, ChatLinkInfo? info) {
    _cache[key] = (DateTime.now().add(_ttl(link, info)), info);
    while (_cache.length > _maxEntries) {
      _cache.remove(_cache.keys.first);
    }
  }

  ChatBazaarController get bazaar => Get.isRegistered<ChatBazaarController>()
      ? Get.find<ChatBazaarController>()
      : Get.put(ChatBazaarController(fetch: _api.fetchBazaar, stats: _stats, busy: () => busy));

  Future<ChatLinkInfo?> _resolve(ChatLink link) async {
    switch (link.kind) {
      case ChatLinkKind.player || ChatLinkKind.attack || ChatLinkKind.bazaar:
        final json = await _playerCards.json(link.id!);
        if (json == null) return null;
        if (link.kind != ChatLinkKind.bazaar) return ChatLinkInfo.player(link.kind, json, ChatBounty.parse(json));
        final state = _api.playerId == link.id ? null : await bazaar.state(link.id!);
        return ChatLinkInfo.player(link.kind, json, null, state);
      case ChatLinkKind.faction:
        final json = await fetchFaction(link.id!);
        return json == null ? null : ChatLinkInfo.faction(json);
      case ChatLinkKind.company:
        final json = await fetchCompany(link.id!);
        return json == null ? null : ChatLinkInfo.company(json);
      case ChatLinkKind.item:
        final catalog = await catalogItems();
        return catalog == null ? null : ChatLinkInfo.item(link, catalog);
      case ChatLinkKind.forum when link.id == null:
        final section = (await forumSections())?[link.forumId];
        return section == null ? null : ChatLinkInfo.forumSection(section);
      case ChatLinkKind.forum:
        final thread = await fetchThread(link.id!);
        final sections = await forumSections();
        final name = sections?[thread?.forumId ?? link.forumId]?.title;
        return thread == null
            ? ChatLinkInfo.forumPlaced(link, name)
            : ChatLinkInfo.forum(thread, name, ChatForum.startOf(link.uri));
      case ChatLinkKind.attackLog:
        final json = await fetchAttackLog(link.logCode!);
        return json == null ? null : ChatLinkInfo.attackLog(json);
      case ChatLinkKind.chainReport:
        final report = ChatChainReport.parse((await fetchChainReport(link.id!))?['chainreport']);
        return report == null ? null : ChatLinkInfo.chainReport(report);
      case ChatLinkKind.warReport:
        final json = await fetchWarReport(link.id!);
        return json == null ? null : ChatLinkInfo.warReport(json);
      case ChatLinkKind.external when link.videoId != null:
        final id = link.videoId!;
        Map<String, dynamic>? json;
        try {
          json = await fetchVideo(id);
        } catch (_) {}
        return ChatLinkInfo.video(id, json);
      case ChatLinkKind.external:
        final source = await fetchPage(link.uri);
        return source == null ? null : ChatLinkInfo.page(source, link.uri);
      default:
        return null;
    }
  }

  Future<ChatBounty?> bountyOf(int id) async {
    final json = await _playerCards.json(id);
    return json == null ? null : ChatBounty.parse(json);
  }

  /// Once per player every 5 min
  Future<void> askFairFight(int id, Future<void> Function() load) async {
    final asked = _ffAsked[id];
    if (asked != null && DateTime.now().difference(asked) <= const Duration(minutes: 5)) return;
    _ffAsked[id] = DateTime.now();
    final job = _Job<Object>(() async {
      await load();
      return null;
    }, () => true);
    _ff.add(job);
    try {
      await job.done.future;
    } catch (_) {}
  }

  Future<Map<int, ChatForumSectionInfo>?> forumSections() => _sections.get();

  Future<ChatItemCatalog?> catalogItems() => _catalog.get();

  Future<Map<String, dynamic>?> _company(int id) => _api.fetchTornV2('/company/$id/profile');

  Future<Map<String, dynamic>?> _faction(int id) =>
      _api.fetchTornV2(id == ChatLink.ownFaction ? '/faction' : '/faction/$id', selections: 'basic,wars,chain');

  // Newest first
  Future<Map<String, dynamic>?> _attackLog(String code) =>
      _api.fetchTornV2('/torn/attacklog', query: {'log': code, 'sort': 'DESC', 'striptags': 'true'});

  Future<Map<String, dynamic>?> _chainReport(int id) => _api.fetchTornV2('/faction/$id/chainreport');

  Future<Map<String, dynamic>?> _warReport(int id) => _api.fetchTornV2('/faction/$id/rankedwarreport');

  Future<Map<String, dynamic>?> _ownWars() => _api.fetchTornV2('/faction/rankedwars');

  Future<Map<String, dynamic>?> _ownChainReport() => _api.fetchTornV2('/faction/chainreport', keepError: true);

  /// The faction's finished chains, API errors kept
  Future<Map<String, dynamic>?> pastChains(Map<String, String> query) =>
      queued(() => _api.fetchTornV2('/faction/chains', query: query, keepError: true), () => true);

  Future<Map<String, dynamic>?> pastChainReport(int id) => queued(() => fetchChainReport(id), () => true);

  static String _forumPageKey(ChatLink link) {
    final start = ChatForum.startOf(link.uri);
    return start > 0 ? '@$start' : '';
  }

  Future<Map<String, dynamic>?> _forumPosts(int thread, int offset) =>
      _api.fetchTornV2('/forum/$thread/posts', query: {'offset': '$offset', 'striptags': 'false'});

  /// Null when Torn fails
  Future<ChatForumPage?> forumPage(int thread, int offset) async {
    try {
      return ChatForumPage.fromJson(await _forumPosts(thread, offset).timeout(const Duration(seconds: 20)));
    } catch (_) {
      return null;
    }
  }

  Future<List<Object>?> marketListings(int id, bool Function() wanted) {
    final hit = _markets[id];
    if (hit != null && DateTime.now().isBefore(hit.$1)) return Future.value(hit.$2);
    final running = _marketLoading[id];
    if (running != null) {
      running.wanted.add(wanted);
      return running.done.future.then((r) => r?.$1);
    }
    final job = _Job<(List<Object>, int?)>(() => fetchMarket(id), wanted);
    _marketLoading[id] = job;
    _torn.add(job);
    return _settle(
      job,
      (r) => _markets[id] = (DateTime.now().add(Duration(minutes: r == null ? 2 : 10)), r?.$1, r?.$2),
      () => _marketLoading.remove(id),
    ).then((r) => r?.$1);
  }

  /// Null when fresh or unknown
  String? marketAge(int id) => dataAgeText(_markets[id]?.$3);

  /// Last 30 days, null on failure
  Future<ChatPriceTrend?> priceTrend(int id, bool Function() wanted) {
    final hit = _trends[id];
    if (hit != null && DateTime.now().isBefore(hit.$1)) return Future.value(hit.$2);
    final running = _trendLoading[id];
    if (running != null) {
      running.wanted.add(wanted);
      return running.done.future;
    }
    final job = _Job<ChatPriceTrend>(() => fetchTrend(id), wanted);
    _trendLoading[id] = job;
    _torn.add(job);
    return _settle(
      job,
      (t) => _trends[id] = (DateTime.now().add(t == null ? const Duration(minutes: 30) : const Duration(hours: 6)), t),
      () => _trendLoading.remove(id),
    );
  }

  Future<ChatPriceTrend?> _trend(int id) async {
    final points = id == ChatPriceCheck.pointsId;
    final json = await _api.fetchTornV2(
      points ? '/market/pointshistory' : '/market/$id/itemhistory',
      query: {'limit': '${ChatPriceTrend.days}'},
    );
    return ChatPriceTrend.parse(json, points ? 'pointshistory' : 'itemhistory');
  }

  /// Null page on failure
  Future<({ChatForumSearchPage? page, int? errorId})> forumSearch(Map<String, String> query) async {
    try {
      final json = await _api
          .fetchTornV2('/forum/search', query: query, keepError: true)
          .timeout(const Duration(seconds: 20));
      final error = json?['error'];
      if (error is Map) return (page: null, errorId: error['code'] is int ? error['code'] as int : -1);
      return (page: ChatForumSearchPage.fromJson(json), errorId: null);
    } catch (_) {
      return (page: null, errorId: null);
    }
  }

  Future<void> askInventory(String category, Future<void> Function() load, bool Function() wanted) {
    final running = _inventoryRunning[category];
    if (running != null) return running;
    final last = _inventoryTried[category];
    if (last != null && DateTime.now().difference(last) < const Duration(hours: 1)) return Future.value();
    _inventoryTried[category] = DateTime.now();
    final generation = _generation;
    final job = _Job<Object>(() async {
      await load();
      return null;
    }, wanted);
    _torn.add(job);
    return _inventoryRunning[category] = job.done.future
        .then((_) {
          if (job.dropped && generation == _generation) _inventoryTried.remove(category);
        }, onError: (_) {})
        .whenComplete(() {
          if (generation == _generation) _inventoryRunning.remove(category);
        });
  }

  Future<(List<Object>, int?)?> _market(int id) async {
    if (id == ChatPriceCheck.pointsId) {
      final listings = ChatPriceCheck.pointsListings(await _api.fetchTornV2('/market', selections: 'pointsmarket'));
      return listings == null ? null : (listings, null);
    }
    final market = await _api.fetchMarketItem(id);
    return market == null ? null : (market.listings, market.cacheTimestamp);
  }

  /// Each redirect is checked too
  static Future<Response<T>> getPublic<T>(
    Dio dio,
    Uri uri, {
    Options? options,
    CancelToken? cancelToken,
    ProgressCallback? onReceiveProgress,
  }) async {
    var url = uri;
    for (var hop = 0; ; hop++) {
      if (!ChatLink.isPublic(url)) throw ArgumentError('not a public address');
      final response = await dio.getUri<T>(
        url,
        options: (options ?? Options()).copyWith(
          followRedirects: false,
          validateStatus: (status) => status != null && status < 400,
        ),
        cancelToken: cancelToken,
        onReceiveProgress: onReceiveProgress,
      );
      final status = response.statusCode ?? 0;
      final location = response.headers.value('location');
      if (status < 300 || location == null) return response;
      final body = response.data;
      if (body is ResponseBody) body.stream.listen(null).cancel();
      if (hop >= 3) throw ArgumentError('too many redirects');
      url = url.resolve(location);
    }
  }

  static Future<String?> _page(Uri uri) async {
    final url = uri.replace(scheme: 'https');
    final response = await getPublic<ResponseBody>(_dio, url);
    final type = response.headers.value(Headers.contentTypeHeader)?.toLowerCase() ?? '';
    if (!type.contains('text/html') && !type.contains('xhtml')) return null;
    final body = response.data;
    if (body == null) return null;
    final bytes = BytesBuilder(copy: false);
    await for (final chunk in body.stream) {
      bytes.add(chunk);
      if (bytes.length >= _pageBytes) break;
      if (utf8.decode(chunk, allowMalformed: true).toLowerCase().contains('</head>')) break;
    }
    return utf8.decode(bytes.takeBytes(), allowMalformed: true);
  }

  static Future<Map<String, dynamic>?> _video(String id) async {
    final url = Uri.https('www.youtube.com', '/oembed', {
      'url': 'https://www.youtube.com/watch?v=$id',
      'format': 'json',
    });
    final response = await _dio.getUri<dynamic>(
      url,
      options: Options(responseType: ResponseType.json, headers: {'Accept': 'application/json'}),
    );
    final data = response.data;
    return data is Map<String, dynamic> ? data : null;
  }

  /// Nothing cached from the old account
  void forget() {
    _generation++;
    _cache.clear();
    _loading.clear();
    _playerCards.forget();
    if (Get.isRegistered<ChatBazaarController>()) Get.find<ChatBazaarController>().forget();
    _ffAsked.clear();
    _markets.clear();
    _marketLoading.clear();
    _trends.clear();
    _trendLoading.clear();
    _inventoryTried.clear();
    _inventoryRunning.clear();
    asked.clear();
  }

  void resetForTests() {
    forget();
    _sections.reset();
    _catalog.reset();
    _playerCards.resetForTests();
    fetchFaction = _faction;
    fetchCompany = _company;
    fetchItems = _api.fetchItemsCatalog;
    fetchForumSections = _api.fetchForumSections;
    fetchThread = _api.fetchForumThread;
    fetchPage = _page;
    fetchVideo = _video;
    fetchMarket = _market;
    fetchTrend = _trend;
    fetchAttackLog = _attackLog;
    fetchChainReport = _chainReport;
    fetchWarReport = _warReport;
    fetchOwnChainReport = _ownChainReport;
    fetchOwnWars = _ownWars;
    pdaCalls = _pdaCalls;
    _pdaWatch?.cancel();
    _pdaWatch = null;
    _pdaRecent.clear();
    _torn.reset(Duration.zero, 1000);
    _web.reset(Duration.zero, 1000);
    _ff.reset(Duration.zero, 1000);
  }
}

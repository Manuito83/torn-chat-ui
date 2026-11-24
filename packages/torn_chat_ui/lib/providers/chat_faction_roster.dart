import 'package:flutter/foundation.dart';
import 'package:torn_chat_core/app_lifecycle.dart';

import '../models/chat_faction_events.dart';
import '../models/chat_faction_roster.dart';
import '../models/chat_links.dart';
import 'chat_api_host.dart';
import 'chat_link_info.dart';
import 'chat_prefs.dart';

class ChatFactionRoster extends ChangeNotifier {
  ChatFactionRoster(
    ChatApiHost api,
    this._previews, {
    Future<({int hits, int timeout, int? errorId})?> Function(int enemyId, bool Function() wanted)? fetchChain,
    Future<List<ChatFactionMember>?> Function()? fetchMembers,
    DateTime Function()? clock,
  }) : _fetchChain = fetchChain ?? ((id, wanted) => _previews.queued(() => api.fetchEnemyChain(id), wanted)),
       _fetchMembers = fetchMembers ?? (() => api.fetchFactionMembers(ChatLink.ownFaction, fresh: true)),
       _clock = clock ?? DateTime.now;

  static const Duration _chainEvery = Duration(seconds: 30);
  static const Duration _chainCalm = Duration(minutes: 1);
  static const Duration _chainSoon = Duration(minutes: 2);
  static const Duration _refreshGap = Duration(seconds: 5);
  static const Duration _openEvery = Duration(seconds: 20);

  final Future<({int hits, int timeout, int? errorId})?> Function(int enemyId, bool Function() wanted) _fetchChain;
  final Future<List<ChatFactionMember>?> Function() _fetchMembers;
  final DateTime Function() _clock;
  final ChatLinkPreviews _previews;

  ChatEnemyChain? chain;

  List<ChatFactionMember> members = const [];
  DateTime? membersAt;
  DateTime? _askedAt;
  bool refreshing = false;
  bool refreshFailed = false;
  bool _chainDenied = false;
  bool _chainLoading = false;
  int? _chainFor;
  DateTime? _chainAsked;
  DateTime _seen = DateTime.fromMillisecondsSinceEpoch(0);
  int _generation = 0;

  bool get _watched => _clock().difference(_seen) < const Duration(seconds: 5);

  bool get _away => appInBackground() || _previews.busy;

  void sync(ChatPrefs prefs, {required int? enemyId}) {
    if (_away) return;
    final now = _clock();
    _seen = now;

    if (!prefs.factionEnemyChain) _chainDenied = false;

    final wantChain = prefs.inAppEnabled && prefs.factionEnemyChain && enemyId != null && !_chainDenied;
    if (!wantChain) {
      _chainFor = null;
      _chainAsked = null;
      if (chain != null) {
        chain = null;
        notifyListeners();
      }
    } else if (!_chainLoading && (_chainFor != enemyId || now.difference(_chainAsked!) >= _chainGap(now))) {
      if (_chainFor != enemyId && chain != null) {
        chain = null;
        notifyListeners();
      }
      _loadChain(enemyId, now);
    }
  }

  void setMembers(List<ChatFactionMember> list) {
    members = list;
    membersAt = _clock();
    refreshFailed = false;
    notifyListeners();
  }

  /// Nothing left from the old account
  void clear() {
    _generation++;
    members = const [];
    membersAt = null;
    _askedAt = null;
    refreshFailed = false;
    chain = null;
    _chainFor = null;
    _chainAsked = null;
    _chainDenied = false;
    notifyListeners();
  }

  /// Null when stale
  List<ChatFactionMember>? recentMembers({Duration within = const Duration(seconds: 30)}) {
    final at = membersAt;
    if (at == null || members.isEmpty) return null;
    return _clock().difference(at) < within ? members : null;
  }

  Future<List<ChatFactionMember>?> loadMembers() async {
    final generation = _generation;
    final list = await _fetchMembers();
    if (list == null || generation != _generation) return null;
    setMembers(list);
    return list;
  }

  bool _quietFor(Duration gap) => [?membersAt, ?_askedAt].every((at) => _clock().difference(at) >= gap);

  bool get canRefresh => !refreshing && (refreshFailed || _quietFor(_refreshGap));

  /// Ticked while the list is open
  void keepFresh() {
    if (!_away && _quietFor(_openEvery)) refresh();
  }

  Future<void> refresh() async {
    if (!canRefresh) return;
    _askedAt = _clock();
    refreshing = true;
    notifyListeners();
    var arrived = false;
    try {
      arrived = await loadMembers() != null;
    } finally {
      refreshing = false;
      refreshFailed = !arrived;
      notifyListeners();
    }
  }

  Duration _chainGap(DateTime now) {
    final left = chain?.breaksAt.difference(now);
    return left != null && left < _chainSoon ? _chainEvery : _chainCalm;
  }

  Future<void> _loadChain(int enemyId, DateTime now) async {
    _chainLoading = true;
    _chainFor = enemyId;
    _chainAsked = now;
    try {
      final response = await _fetchChain(enemyId, () => _chainFor == enemyId && _watched);
      if (_chainFor != enemyId) return;
      if (response == null) return;
      if (response.errorId != null) {
        if (chatFactionEventsDenied(response.errorId)) _chainDenied = true;
        return;
      }
      chain = chatEnemyChain(response.hits, response.timeout, _clock());
      notifyListeners();
    } finally {
      _chainLoading = false;
    }
  }
}

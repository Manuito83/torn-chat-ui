import 'dart:async';

import '../models/chat_player_card.dart';
import 'chat_api_host.dart';

class ChatPlayerCards {
  ChatPlayerCards(this._api);

  final ChatApiHost _api;

  static const Duration _ttl = Duration(minutes: 3);
  static const Duration _failTtl = Duration(seconds: 30);

  static const String _base = 'profile,bounties';
  bool _discordRejected = false;

  late Future<Map<String, dynamic>?> Function(int id) fetch = _fetch;

  final Map<int, (DateTime, Map<String, dynamic>?, ChatPlayerCard?)> _cache = {};
  final Map<int, Future<Map<String, dynamic>?>> _loading = {};
  int _generation = 0;

  ChatPlayerCard? peek(int id) {
    final hit = _cache[id];
    return hit != null && DateTime.now().difference(hit.$1) < _ttl ? hit.$3 : null;
  }

  Future<ChatPlayerCard?> load(int id, {Duration maxAge = _ttl}) async {
    await json(id, maxAge: maxAge);
    return _cache[id]?.$3;
  }

  Future<Map<String, dynamic>?> json(int id, {Duration maxAge = _ttl}) {
    final hit = _cache[id];
    if (hit != null && DateTime.now().difference(hit.$1) < (hit.$2 == null ? _failTtl : maxAge)) {
      return Future.value(hit.$2);
    }
    final generation = _generation;
    return _loading[id] ??= _run(id, generation).whenComplete(() {
      if (generation == _generation) _loading.remove(id);
    });
  }

  Future<Map<String, dynamic>?> _run(int id, int generation) async {
    final asked = DateTime.now();
    Map<String, dynamic>? json;
    try {
      json = await fetch(id);
    } catch (_) {}
    if (generation == _generation) _cache[id] = (asked, json, json == null ? null : ChatPlayerCard.fromJson(json));
    return json;
  }

  Future<Map<String, dynamic>?> _fetch(int id) async {
    final generation = _generation;
    // Another player's bazaar gives error 7
    final base = _api.playerId == id ? '$_base,bazaar' : _base;
    var response = await _api.fetchPlayerProfile(id, selections: _discordRejected ? base : '$base,discord');
    if (response.errorId == 4 && !_discordRejected) {
      response = await _api.fetchPlayerProfile(id, selections: base);
      if (generation == _generation) _discordRejected = response.data != null;
    }
    return response.data;
  }

  /// Nothing cached from the old account
  void forget() {
    _generation++;
    _cache.clear();
    _loading.clear();
    _discordRejected = false;
  }

  void resetForTests() {
    forget();
    fetch = _fetch;
  }
}

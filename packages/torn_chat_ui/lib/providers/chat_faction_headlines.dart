import 'dart:async';

import 'package:flutter/foundation.dart';

import '../models/chat_faction_events.dart';
import '../models/chat_faction_headlines.dart';
import 'chat_api_host.dart';
import 'chat_controller.dart';
import 'chat_faction_events.dart';
import 'chat_prefs.dart';

/// Only while the faction room is open
class ChatFactionHeadlines extends ChangeNotifier {
  ChatFactionHeadlines(
    this._chat,
    this._prefs,
    ChatApiHost api, {
    Future<Map<String, dynamic>?> Function()? fetch,
    DateTime Function()? clock,
  }) : _fetch = fetch ?? (() => api.fetchTornV2('/faction/headlines', keepError: true)),
       _clock = clock ?? DateTime.now;

  final ChatController _chat;
  final ChatPrefs _prefs;
  final Future<Map<String, dynamic>?> Function() _fetch;
  final DateTime Function() _clock;
  List<ChatFactionHeadline> _all = const [];
  DateTime? _asked;
  bool _loading = false;
  bool _denied = false;
  Timer? _timer;
  int? _userId;

  List<ChatFactionHeadline> get shown => _prefs.factionHeadlines
      ? chatHeadlinesShown(_all, now: _clock(), closed: _prefs.closedHeadlines, urgentOnly: _prefs.headlinesUrgentOnly)
      : const [];

  DateTime? get nextChange => chatHeadlinesNextChange(_all, _clock());

  bool get denied => _denied;

  void start() {
    _chat.addListener(sync);
    _prefs.addListener(sync);
    _timer ??= Timer.periodic(const Duration(minutes: 1), (_) => sync());
  }

  void stop() {
    _chat.removeListener(sync);
    _prefs.removeListener(sync);
    _timer?.cancel();
    _timer = null;
  }

  void close(int id) => _prefs.setClosedHeadlines({..._prefs.closedHeadlines, id});

  void sync() {
    if (_chat.myUserId != _userId) {
      _userId = _chat.myUserId;
      _all = const [];
      _asked = null;
      _denied = false;
      notifyListeners();
    }
    if (!_prefs.factionHeadlines && (_denied || _asked != null)) {
      _denied = false;
      _asked = null;
      notifyListeners();
    }
    if (!_prefs.inAppEnabled || !_prefs.factionHeadlines || _denied || !chatFactionRoomInView(_chat)) return;
    final now = _clock();
    if (!_loading && (_asked == null || now.difference(_asked!) >= ChatFactionEvents.every)) _load(now);
  }

  Future<void> _load(DateTime now) async {
    _loading = true;
    _asked = now;
    final owner = _userId;
    try {
      final json = await _fetch();
      if (owner != _userId || owner != _chat.myUserId) return;
      final error = json?['error'];
      if (error is Map) {
        _denied = chatFactionEventsDenied(error['code'] is int ? error['code'] as int : null);
        if (_denied) {
          _all = const [];
          notifyListeners();
        }
        return;
      }
      final headlines = ChatFactionHeadline.parse(json);
      if (headlines == null) return;
      _all = headlines;
      _prefs.setClosedHeadlines(chatHeadlinesClosedKept(_prefs.closedHeadlines, headlines));
      notifyListeners();
    } catch (_) {
    } finally {
      _loading = false;
    }
  }
}

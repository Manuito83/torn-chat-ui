import 'dart:async';

import 'package:flutter/widgets.dart';

import '../models/chat_faction_events.dart';
import '../models/chat_models.dart';
import 'chat_api_host.dart';
import 'chat_controller.dart';
import 'chat_prefs.dart';

/// Faction room open, app on screen
bool chatFactionRoomInView(ChatController chat) {
  final state = WidgetsBinding.instance.lifecycleState;
  return chat.currentRoomId == ChatFactionEvents.roomId &&
      state != AppLifecycleState.paused &&
      state != AppLifecycleState.hidden;
}

/// Only while the faction room is open
class ChatFactionEvents {
  ChatFactionEvents(
    this._chat,
    this._prefs,
    ChatApiHost api, {
    Future<({List<ChatFactionNewsItem>? news, int? errorId})> Function()? fetch,
    DateTime Function()? clock,
  }) : _fetch = fetch ?? api.fetchOwnFactionNews,
       _clock = clock ?? DateTime.now;

  static const String roomId = 'faction';
  static const Duration every = Duration(minutes: 10);

  final ChatController _chat;
  final ChatPrefs _prefs;
  final Future<({List<ChatFactionNewsItem>? news, int? errorId})> Function() _fetch;
  final DateTime Function() _clock;
  List<ChatMessage> _events = const [];
  DateTime? _asked;
  DateTime? _oldest;
  bool _loading = false;
  Timer? _timer;
  int? _userId;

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

  void sync() {
    if (_chat.myUserId != _userId) {
      _userId = _chat.myUserId;
      _events = const [];
      _asked = null;
      _oldest = null;
    }
    if (!_prefs.inAppEnabled || !_prefs.factionEvents || _prefs.factionEventsDenied) {
      _asked = null;
      if (_events.isNotEmpty) {
        _events = const [];
        _chat.replaceLocal(roomId, isChatFactionEvent, const []);
      }
      return;
    }
    if (!chatFactionRoomInView(_chat)) return;
    final now = _clock();
    if (!_loading && (_asked == null || now.difference(_asked!) >= every)) {
      _load(now);
    } else if (_events.isNotEmpty && _oldestReal() != _oldest) {
      _place();
    }
  }

  DateTime? _oldestReal() => _chat.messagesFor(roomId).where((m) => !m.isLocal).firstOrNull?.createdAt;

  Future<void> _load(DateTime now) async {
    _loading = true;
    _asked = now;
    final owner = _userId;
    try {
      final response = await _fetch();
      if (owner != _userId) return;
      if (response.errorId != null) {
        if (chatFactionEventsDenied(response.errorId)) _prefs.denyFactionEvents();
        return;
      }
      final news = response.news;
      if (news == null || !_prefs.factionEvents) return;
      _events = chatFactionEvents(news, now: _clock(), myName: _chat.myName);
      _place();
    } finally {
      _loading = false;
    }
  }

  /// Nothing older than the history on screen
  void _place() {
    _oldest = _oldestReal();
    _chat.replaceLocal(roomId, isChatFactionEvent, [
      for (final e in _events)
        if (_oldest == null || !e.createdAt.isBefore(_oldest!)) e,
    ]);
  }
}

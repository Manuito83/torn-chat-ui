import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:torn_chat_core/app_lifecycle.dart';

import '../models/chat_kept_room.dart';
import '../models/chat_models.dart';
import '../models/chat_source.dart';
import 'chat_controller.dart';
import 'chat_kept_rooms.dart';
import 'chat_prefs.dart';

class ChatPlayerRooms extends ChangeNotifier {
  ChatPlayerRooms(this._source, this._chat, this._prefs, this._kept) {
    _kept.addListener(notifyListeners);
    _chat.addListener(_onChat);
    _prefs.addListener(notifyListeners);
    _onChat();
    if (_chat.ready) unawaited(_source.refreshRooms());
  }

  final ChatSource _source;
  final ChatController _chat;
  final ChatPrefs _prefs;
  final ChatKeptRooms _kept;

  static const Duration _patience = Duration(seconds: 25);
  static const int _featuredPages = 3;
  static const String _featuredName = 'Torn PDA';
  static const String _newRoom = '';

  ChatRoomCalls get _calls => _source.roomCalls;

  bool get enabled => _prefs.playerRoomsOn && _calls.available;

  List<ChatPendingRoom> get invites => enabled ? _chat.pendingRooms.where((p) => p.isInvite).toList() : const [];

  List<ChatPendingRoom> get removals =>
      enabled ? _chat.pendingRooms.where((p) => !p.isInvite && !_kept.isDeleted(p.room.id)).toList() : const [];

  /// Still readable on this phone
  List<ChatKeptRoom> get deleted => enabled ? _kept.deleted : const [];

  Future<void> removeDeleted(String roomId) async {
    final pending = _chat.pendingRooms.any((p) => p.room.id == roomId);
    _kept.remove(roomId);
    if (pending) await dismiss(roomId);
  }

  final Set<String> _busy = {};

  bool isBusy(String roomId) => _busy.contains(roomId);

  // Until Torn's list catches up
  final Set<String> _joinedNow = {};
  final Set<String> _left = {};

  bool isListed(String roomId) => _chat.rooms.any((r) => r.id == roomId && r.type == ChatRoomType.custom);

  bool isJoined(String roomId) => !_left.contains(roomId) && (_joinedNow.contains(roomId) || isListed(roomId));

  String _search = '';
  List<ChatRoom> _found = const [];
  int _browseOffset = 0;
  bool _hasMore = false;
  bool _browsing = false;
  ChatRoomError? _browseError;
  int _browseRun = 0;
  int _featuredRun = 0;
  final Map<String, ChatRoom> _featured = {};

  String get search => _search;
  bool get hasMore => _hasMore;
  bool get browsing => _browsing;
  ChatRoomError? get browseError => _browseError;

  /// Pinned on top while not searching
  List<ChatRoom> get featured => !enabled || _search.isNotEmpty
      ? const []
      : [for (final id in _prefs.featuredRooms) ?(_featured[id] ?? _chat.rooms.where((r) => r.id == id).firstOrNull)];

  List<ChatRoom> get found {
    final pinned = {for (final r in featured) r.id};
    return pinned.isEmpty ? _found : _found.where((r) => !pinned.contains(r.id)).toList();
  }

  ChatRoomLimits? _limits;
  ChatRoomLimits? get limits => _limits;

  bool _limitsFailed = false;
  bool get limitsFailed => _limitsFailed;

  List<List<String>>? _colors;

  List<ChatRoom>? _seenRooms;

  void _onChat() {
    final rooms = _chat.rooms;
    if (identical(rooms, _seenRooms)) return;
    _seenRooms = rooms;
    final listed = {for (final r in rooms) r.id};
    _joinedNow.removeAll(listed);
    _left.removeWhere((id) => !listed.contains(id));
    notifyListeners();
  }

  Future<ChatRoomResult<T>> _answer<T>(Future<ChatRoomResult<T>> call) async {
    try {
      return await call.timeout(_patience);
    } on TimeoutException {
      return ChatRoomResult.failed(ChatRoomError.local(ChatRoomError.timeout));
    }
  }

  Future<void> browse([String search = '']) {
    _featuredRun++;
    _search = search.trim();
    _found = const [];
    _browseOffset = 0;
    _hasMore = false;
    return _browsePage();
  }

  Future<void> browseMore() async {
    if (_hasMore && !_browsing) await _browsePage();
  }

  Future<void> _browsePage() async {
    final run = ++_browseRun;
    final first = _browseOffset == 0;
    _browsing = true;
    _browseError = null;
    notifyListeners();
    final result = await _answer(_calls.browse(search: _search, offset: _browseOffset));
    if (run != _browseRun) return;
    _browsing = false;
    _browseError = result.error;
    if (result.value case final page?) {
      _browseOffset += page.items.length;
      final known = {for (final r in _found) r.id};
      final fresh = page.items.where((r) => known.add(r.id)).toList();
      _found = [..._found, ...fresh];
      _hasMore = page.hasMore && fresh.isNotEmpty;
      if (_search.isEmpty) {
        _noteFeatured(page.items);
        if (first && _hasMore) unawaited(_findFeatured(_browseOffset));
      }
    }
    notifyListeners();
  }

  bool _noteFeatured(List<ChatRoom> rooms) {
    final wanted = _prefs.featuredRooms;
    for (final r in rooms.where((r) => wanted.contains(r.id))) {
      _featured[r.id] = r;
    }
    return wanted.every((id) => _featured.containsKey(id) || isListed(id));
  }

  // Torn lists the biggest rooms first
  Future<void> _findFeatured(int offset) async {
    final run = ++_featuredRun;
    if (_noteFeatured(const [])) return;
    final named = await _answer(_calls.browse(search: _featuredName));
    if (run != _featuredRun) return;
    _noteFeatured(named.value?.items ?? const []);
    notifyListeners();
    for (var page = 1; page < _featuredPages; page++) {
      if (_noteFeatured(const [])) return;
      final result = await _answer(_calls.browse(offset: offset));
      final rooms = result.value;
      if (run != _featuredRun || rooms == null || rooms.items.isEmpty) return;
      offset += rooms.items.length;
      _noteFeatured(rooms.items);
      notifyListeners();
      if (!rooms.hasMore) return;
    }
  }

  Future<ChatRoomResult<T>> _write<T>(String roomId, Future<ChatRoomResult<T>> Function() call) async {
    if (!_busy.add(roomId)) return ChatRoomResult.failed(ChatRoomError.local(ChatRoomError.busy));
    notifyListeners();
    final result = await _answer(call());
    _busy.remove(roomId);
    final error = result.error;
    if (error == null || error.roomGone) _chat.dropPendingRoom(roomId);
    if (error != null && error.roomGone) {
      _found = _found.where((r) => r.id != roomId).toList();
      _featured.remove(roomId);
    }
    if (error != null && (error.roomGone || error.listStale || error.outcomeUnknown)) {
      unawaited(_source.refreshRooms());
    }
    notifyListeners();
    return result;
  }

  void _markJoined(String roomId) {
    _left.remove(roomId);
    _joinedNow.add(roomId);
    _kept.join(roomId);
    notifyListeners();
  }

  void _markLeft(String roomId) {
    _joinedNow.remove(roomId);
    _left.add(roomId);
    _kept.leave(roomId);
    notifyListeners();
  }

  /// Also accepts an invitation
  Future<ChatRoomError?> join(String roomId) async {
    final result = await _write(roomId, () => _calls.join(roomId));
    if (result.ok) _markJoined(roomId);
    return result.error;
  }

  Future<ChatRoomError?> decline(String roomId) async => (await _write(roomId, () => _calls.decline(roomId))).error;

  Future<ChatRoomError?> dismiss(String roomId) async => (await _write(roomId, () => _calls.dismiss(roomId))).error;

  Future<ChatRoomError?> leave(String roomId, {String? confirm}) async {
    final result = await _write(roomId, () => _calls.leave(roomId, confirm: confirm));
    if (result.ok) _markLeft(roomId);
    return result.error;
  }

  Future<ChatRoomError?> delete(String roomId) async {
    final result = await _write(roomId, () => _calls.delete(roomId));
    if (result.ok) {
      _markLeft(roomId);
      unawaited(loadLimits());
    }
    return result.error;
  }

  Future<ChatRoomResult<ChatRoom>> create(ChatRoomDraft draft) async {
    final result = await _write(_newRoom, () => _calls.create(draft));
    if (result.value case final room?) _markJoined(room.id);
    if (result.ok) unawaited(loadLimits());
    return result;
  }

  Future<ChatRoomError?> update(String roomId, ChatRoomDraft draft) async =>
      (await _write(roomId, () => _calls.update(roomId, draft))).error;

  Future<ChatRoomError?> invite(String roomId, int userId) async =>
      (await _answer(_calls.invite(roomId, userId))).error;

  Future<ChatRoomResult<ChatRoomPage<ChatRoomMember>>> members(String roomId, {int offset = 0}) =>
      _answer(_calls.members(roomId, offset: offset));

  Stream<ChatMessage> memberChanges(String roomId) => _source.events
      .where((e) => e is ChatMessageEvent && e.roomLine && e.message.roomId == roomId)
      .map((e) => (e as ChatMessageEvent).message);

  Stream<void> get presenceChanges => _source.events.where((e) => e is ChatPresenceEvent);

  static const int _presenceMax = 250;

  void askPresence(List<int> userIds) {
    if (appInBackground()) return;
    for (var i = 0; i < userIds.length; i += _presenceMax) {
      unawaited(_source.online(userIds.skip(i).take(_presenceMax).toList()));
    }
  }

  List<ChatMemberAction> actionsOn(String roomId, ChatRoomMember member) {
    final room = _chat.rooms.where((r) => r.id == roomId).firstOrNull;
    return chatMemberActions(room?.can ?? const [], member, _chat.myUserId);
  }

  Future<ChatRoomError?> kick(String roomId, int userId) async => (await _answer(_calls.kick(roomId, userId))).error;

  Future<ChatRoomError?> promote(String roomId, int userId) async =>
      (await _answer(_calls.promote(roomId, userId))).error;

  Future<ChatRoomError?> demote(String roomId, int userId, {String? confirm}) async {
    final result = await _answer(_calls.demote(roomId, userId, confirm: confirm));
    // My own permissions just changed
    if (result.ok && userId == _chat.myUserId) unawaited(_source.refreshRooms());
    return result.error;
  }

  Future<void> loadLimits() async {
    if (_limitsFailed) {
      _limitsFailed = false;
      notifyListeners();
    }
    final result = await _answer(_calls.limits());
    _limits = result.value ?? _limits;
    _limitsFailed = result.value == null;
    notifyListeners();
  }

  Future<ChatRoomResult<List<List<String>>>> colors() async {
    if (_colors case final known?) return ChatRoomResult.ok(known);
    final result = await _answer(_calls.colors());
    _colors = result.value ?? _colors;
    return result;
  }

  /// False when Torn's list never showed it
  Future<bool> whenListed(String roomId, {Duration patience = const Duration(seconds: 8)}) {
    if (isListed(roomId)) return Future.value(true);
    final done = Completer<bool>();
    void check() {
      if (isListed(roomId) && !done.isCompleted) done.complete(true);
    }

    _chat.addListener(check);
    return done.future.timeout(patience, onTimeout: () => false).whenComplete(() => _chat.removeListener(check));
  }

  void forgetAccount() {
    _browseRun++;
    _featuredRun++;
    _search = '';
    _found = const [];
    _browseOffset = 0;
    _hasMore = false;
    _browsing = false;
    _browseError = null;
    _featured.clear();
    _joinedNow.clear();
    _left.clear();
    _limits = null;
    _limitsFailed = false;
    _busy.clear();
    notifyListeners();
  }

  @override
  void dispose() {
    _chat.removeListener(_onChat);
    _prefs.removeListener(notifyListeners);
    _kept.removeListener(notifyListeners);
    super.dispose();
  }
}

import 'dart:async';
import 'dart:math';

import 'package:flutter/foundation.dart';

import '../models/chat_models.dart';
import 'chat_player_rooms.dart';

/// Member list of one room, while shown
class ChatRoomMembers extends ChangeNotifier {
  ChatRoomMembers(this._rooms, this.roomId) {
    _changes = _rooms.memberChanges(roomId).listen((_) => _onChange());
    unawaited(reload());
  }

  final ChatPlayerRooms _rooms;
  final String roomId;

  static const Duration _settle = Duration(seconds: 3);

  /// Longer lists reload by hand
  static const int _reloadUpTo = 60;

  late final StreamSubscription<void> _changes;
  Timer? _reloadTimer;
  bool _closed = false;

  List<ChatRoomMember> _members = const [];
  List<ChatRoomMember> get members => _members;

  /// Torn may send only the id
  String? inviterOf(ChatRoomMember member) {
    final by = member.invitedBy;
    if (by == null || by.name != '${by.id}') return by?.name;
    return _members.where((m) => m.user.id == by.id).firstOrNull?.user.name;
  }

  int? _total;
  int? get total => _total;

  bool _hasMore = false;
  bool get hasMore => _hasMore;

  bool _loading = false;
  bool get loading => _loading;

  ChatRoomError? _error;
  ChatRoomError? get error => _error;

  /// Changed in Torn since loaded
  bool _outdated = false;
  bool get outdated => _outdated;

  int _run = 0;
  final Set<int> _busy = {};

  bool isBusy(int userId) => _busy.contains(userId);

  void _notify() {
    if (!_closed) notifyListeners();
  }

  void _onChange() {
    if (_members.length > _reloadUpTo) {
      _outdated = true;
      return _notify();
    }
    if (_reloadTimer?.isActive ?? false) return;
    _reloadTimer = Timer(_settle, reload);
  }

  /// What is shown stays until Torn answers
  Future<ChatRoomError?> reload() async {
    final run = ++_run;
    final wanted = _members.length;
    _loading = true;
    _error = null;
    _notify();
    final fresh = <ChatRoomMember>[];
    ChatRoomPage<ChatRoomMember>? page;
    do {
      final result = await _rooms.members(roomId, offset: fresh.length);
      if (_closed || run != _run) return null;
      page = result.value;
      if (page == null) {
        final error = result.error!;
        if (error.roomGone || error.code == 'NOT_MEMBER') _members = const [];
        _loading = false;
        _outdated = _members.isNotEmpty;
        if (_members.isEmpty) _error = error;
        _notify();
        return error;
      }
    } while (_append(fresh, page) && fresh.length < wanted);
    _members = fresh;
    _loading = false;
    _outdated = false;
    _notify();
    return null;
  }

  /// False at the end of the list
  bool _append(List<ChatRoomMember> list, ChatRoomPage<ChatRoomMember> page) {
    final known = {for (final m in list) m.user.id};
    final added = page.items.where((m) => known.add(m.user.id)).toList();
    list.addAll(added);
    _total = page.total;
    return _hasMore = page.hasMore && added.isNotEmpty;
  }

  Future<void> loadMore() async {
    if (_closed || !_hasMore || _loading) return;
    final run = ++_run;
    _loading = true;
    _error = null;
    _notify();
    final result = await _rooms.members(roomId, offset: _members.length);
    if (_closed || run != _run) return;
    _loading = false;
    _error = result.error;
    if (result.value case final page?) {
      final longer = [..._members];
      _append(longer, page);
      _members = longer;
    }
    _notify();
  }

  Future<ChatRoomError?> promote(ChatRoomMember member) =>
      _write(member, () => _rooms.promote(roomId, member.user.id), member.withRole(ChatRoomRole.operator));

  /// Also withdraws an invitation
  Future<ChatRoomError?> remove(ChatRoomMember member) =>
      _write(member, () => _rooms.kick(roomId, member.user.id), null);

  Future<ChatRoomError?> demote(ChatRoomMember member, {String? confirm}) => _write(
    member,
    () => _rooms.demote(roomId, member.user.id, confirm: confirm),
    member.withRole(ChatRoomRole.member),
    // The room may have a new owner
    othersChange: confirm != null || member.role == ChatRoomRole.owner,
  );

  Future<ChatRoomError?> _write(
    ChatRoomMember member,
    Future<ChatRoomError?> Function() call,
    ChatRoomMember? after, {
    bool othersChange = false,
  }) async {
    final id = member.user.id;
    if (!_busy.add(id)) return ChatRoomError.local(ChatRoomError.busy);
    _notify();
    final error = await call();
    if (_closed) return error;
    if (error == null && !othersChange) {
      if (after == null && _members.any((m) => m.user.id == id)) _total = max(0, (_total ?? 0) - 1);
      _members = [for (final m in _members) ?(m.user.id == id ? after : m)];
    }
    if (error == null && othersChange) {
      await reload();
    } else if (error == null ? _loading : !error.needsConfirm) {
      unawaited(reload());
    }
    _busy.remove(id);
    _notify();
    return error;
  }

  @override
  void dispose() {
    _closed = true;
    _reloadTimer?.cancel();
    unawaited(_changes.cancel());
    super.dispose();
  }
}

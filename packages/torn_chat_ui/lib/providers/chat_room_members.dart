import 'dart:async';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:torn_chat_core/app_lifecycle.dart';

import '../models/chat_models.dart';
import 'chat_player_rooms.dart';

/// Member list of one room, while shown
class ChatRoomMembers extends ChangeNotifier {
  ChatRoomMembers(this._rooms, this.roomId) {
    _changes = _rooms.memberChanges(roomId).listen(_onChange);
    _presence = _rooms.presenceChanges.listen((_) => _notify());
    unawaited(reload());
  }

  final ChatPlayerRooms _rooms;
  final String roomId;

  static const Duration _settle = Duration(seconds: 3);

  /// Longer lists reload by hand
  static const int _reloadUpTo = 60;

  static const Duration _cancelGap = Duration(milliseconds: 250);
  static const int _maxRefused = 3;
  static const int _checkEvery = 25;
  static const Duration _trusted = Duration(seconds: 30);

  late final StreamSubscription<ChatMessage> _changes;
  late final StreamSubscription<void> _presence;
  Timer? _reloadTimer;
  bool _closed = false;

  List<ChatRoomMember> _members = const [];
  List<ChatRoomMember> get members => _members;

  String? inviterOf(ChatRoomMember member) => member.invitedBy == null ? null : nameOf(member.invitedBy!);

  /// Torn may send only the id
  String? nameOf(ChatUser user) =>
      user.name != '${user.id}' ? user.name : _members.where((m) => m.user.id == user.id).firstOrNull?.user.name;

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

  DateTime _loadedAt = DateTime(0);
  int _run = 0;
  final Set<int> _busy = {};

  bool isBusy(int userId) => _busy.contains(userId);

  void _notify() {
    if (!_closed) notifyListeners();
  }

  void askPresence() {
    if (_members.isNotEmpty) _rooms.askPresence([for (final m in _members) m.user.id]);
  }

  void _onChange(ChatMessage line) {
    if (_cancelling != null && !(line.isJoinOrLeave && line.content.contains(' joined'))) return;
    _outdated = true;
    _notify();
    if (_cancelling != null || _members.length > _reloadUpTo || (_reloadTimer?.isActive ?? false)) return;
    _reloadTimer = Timer(_settle, reload);
  }

  /// What is shown stays until Torn answers
  Future<ChatRoomError?> reload() => _load(const []);

  /// Goes on after a failed page
  Future<ChatRoomError?> loadMore() async => _hasMore && !_loading ? _load(_members) : null;

  Future<ChatRoomError?> _load(List<ChatRoomMember> from) async {
    final run = ++_run;
    final growing = _members.isEmpty || from.isNotEmpty;
    var list = [...from];
    var more = true;
    _reloadTimer?.cancel();
    _loading = true;
    if (from.isEmpty) _outdated = false;
    _error = null;
    _notify();
    while (more) {
      final result = await _rooms.members(roomId, offset: list.length);
      if (_closed || run != _run) return null;
      final page = result.value;
      if (page == null) return _failed(result.error!, growing);
      final known = {for (final m in list) m.user.id};
      final added = page.items.where((m) => known.add(m.user.id)).toList();
      list = [...list, ...added];
      more = page.hasMore && added.isNotEmpty;
      if (more && !growing) continue;
      _members = list;
      _total = more ? page.total : list.length;
      _hasMore = more;
      if (more) _notify();
    }
    _loading = false;
    if (from.isEmpty) _loadedAt = DateTime.now();
    _notify();
    askPresence();
    return null;
  }

  ChatRoomError _failed(ChatRoomError error, bool growing) {
    if (error.roomGone || error.code == 'NOT_MEMBER') _members = const [];
    if (growing || _hasMore || _members.isEmpty) {
      _error = error;
    } else {
      _outdated = true;
    }
    _loading = false;
    _notify();
    return error;
  }

  Future<ChatRoomError?> promote(ChatRoomMember member) =>
      _write(member, () => _rooms.promote(roomId, member.user.id), member.withRole(ChatRoomRole.operator));

  bool _stillInvited(int userId) => _members.any((m) => m.invited && m.user.id == userId);

  Future<ChatRoomError?>? _checking;

  Future<ChatRoomError?> _check() => _checking ??= reload().whenComplete(() => _checking = null);

  /// Torn kicks invitations and members alike
  Future<ChatRoomError?> remove(ChatRoomMember member) async {
    final id = member.user.id;
    if (member.invited) {
      if (!_busy.add(id)) return ChatRoomError.local(ChatRoomError.busy);
      _notify();
      final old = DateTime.now().difference(_loadedAt) > _trusted;
      final error = _loading || _outdated || old ? await _check() : null;
      _busy.remove(id);
      _notify();
      if (error != null) return error;
      if (_loading || _outdated) return ChatRoomError.local(ChatRoomError.busy);
      if (!_stillInvited(id)) return ChatRoomError.local(ChatRoomError.notPending);
    }
    return _write(member, () => _rooms.kick(roomId, id), null);
  }

  ({int done, int total})? _cancelling;
  ({int done, int total})? get cancelling => _cancelling;

  Future<({int done, ChatRoomError? error})> cancelInvites(Set<int> userIds) async {
    if (_cancelling != null) return (done: 0, error: ChatRoomError.local(ChatRoomError.busy));
    _reloadTimer?.cancel();
    final picked = [
      for (final m in _members)
        if (userIds.contains(m.user.id)) m,
    ];
    var done = 0;
    var refused = 0;
    ChatRoomError? error;
    _cancelling = (done: 0, total: picked.length);
    for (final (i, member) in picked.indexed) {
      if (i % _checkEvery == 0 || _outdated) {
        if (await _check() case final failed?) {
          error = failed;
          break;
        }
      }
      if (_closed || appInBackground()) break;
      if (!_stillInvited(member.user.id)) continue;
      final failed = await remove(member);
      if (failed?.code case ChatRoomError.notPending || ChatRoomError.busy) continue;
      if (failed == null) {
        refused = 0;
        _cancelling = (done: ++done, total: picked.length);
        _notify();
      } else {
        error = failed;
        if (failed.code == 'RATE_LIMITED' || failed.outcomeUnknown || ++refused == _maxRefused) break;
      }
      await Future<void>.delayed(_cancelGap);
    }
    _cancelling = null;
    if (error?.code == 'RATE_LIMITED') _outdated = true;
    _notify();
    if (error != null && !_outdated && !_closed) unawaited(reload());
    return (done: done, error: error);
  }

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
    } else if (_cancelling == null && (error == null ? _loading : !error.needsConfirm)) {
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
    unawaited(_presence.cancel());
    super.dispose();
  }
}

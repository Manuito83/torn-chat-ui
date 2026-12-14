import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

import '../models/chat_kept_room.dart';
import '../models/chat_models.dart';
import '../models/chat_source.dart';
import 'chat_controller.dart';
import 'chat_prefs.dart';

/// Last messages of player rooms
class ChatKeptRooms extends ChangeNotifier {
  ChatKeptRooms(
    this._source,
    this._chat,
    this._prefs, {
    Future<Directory> Function()? locate,
    this.saveDelay = const Duration(seconds: 4),
  }) : _locate = locate ?? getApplicationSupportDirectory;

  final ChatSource _source;
  final ChatController _chat;
  final ChatPrefs _prefs;
  final Future<Directory> Function() _locate;
  final Duration saveDelay;

  final Map<String, ChatKeptRoom> _kept = {};
  // Straight from Torn's list
  Map<String, ChatRoom> _joined = const {};

  // Torn still lists them for a moment
  final Set<String> _out = {};

  // Newer than the next page
  final Set<String> _live = {};

  StreamSubscription<ChatEvent>? _events;
  bool _loaded = false;
  final List<ChatEvent> _early = [];

  final Set<String> _dirty = {};
  Timer? _timer;
  Future<void> _disk = Future.value();

  static final _safeId = RegExp(r'^[A-Za-z0-9_-]+$');

  List<ChatKeptRoom> get deleted => _prefs.keepDeletedRooms ? _kept.values.where((k) => k.deleted).toList() : const [];

  bool isDeleted(String roomId) => _prefs.keepDeletedRooms && (_kept[roomId]?.deleted ?? false);

  Future<void> start() async {
    if (_events != null) return;
    _events = _source.events.listen((event) => _loaded ? _onEvent(event) : _early.add(event));
    _prefs.keepDeletedRooms ? await _load() : await clear();
    _loaded = true;
    _prefs.addListener(_onPrefs);
    _onPrefs();
    _early
      ..forEach(_onEvent)
      ..clear();
    notifyListeners();
  }

  Future<Directory> _dir() async => Directory('${(await _locate()).path}/chat_kept_rooms');

  Future<void> _load() async {
    try {
      final dir = await _dir();
      if (!await dir.exists()) return;
      await for (final file in dir.list()) {
        if (file is File) await _read(file);
      }
    } catch (e) {
      debugPrint('Kept rooms not read: $e');
    }
  }

  Future<void> _read(File file) async {
    try {
      final kept = file.path.endsWith('.json') ? ChatKeptRoom.decode(await file.readAsString()) : null;
      kept == null ? await file.delete() : _kept[kept.room.id] = kept;
    } catch (e) {
      debugPrint('Kept room not read: $e');
    }
  }

  void _onPrefs() {
    if (!_prefs.keepDeletedRooms && _kept.isNotEmpty) clear();
  }

  void _onEvent(ChatEvent event) {
    if (event is ChatRoomsEvent) return _onRooms(event);
    if (!_prefs.keepDeletedRooms) return;
    switch (event) {
      case ChatHistoryEvent(:final roomId, :final messages, isOlderPage: true):
        _change(roomId, (all) => keptAfterPage(all, messages));
      case ChatHistoryEvent(:final roomId, :final messages):
        _change(roomId, (all) => keptAfterPage(all, messages, keepNewer: (m) => _live.contains(m.id)));
        _live.removeAll([for (final m in messages) m.id]);
      case ChatMessageEvent(:final message):
        if (_joined.containsKey(message.roomId)) _live.add(message.id);
        _change(message.roomId, (all) => keptMessages(all, [message]));
      case ChatPeekEvent(:final roomId, last: final last?):
        _change(roomId, (all) => keptMessages(all, [last]));
      case ChatMessageDeletedEvent(:final roomId, :final messageId):
        _change(roomId, (all) => all.where((m) => m.id != messageId).toList());
      case ChatMessageEditedEvent(:final roomId, :final messageId, :final content):
        _change(roomId, (all) => [for (final m in all) m.id == messageId ? m.withContent(content) : m]);
      default:
    }
  }

  void _change(String roomId, List<ChatMessage> Function(List<ChatMessage> all) edit) {
    final owner = _chat.myUserId;
    final room = _joined[roomId];
    if (owner == null || room == null || _out.contains(roomId) || !_safeId.hasMatch(roomId)) return;
    _put(ChatKeptRoom(owner, room, edit(_kept[roomId]?.messages ?? const [])));
  }

  void _onRooms(ChatRoomsEvent event) {
    if (event.rooms.isEmpty) return;
    _joined = {
      for (final r in event.rooms)
        if (r.type == ChatRoomType.custom) r.id: r,
    };
    _out.retainWhere(_joined.containsKey);
    final gone = {
      for (final p in event.pending)
        if (p.removedWhy == 'room_deleted') p.room.id,
    };
    final me = _chat.myUserId;
    for (final k in _kept.values.toList()) {
      final id = k.room.id;
      final mine = me == null || k.owner == me;
      if (mine && (k.deleted || _joined.containsKey(id))) continue;
      mine && gone.contains(id) && k.hasTalk ? _put(k.asDeleted()) : remove(id);
    }
  }

  void _put(ChatKeptRoom room) {
    _kept[room.room.id] = room;
    _dirty.add(room.room.id);
    _timer ??= Timer(saveDelay, save);
    if (room.deleted) notifyListeners();
  }

  void join(String roomId) => _out.remove(roomId);

  void leave(String roomId) {
    _out.add(roomId);
    remove(roomId);
  }

  void remove(String roomId) {
    if (_kept.remove(roomId) == null) return;
    _dirty.add(roomId);
    unawaited(save());
    notifyListeners();
  }

  Future<void> save() {
    _timer?.cancel();
    _timer = null;
    final ids = _dirty.toList();
    _dirty.clear();
    if (ids.isEmpty) return _disk;
    final texts = {for (final id in ids) id: _kept[id]?.encode()};
    return _onDisk((dir) async {
      await dir.create(recursive: true);
      for (final MapEntry(key: id, value: text) in texts.entries) {
        final file = File('${dir.path}/$id.json');
        if (text == null) {
          if (await file.exists()) await file.delete();
          continue;
        }
        final fresh = File('${file.path}.new');
        await fresh.writeAsString(text, flush: true);
        await fresh.rename(file.path);
      }
    });
  }

  Future<void> clear() {
    _timer?.cancel();
    _timer = null;
    _kept.clear();
    _live.clear();
    _out.clear();
    _dirty.clear();
    notifyListeners();
    return _onDisk((dir) async {
      if (await dir.exists()) await dir.delete(recursive: true);
    });
  }

  // One at a time, in order
  Future<void> _onDisk(Future<void> Function(Directory dir) work) => _disk = _disk.then((_) async {
    try {
      await work(await _dir());
    } catch (e) {
      debugPrint('Kept rooms not saved: $e');
    }
  });

  @override
  void dispose() {
    _timer?.cancel();
    _events?.cancel();
    _prefs.removeListener(_onPrefs);
    super.dispose();
  }
}

import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart' show listEquals;
import 'package:material_ui/material_ui.dart';
import 'package:torn_chat_core/split_side.dart';
import '../models/chat_models.dart';
import '../models/chat_window_frame.dart';
import '../providers/chat_controller.dart';
import '../providers/chat_prefs.dart';
import '../providers/chat_ticker_queue.dart';
import 'chat_scope.dart';
import 'chat_screen_route.dart';

class ChatMinimized {
  const ChatMinimized(this.roomId, {this.window = false, this.offset = 0, this.frozenAtId});

  final String roomId;
  final bool window;
  final double offset;
  final String? frozenAtId;
}

class ChatBigWindow {
  const ChatBigWindow({this.roomId, this.minimized = false, this.full = false, this.below = const {}, this.side});

  /// Null shows the list
  final String? roomId;
  final bool minimized;
  final bool full;

  /// Small windows drawn under it
  final Set<String> below;

  /// Split panel it was opened from
  final SplitSide? side;

  ChatBigWindow copyWith({bool? minimized, bool? full, Set<String>? below}) => ChatBigWindow(
    roomId: roomId,
    minimized: minimized ?? this.minimized,
    full: full ?? this.full,
    below: below ?? this.below,
    side: side,
  );

  ChatBigWindow inRoom(String? id) =>
      ChatBigWindow(roomId: id, minimized: minimized, full: full, below: below, side: side);

  /// State, room, then the frame
  static List<String> encode(ChatBigWindow? bigWindow, Rect? frame) => [
    if (bigWindow == null) 'closed' else (bigWindow.minimized ? 'min' : 'open'),
    bigWindow?.roomId ?? '',
    if (frame != null)
      for (final v in [frame.left, frame.top, frame.width, frame.height]) v.toStringAsFixed(1),
  ];

  static ({ChatBigWindow? bigWindow, Rect? frame}) decode(List<String> saved) {
    if (saved.length < 2) return (bigWindow: null, frame: null);
    final v = saved.skip(2).take(4).map(double.tryParse).toList();
    final frame = v.length == 4 && !v.contains(null) ? Rect.fromLTWH(v[0]!, v[1]!, v[2]!, v[3]!) : null;
    final bigWindow = switch (saved[0]) {
      'open' || 'min' => ChatBigWindow(roomId: saved[1].isEmpty ? null : saved[1], minimized: true),
      _ => null,
    };
    return (bigWindow: bigWindow, frame: frame);
  }
}

/// Open windows and full chat
class ChatOnScreen {
  const ChatOnScreen({this.stack = const [], this.bigFull = false, this.page = false, this.pageRoom});

  /// Back to front, with [ChatWindows.bigWindowId]
  final List<String> stack;

  /// Big window filling the screen
  final bool bigFull;

  final bool page;
  final String? pageRoom;

  static const String _full = ':full';
  static const String _screen = ':screen:';

  bool get isEmpty => stack.isEmpty && !page;

  List<String> encode() => [...stack, if (bigFull) _full, if (page) '$_screen${pageRoom ?? ''}'];

  static ChatOnScreen decode(List<String> saved) {
    final room = saved.where((e) => e.startsWith(_screen)).firstOrNull?.substring(_screen.length);
    return ChatOnScreen(
      stack: [
        for (final e in saved.toSet())
          if (e == ChatWindows.bigWindowId || (e.isNotEmpty && !e.startsWith(':'))) e,
      ],
      bigFull: saved.contains(_full),
      page: room != null,
      pageRoom: room == null || room.isEmpty ? null : room,
    );
  }
}

class _TopWatch extends NavigatorObserver {
  _TopWatch(this._out);

  final ValueNotifier<Route<dynamic>?> _out;
  Route<dynamic>? _top;

  void _set(Route<dynamic>? route) {
    _top = route;
    scheduleMicrotask(() => _out.value = _top);
  }

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) => _set(route);

  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) => _set(previousRoute);

  @override
  void didRemove(Route<dynamic> route, Route<dynamic>? previousRoute) {
    if (route == _top) _set(previousRoute);
  }

  @override
  void didReplace({Route<dynamic>? newRoute, Route<dynamic>? oldRoute}) {
    if (oldRoute == _top) _set(newRoute);
  }
}

/// Chat windows and navigation state
class ChatWindows {
  ChatWindows(
    this._chat, {
    required bool Function() sessionOk,
    required bool Function(String) unlisted,
    required Widget Function(String? roomId, String? messageId, bool saved) buildChatPage,
    required Widget Function(String roomId, String? messageId) buildConversationPage,
  }) : _sessionOk = sessionOk,
       _unlisted = unlisted,
       _buildChatPage = buildChatPage,
       _buildConversationPage = buildConversationPage;

  /// The big window in [stackOrder]
  static const String bigWindowId = ':bigWindow';

  final ChatRuntime _chat;
  final bool Function() _sessionOk;
  final bool Function(String) _unlisted;
  final Widget Function(String? roomId, String? messageId, bool saved) _buildChatPage;
  final Widget Function(String roomId, String? messageId) _buildConversationPage;

  final ValueNotifier<bool> screenOpen = ValueNotifier(false);
  final ChatTickerDemo tickerDemo = ChatTickerDemo();

  /// Pinged when a reply asks for focus
  final ValueNotifier<int> composerFocus = ValueNotifier(0);
  String? _focusRoom;

  /// Top route of the app navigator
  final ValueNotifier<Route<dynamic>?> rootTop = ValueNotifier(null);
  late final NavigatorObserver rootWatch = _TopWatch(rootTop);

  /// Top route of the drawer navigator
  final ValueNotifier<Route<dynamic>?> homeTop = ValueNotifier(null);
  late final NavigatorObserver homeWatch = _TopWatch(homeTop);

  /// Dialog on top, root or drawer
  bool get popupOnTop {
    final root = rootTop.value;
    if (root is PopupRoute) return true;
    return homeTop.value is PopupRoute && (root == null || root.isFirst);
  }

  // Profile speed dial open, bubble hides
  final ValueNotifier<bool> dialOpen = ValueNotifier(false);

  final ValueNotifier<bool> drawerOpen = ValueNotifier(false);

  static const int _maxWindows = 3;
  static const int _maxMinimized = 8;

  final ValueNotifier<ChatBigWindow?> bigWindow = ValueNotifier(null);

  /// One video plays at a time
  final ValueNotifier<Object?> playingVideo = ValueNotifier(null);

  /// Front one last
  final ValueNotifier<List<String>> quickWindows = ValueNotifier(const []);

  /// Newest last
  final ValueNotifier<List<ChatMinimized>> minimized = ValueNotifier(const []);
  ChatMinimized? _resume;
  Route<void>? _screens;

  /// Conversation pages on screen, top last
  final List<ChatMinimized Function()> shownPages = [];

  /// The one link preview window
  final ValueNotifier<({String url, int tap, String? fill})?> linkWindow = ValueNotifier(null);
  int _linkTaps = 0;

  GlobalKey<NavigatorState>? navigatorKey;

  /// Overlay navigator, above the windows
  GlobalKey<NavigatorState>? sheetsKey;
  BuildContext? get sheetsContext => sheetsKey?.currentState?.overlay?.context;

  late final Listenable shown = Listenable.merge([screenOpen, quickWindows, bigWindow]);

  ({ChatOnScreen shown, String? bigRoom})? _reopen;
  Timer? _reopenTimer;
  // Kept until the player changes something
  bool _saveHeld = false;

  static const Duration _reopenWait = Duration(seconds: 20);

  /// Conversation's Back, true when used
  bool Function()? bigWindowConversationBack;

  ChatPrefs get _prefs => _chat.prefs;
  ChatController get _controller => _chat.controller;

  bool get onScreen => screenOpen.value || quickWindows.value.isNotEmpty || bigWindowShown;

  /// True once, for the window asked
  bool takeComposerFocus(String roomId) {
    final mine = _focusRoom == roomId;
    if (mine) _focusRoom = null;
    return mine;
  }

  /// Over the cap, the back one goes
  void openQuickWindow(String roomId, {bool reply = false}) {
    _chat.statsHost.countStat('open_window');
    _focusRoom = reply ? roomId : null;
    if (reply) composerFocus.value++;
    _leaveBigWindow(roomId);
    dropMinimized(roomId);
    final open = [...quickWindows.value.where((r) => r != roomId), roomId];
    while (open.length > _maxWindows) {
      _pushMinimized(ChatMinimized(open.removeAt(0), window: true));
    }
    quickWindows.value = open;
  }

  void swapQuickWindow(String from, String to) {
    _leaveBigWindow(to);
    final now = bigWindow.value;
    if (now != null && now.below.contains(from)) bigWindow.value = now.copyWith(below: {...now.below}..remove(from));
    dropMinimized(to);
    quickWindows.value = [for (final r in quickWindows.value) r == from ? to : r];
  }

  void focusQuickWindow(String roomId) {
    final open = quickWindows.value;
    if (!open.contains(roomId)) return;
    final now = bigWindow.value;
    if (now != null && now.below.contains(roomId)) {
      bigWindow.value = now.copyWith(below: {...now.below}..remove(roomId));
    }
    if (open.last != roomId) quickWindows.value = [...open.where((r) => r != roomId), roomId];
  }

  /// Back to front, bigWindow as [bigWindowId]
  List<String> get stackOrder {
    final now = bigWindow.value;
    final open = quickWindows.value;
    if (now == null || now.minimized) return open;
    return [...open.where(now.below.contains), ChatWindows.bigWindowId, ...open.where((r) => !now.below.contains(r))];
  }

  bool get bigWindowShown => bigWindow.value?.minimized == false;

  bool get bigWindowFull => bigWindowShown && bigWindow.value!.full;

  bool bigWindowHolds(String roomId) => bigWindowShown && bigWindow.value?.roomId == roomId;

  void _leaveBigWindow(String roomId) {
    final now = bigWindow.value;
    if (now == null || (now.roomId != roomId && !now.below.contains(roomId))) return;
    bigWindow.value = ChatBigWindow(
      roomId: now.roomId == roomId ? null : now.roomId,
      minimized: now.minimized,
      full: now.full,
      below: {...now.below}..remove(roomId),
      side: now.side,
    );
  }

  void openBigWindow({SplitSide? side}) {
    leaveScreens();
    final now = bigWindow.value;
    bigWindow.value = ChatBigWindow(
      roomId: now?.roomId,
      full: now?.full ?? false,
      below: {...quickWindows.value},
      side: side,
    );
  }

  /// Shown with no quick window over it
  bool get bigWindowOnTop {
    final now = bigWindow.value;
    return now != null && !now.minimized && quickWindows.value.every(now.below.contains);
  }

  /// False when it closed
  bool toggleBigWindow({SplitSide? side}) {
    final now = bigWindow.value;
    final sameSide = now?.side == null || side == null || now?.side == side;
    if (now != null && !now.minimized && sameSide) {
      if (bigWindowOnTop) {
        closeBigWindow();
        return false;
      }
      focusBigWindow();
      return true;
    }
    openBigWindow(side: side);
    return true;
  }

  /// Tap on the chat button
  void launch(NavigatorState navigator, {SplitSide? side, bool toggle = false}) {
    final room = _controller.backTo;
    if (_prefs.launcherTap == ChatLauncherTap.full) {
      open(navigator, roomId: room);
      return;
    }
    if (!toggle) {
      openBigWindow(side: side);
    } else if (!toggleBigWindow(side: side)) {
      return;
    }
    if (room != null) setBigWindowRoom(room);
    _chat.statsHost.countStat('open_big_window');
  }

  void bigWindowBack() {
    if (bigWindowConversationBack?.call() ?? false) return;
    bigWindow.value?.roomId == null ? minimizeBigWindow() : setBigWindowRoom(null);
  }

  void setBigWindowRoom(String? roomId) {
    final now = bigWindow.value;
    if (now == null || now.roomId == roomId) return;
    if (roomId != null) _freeRoom(roomId);
    bigWindow.value = now.inRoom(roomId);
  }

  // Kept as a bubble if drafted
  void _freeRoom(String roomId) {
    if (!quickWindows.value.contains(roomId)) return;
    _prefs.draftFor(roomId).isEmpty ? closeQuickWindow(roomId) : minimizeQuickWindow(roomId);
  }

  void focusBigWindow() {
    final now = bigWindow.value;
    if (now == null || quickWindows.value.every(now.below.contains)) return;
    bigWindow.value = now.copyWith(below: {...quickWindows.value});
  }

  void minimizeBigWindow() {
    final now = bigWindow.value;
    if (now == null || now.minimized) return;
    if (!_prefs.canMinimize) return closeBigWindow();
    bigWindow.value = now.copyWith(minimized: true);
  }

  void restoreBigWindow() {
    final now = bigWindow.value;
    if (now == null || !now.minimized) return;
    leaveScreens();
    bigWindow.value = now.copyWith(minimized: false, below: {...quickWindows.value});
  }

  void closeBigWindow() => bigWindow.value = null;

  void toggleBigWindowFull() {
    final now = bigWindow.value;
    if (now != null) bigWindow.value = now.copyWith(full: !now.full);
  }

  void popOutBigWindow() {
    final room = bigWindow.value?.roomId;
    if (room != null) openQuickWindow(room);
  }

  void expandBigWindow({bool saved = false}) {
    final room = bigWindow.value?.roomId;
    closeBigWindow();
    unawaited(_openOnceClosed(room, saved: saved));
  }

  // Closing window holds the room until disposed
  Future<void> _openOnceClosed(String? roomId, {bool saved = false}) async {
    final navigator = navigatorKey?.currentState;
    if (navigator == null) return;
    await WidgetsBinding.instance.endOfFrame;
    if (navigator.mounted) await open(navigator, roomId: roomId, saved: saved);
  }

  // Back as a bubble, never a room
  @visibleForTesting
  void loadBigWindow() => bigWindow.value = ChatBigWindow.decode(_prefs.bigWindow).bigWindow;

  /// Bubbles now, open ones when ready
  void restoreWindows() {
    shown.removeListener(_onShownChanged);
    _controller.removeListener(saveOnScreen);
    if (_prefs.canMinimize) {
      minimized.value = [
        for (final entry in _prefs.windows) ChatMinimized(decodeChatWindow(entry).roomId, window: true),
      ];
      loadBigWindow();
    }
    _saveHeld = false;
    _armReopen();
    shown.addListener(_onShownChanged);
    _controller.addListener(saveOnScreen);
  }

  void _onShownChanged() {
    if (onScreen) _controller.backTo = null;
    _saveHeld = false;
    saveOnScreen();
  }

  Iterable<String> get reopening => _reopen?.shown.stack.where((id) => id != ChatWindows.bigWindowId) ?? const [];

  @visibleForTesting
  void saveOnScreen() {
    if (_reopen != null || _saveHeld) return;
    final now = ChatOnScreen(
      stack: stackOrder,
      bigFull: bigWindowFull,
      page: screenOpen.value,
      pageRoom: screenOpen.value ? shownPages.lastOrNull?.call().roomId : null,
    ).encode();
    if (!listEquals(now, _prefs.onScreen)) _prefs.setOnScreen(now);
  }

  void _armReopen() {
    dropReopen();
    if (!_prefs.reopenChats) return;
    final shown = ChatOnScreen.decode(_prefs.onScreen);
    if (shown.isEmpty) return;
    _reopen = (shown: shown, bigRoom: ChatBigWindow.decode(_prefs.bigWindow).bigWindow?.roomId);
    _reopenTimer = Timer(_reopenWait, () {
      dropReopen();
      _saveHeld = true;
    });
    _controller.addListener(tryReopen);
    rootTop.addListener(tryReopen);
    homeTop.addListener(tryReopen);
    tryReopen();
  }

  void dropReopen() {
    _reopen = null;
    _reopenTimer?.cancel();
    _reopenTimer = null;
    _controller.removeListener(tryReopen);
    rootTop.removeListener(tryReopen);
    homeTop.removeListener(tryReopen);
  }

  @visibleForTesting
  void tryReopen() {
    final pending = _reopen;
    if (pending == null || !_chat.session.usable || !_sessionOk()) return;
    final shown = pending.shown;
    final navigator = navigatorKey?.currentState;
    final page = shown.page && !screenOpen.value;
    // The full chat waits for dialogs
    if (page && (navigator == null || popupOnTop || !(rootTop.value?.isFirst ?? true))) return;
    dropReopen();
    // Asked from a notification, it wins
    if (screenOpen.value) return;
    final rooms = [
      for (final id in shown.stack)
        if (id != ChatWindows.bigWindowId && !_unlisted(id)) id,
    ];
    final asked = quickWindows.value;
    for (final id in rooms) {
      _leaveBigWindow(id);
      dropMinimized(id);
    }
    final windows = [...rooms.where((id) => !asked.contains(id)), ...asked];
    while (windows.length > _maxWindows) {
      _pushMinimized(ChatMinimized(windows.removeAt(0), window: true));
    }
    quickWindows.value = windows;
    if (shown.stack.contains(ChatWindows.bigWindowId) && !bigWindowShown) {
      final room = bigWindow.value == null ? pending.bigRoom : bigWindow.value!.roomId;
      final keep = room != null && !windows.contains(room) && !_unlisted(room);
      bigWindow.value = ChatBigWindow(
        roomId: keep ? room : null,
        full: shown.bigFull,
        below: {...shown.stack.takeWhile((id) => id != ChatWindows.bigWindowId).where(windows.contains)},
      );
    }
    if (page) {
      final room = shown.pageRoom;
      unawaited(open(navigator!, roomId: room == null || _unlisted(room) ? null : room));
    }
  }

  /// Without [roomId], all of them
  void closeQuickWindow([String? roomId]) {
    quickWindows.value = roomId == null ? const [] : [...quickWindows.value.where((r) => r != roomId)];
  }

  /// Without [roomId], the front one
  void minimizeQuickWindow([String? roomId]) {
    final room = roomId ?? quickWindows.value.lastOrNull;
    if (room == null || !quickWindows.value.contains(room)) return;
    _pushMinimized(ChatMinimized(room, window: true));
    closeQuickWindow(room);
  }

  void hideQuickWindows() {
    minimizeBigWindow();
    if (quickWindows.value.isEmpty) return;
    for (final roomId in quickWindows.value) {
      _pushMinimized(ChatMinimized(roomId, window: true));
    }
    quickWindows.value = const [];
  }

  void minimize(String roomId, {double offset = 0, String? frozenAtId}) {
    leaveScreens();
    _pushMinimized(ChatMinimized(roomId, offset: offset, frozenAtId: frozenAtId));
  }

  // Switched off, the bubbles close
  void dropBubbles() {
    if (_prefs.canMinimize) return;
    if (minimized.value.isNotEmpty) minimized.value = const [];
    if (bigWindow.value?.minimized ?? false) closeBigWindow();
  }

  void _pushMinimized(ChatMinimized item) {
    if (!_prefs.canMinimize) return;
    final list = [...minimized.value.where((m) => m.roomId != item.roomId), item];
    minimized.value = list.sublist(math.max(0, list.length - _maxMinimized));
  }

  void dropMinimized(String roomId) {
    if (!minimized.value.any((m) => m.roomId == roomId)) return;
    minimized.value = [...minimized.value.where((m) => m.roomId != roomId)];
  }

  void popOut(String roomId) {
    leaveScreens();
    openQuickWindow(roomId);
  }

  /// Without [item], the newest
  void restore([ChatMinimized? item]) {
    final last = item ?? minimized.value.lastOrNull;
    final navigator = navigatorKey?.currentState;
    if (last == null) return;
    if (last.window) return openQuickWindow(last.roomId);
    if (navigator == null) return;
    _resume = last;
    open(navigator, roomId: last.roomId);
  }

  /// Once, for the page that reopens it
  ChatMinimized? takeResume(String roomId) {
    final resume = _resume;
    _resume = null;
    return resume?.roomId == roomId ? resume : null;
  }

  void leaveScreens() {
    final navigator = navigatorKey?.currentState;
    final screens = _screens;
    if (navigator == null || screens == null || !screens.isActive) return;
    navigator.popUntil((route) => route == screens);
    navigator.pop();
  }

  void expandQuickWindow([String? roomId]) {
    final room = roomId ?? quickWindows.value.lastOrNull;
    if (room == null) return;
    closeQuickWindow(room);
    unawaited(_openOnceClosed(room));
  }

  /// Next account starts clean
  void forget() {
    quickWindows.value = const [];
    minimized.value = const [];
    bigWindow.value = null;
  }

  /// By the preview setting unless [always]
  Future<void> openLink(String url, {bool always = false, String? fill}) async {
    if (!always && !_prefs.linkWindow) return _chat.platformHost.openUrl(url, newTab: _prefs.linkNewTab);
    FocusManager.instance.primaryFocus?.unfocus();
    linkWindow.value = (url: url, tap: ++_linkTaps, fill: fill);
  }

  void closeLinkWindow() => linkWindow.value = null;

  /// Chat to bubbles, app on its first route
  NavigatorState? leaveForBrowser({String? backTo}) {
    final navigator = navigatorKey?.currentState;
    if (navigator == null) return null;
    closeLinkWindow();
    // Back to this conversation, not the list
    final page = screenOpen.value ? shownPages.lastOrNull?.call() : null;
    if (page != null) _pushMinimized(page);
    hideQuickWindows();
    navigator.popUntil((route) => route.isFirst);
    _controller.backTo = backTo;
    return navigator;
  }

  Future<void> openDm(ChatUser user) async {
    final navigator = navigatorKey?.currentState;
    if (navigator == null) return;
    final roomId = ChatRoom.dmId(user.id);
    closeQuickWindow(roomId);
    hideQuickWindows();
    _controller.addDraftDm(user);
    await _openOnceClosed(roomId);
  }

  Future<void> open(NavigatorState navigator, {String? roomId, String? messageId, bool saved = false}) async {
    final session = _chat.session;
    if (!session.compiled) return;
    if (screenOpen.value) {
      if (roomId == null || _controller.isOnScreen(roomId)) return;
      await navigator.push(ChatScreenRoute(chat: _controller, page: _buildConversationPage(roomId, messageId)));
      _controller.closeConversation(roomId);
      return;
    }
    if (!_prefs.inAppEnabled) session.setEnabled(true);
    minimized.value = [...minimized.value.where((m) => m.window && m.roomId != roomId)];
    minimizeBigWindow();
    screenOpen.value = true;
    final route = ChatScreenRoute<void>(chat: _controller, page: _buildChatPage(roomId, messageId, saved));
    _screens = route;
    await navigator.push(route);
    if (_screens == route) _screens = null;
    screenOpen.value = false;
  }
}

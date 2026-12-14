import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/foundation.dart';
import 'package:torn_chat_core/app_lifecycle.dart';
import '../models/chat_alerts.dart';
import '../models/chat_inbox_snapshot.dart';
import '../models/chat_models.dart';
import '../models/chat_reminder.dart';
import '../models/chat_short_text.dart';
import '../models/chat_tap_payload.dart';
import '../providers/chat_api_host.dart';
import '../providers/chat_controller.dart';
import '../providers/chat_platform_host.dart';
import '../providers/chat_prefs.dart';
import '../providers/chat_push_rules.dart';
import '../providers/chat_stats_host.dart';
import 'chat_clock.dart';
import 'chat_scope.dart';
import 'chat_toast.dart';
import 'chat_windows.dart';

/// None while logged out
typedef ChatLogin = ({bool none, int? playerId});

/// Chat start-up and account state
class ChatSession {
  ChatSession({
    VoidCallback? onStartShareIn,
    VoidCallback? onStarted,
    VoidCallback? onStopped,
    VoidCallback? onAccountChanged,
    VoidCallback? onAccountWiped,
  }) : _onStartShareIn = onStartShareIn,
       _onStarted = onStarted,
       _onStopped = onStopped,
       _onAccountChanged = onAccountChanged,
       _onAccountWiped = onAccountWiped;

  final VoidCallback? _onStartShareIn;
  final VoidCallback? _onStarted;
  final VoidCallback? _onStopped;
  final VoidCallback? _onAccountChanged;
  final VoidCallback? _onAccountWiped;

  /// Remote Config native_chat_enabled
  final ValueNotifier<bool> remoteEnabled = ValueNotifier(true);

  final ValueNotifier<bool> keyValid = ValueNotifier(false);

  @visibleForTesting
  bool? engineOverride;

  @visibleForTesting
  late Future<String?> Function() fetchEmblem = () => _api.fetchOwnFactionEmblem();

  bool _started = false;
  AppLifecycleListener? _lifecycle;
  ValueListenable<ChatLogin>? _login;
  bool _hadLogin = false;
  Listenable? _web;
  String _webUrls = '';
  Listenable? _highlight;
  String _roomKeys = '';
  String _pushRules = '';
  int? _owner;
  bool _pushTap = false;
  bool _emblemDone = false;
  DateTime _emblemNext = DateTime(0);
  int _emblemTries = 0;
  int? _emblemFor;

  ChatController get _chat => chatRuntime().controller;
  ChatPrefs get _prefs => chatRuntime().prefs;
  ChatWindows get _windows => chatRuntime().windows;
  ChatPlatformHost get _platform => chatRuntime().platformHost;
  ChatStatsHost get _stats => chatRuntime().statsHost;
  ChatApiHost get _api => chatRuntime().apiHost;

  bool get engineEnabled => engineOverride ?? _platform.engineEnabled;

  bool get compiled => engineEnabled && remoteEnabled.value;

  /// Bubble, ticker, drawer logo and shortcuts
  bool get usable => compiled && _prefs.inAppEnabled && keyValid.value;

  bool get listens => compiled && keyValid.value && (_prefs.inAppEnabled || _prefs.dmPush);

  /// Chat connection runs
  bool get shouldRun => listens && !_chat.loggedOut;

  ValueListenable<ChatLogin>? get login => _login;

  bool get noLogin => _login?.value.none ?? false;

  Future<void> _publishAppIconMenu() => _platform.publishShortcuts();

  Future<void> start({ValueListenable<ChatLogin>? login}) async {
    _onStartShareIn?.call();
    if (!engineEnabled) return;
    _login ??= login;
    remoteEnabled.value = await _prefs.store.getNativeChatRemoteEnabled();
    if (!compiled) {
      _reportMode();
      return _publishAppIconMenu();
    }
    if (_started) return;
    _started = true;
    await _prefs.load();
    _prefs.unknownRoomSink = _stats.recordUnknownRoom;
    _owner = await _prefs.store.getNativeChatOwner();
    if (_owner! > 0) _chat.restoreUserId(_owner!);
    final saved = ChatInboxSnapshot.decode(await _prefs.store.getNativeChatInbox(), _owner!);
    _chat.restoreInbox(saved);
    unawaited(_warmImages(saved));
    unawaited(chatRuntime().keptRooms.start());
    unawaited(chatRuntime().roomPhotos.start({for (final look in _prefs.roomLooks.values) ?look.photo}));
    _chat.onInboxChanged = _prefs.store.setNativeChatInbox;
    _prefs.addListener(_syncPush);
    _prefs.addListener(_syncRun);
    _prefs.addListener(_reportMode);
    _syncPush();
    _chat.restorePaused();
    _windows.restoreWindows();
    // Before the page sends its first rooms
    _chat.alertStream.listen(_notify);
    _chat.addListener(_askEmblem);
    _chat.addListener(_watchWeb);
    _chat.addListener(_platform.watchBrowserTab);
    _chat.addListener(_watchSettings);
    _chat.addListener(_watchOwner);
    _chat.addListener(_watchRooms);
    _chat.goneStream.listen(onRoomGone);
    _platform.engineData.where((m) => m['k'] == 'health').listen(_stats.recordHealth);
    _platform.notificationTaps.listen(_onNotificationTap);
    _onStarted?.call();
    chatRuntime().factionEvents.start();
    chatRuntime().factionHeadlines.start();
    _lifecycle ??= AppLifecycleListener(
      onResume: () {
        _chat.resumed();
        _reportMode();
        _platform.checkBrowserTab();
        _platform.syncBrowserTabFreeze();
      },
      onPause: () {
        _chat.paused();
        unawaited(chatRuntime().keptRooms.save());
        _publishAppIconMenu();
        _platform.syncBrowserTabFreeze();
      },
    );
    _watchKey();
    _login?.addListener(_onLogin);
    _hadLogin = _login != null && !noLogin;
    await _publishAppIconMenu();
    _reportMode();
    if (!shouldRun) return;
    // After the drawer's first frame
    await WidgetsBinding.instance.endOfFrame;
    _syncRun();
  }

  void _reportMode() => _stats.reportStats(_prefs, remote: remoteEnabled.value, loaded: _started);

  void _watchKey() {
    final valid = _api.apiKeyValid;
    if (valid == null) return;
    keyValid.value = valid.value;
    valid.addListener(() => keyValid.value = valid.value);
    keyValid.addListener(_onKey);
  }

  void _onKey() {
    if (!keyValid.value) {
      _windows.hideQuickWindows();
      _windows.closeLinkWindow();
    }
    _syncRun();
    _publishAppIconMenu();
  }

  // Every login and logout
  void _onLogin() {
    if (!_started) return;
    final login = _login!.value;
    final had = _hadLogin;
    _hadLogin = !login.none;
    if (!login.none) {
      final id = login.playerId;
      final mine = _chat.myUserId;
      final changed = id != null && mine != null && id != mine;
      if (changed) {
        _onAccountChanged?.call();
        _prefs.setTestFactionRoom(null);
      }
      _chat.onLogin(accountChanged: changed);
    } else if (logoutStops(_chat, hadLogin: had)) {
      _chat.onLogout();
    } else {
      return;
    }
    _syncRun();
  }

  /// Failed logins also say none
  @visibleForTesting
  static bool logoutStops(ChatController chat, {required bool hadLogin}) {
    if (chat.loggedOut || chat.needsLogin) return false;
    return hadLogin || chat.connection == ChatConnection.connected;
  }

  /// Starts or stops the chat engine
  void _syncRun() {
    final platform = _platform;
    if (shouldRun && !platform.engineActive) {
      platform.startEngine();
      _chat.resetStall();
    } else if (!shouldRun && platform.engineActive) {
      platform.stopEngine();
    }
    platform.checkBrowserTab();
  }

  // Shortcuts follow the rooms Torn lists
  void _watchRooms() {
    final keys = _chat.rooms.map((r) => r.id).join(',');
    if (keys == _roomKeys) return;
    _roomKeys = keys;
    final windows = _windows;
    for (final id in {
      ...windows.minimized.value.map((m) => m.roomId),
      ...windows.quickWindows.value,
    }.where(_chat.isUnlisted)) {
      windows.closeQuickWindow(id);
      windows.dropMinimized(id);
    }
    if (windows.bigWindow.value?.roomId case final id? when _chat.isUnlisted(id)) windows.setBigWindowRoom(null);
    _publishAppIconMenu();
  }

  @visibleForTesting
  void onRoomGone(ChatRoom room) {
    final windows = _windows;
    final open =
        windows.quickWindows.value.contains(room.id) ||
        windows.bigWindow.value?.roomId == room.id ||
        windows.minimized.value.any((m) => m.roomId == room.id) ||
        _chat.isOnScreen(room.id);
    windows.closeQuickWindow(room.id);
    windows.dropMinimized(room.id);
    if (windows.bigWindow.value?.roomId == room.id) windows.setBigWindowRoom(null);
    if (!open) return;
    chatToast(
      room.type == ChatRoomType.custom
          ? '${room.name} chat closed, the room is no longer available'
          : '${room.name} chat closed: you left the ${room.id == 'poker' ? 'table' : 'room'}',
    );
  }

  void _watchSettings() {
    final changes = _platform.browserHighlightChanges;
    if (_highlight != null || changes == null) return;
    _highlight = changes..addListener(_syncBrowser);
    _prefs.wordsSink = _platform.setBrowserHighlightWords;
    _syncBrowser();
  }

  void _syncBrowser() {
    final highlight = _platform.browserHighlight;
    if (highlight == null) return;
    _prefs.syncBrowser(enabled: highlight.enabled, words: highlight.words, color: highlight.color);
  }

  // Browser Torn pages bring the session
  void _watchWeb() {
    final tabs = _platform.browserTabsChanges;
    if (_chat.needsLogin && _web == null && tabs != null) {
      _web = tabs..addListener(_onWeb);
      _webUrls = _tornUrls();
    } else if (!_chat.needsLogin && _web != null) {
      _web!.removeListener(_onWeb);
      _web = null;
    }
  }

  String _tornUrls() => _platform.browserTabUrls.where((u) => u.contains('torn.com')).join(' ');

  void _onWeb() {
    if (_web == null) return;
    final urls = _tornUrls();
    if (urls == _webUrls) return;
    _webUrls = urls;
    if (!_chat.loggedOut) return _chat.retrySession();
    // Maybe a login in the browser
    _chat.onLogin();
    _syncRun();
  }

  void _notify(ChatAlert alert) {
    final m = alert.message;
    final room = _chat.roomById(m.roomId);
    // Chat off still alerts DMs
    final wanted = _prefs.inAppEnabled ? _prefs.alertNotify : _prefs.dmPush && room.isDm;
    if (!wanted || _prefs.isQuietAt(DateTime.now())) return;
    final foreground = WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed;
    if (foreground && _platform.browserTabMissing.value) return;
    if (foreground && chatRuntime().tickerOn && _prefs.tickerShows(m.roomId, alert.match)) return;
    final title = room.isDm ? m.sender.name : '${m.sender.name} in ${room.name}';
    _platform.showAlertNotification(
      id: chatAlertId(m.roomId),
      message: '${title.replaceAll(':', ' ')}: ${chatShortText(m.content, m.createdAt, clock: chatAppClock().clock)}',
      payload: chatTapPayload(m.roomId),
      toneCode: _prefs.toneForAlert(alert).code,
    );
  }

  String dmTapPayload(int userId, [String? name]) {
    final room = ChatRoom.dmId(userId);
    if (name != null && name.isNotEmpty) _chat.noteSender(room, name);
    _pushTap = true;
    return chatTapPayload(room);
  }

  Future<void> _onNotificationTap(String? payload) async {
    final source = _pushTap ? 'push' : 'in_app_alert';
    _pushTap = false;
    if (!compiled) return;
    final reminder = ChatReminders.fromPayload(payload);
    final reminderNav = _windows.navigatorKey?.currentState;
    if (reminder != null && reminderNav != null) {
      _windows.hideQuickWindows();
      _stats.recordNotificationOpen('reminder', 'inbox');
      _stats.countStat('open_notification');
      _windows.open(reminderNav, roomId: reminder.$1, messageId: reminder.$2);
      return;
    }
    final roomId = chatRoomFromTap(payload);
    if (roomId == null || !await chatRuntime().tapsOpenChat()) return;
    final navigator = _windows.navigatorKey?.currentState;
    final inbox = _prefs.notificationTap == ChatNotificationTap.inbox && navigator != null;
    _stats.recordNotificationOpen(source, inbox ? 'inbox' : 'window');
    _stats.countStat('open_notification');
    if (inbox) {
      _windows.hideQuickWindows();
      _windows.open(navigator, roomId: roomId);
    } else {
      _windows.openQuickWindow(roomId);
    }
  }

  void _syncPush() {
    if (!compiled) return;
    final rules = ChatPushRules.of(_prefs).encode();
    if (rules == _pushRules) return;
    _pushRules = rules;
    _platform.setPushRules(rules);
  }

  void _watchOwner() {
    final id = _chat.myUserId;
    final owner = _owner;
    if (id == null || owner == null || id == owner) return;
    _owner = id;
    _prefs.store.setNativeChatOwner(id);
    if (owner != 0) _wipeAccount();
  }

  /// Next account starts clean
  void forgetAccount() {
    _prefs.store.setNativeChatInbox('');
    if (!compiled) return;
    _owner = 0;
    _prefs.store.setNativeChatOwner(0);
    _forgetEmblem();
    _wipeAccount();
    // A stopped page ignores the reconnect
    _chat.forgetAccount();
  }

  void _wipeAccount() {
    final runtime = chatRuntime();
    unawaited(runtime.imageStore.clear());
    runtime.images.forget();
    _windows.dropReopen();
    _prefs.forgetAccount();
    _windows.forget();
    _chat.backTo = null;
    runtime.roster.clear();
    runtime.playerRooms.forgetAccount();
    unawaited(runtime.keptRooms.clear());
    runtime.api.companyCache = null;
    _onAccountWiped?.call();
    runtime.previews.forget();
    runtime.translator.forget();
    runtime.notepad.forget();
    _chat.sharePending.value = null;
    _publishAppIconMenu();
    _platform.cancelAllChatNotifications();
  }

  void _forgetEmblem() {
    _emblemFor = null;
    _emblemDone = false;
    _emblemNext = DateTime(0);
    _emblemTries = 0;
  }

  void _askEmblem() {
    if (usable) askEmblem(_chat, DateTime.now());
  }

  /// Five tries a session, foreground only
  @visibleForTesting
  void askEmblem(ChatController chat, DateTime now) {
    if (chat.myUserId != _emblemFor) {
      _emblemFor = chat.myUserId;
      _emblemDone = false;
      _emblemNext = DateTime(0);
      _emblemTries = 0;
    }
    if (_emblemDone || _emblemTries >= 5 || now.isBefore(_emblemNext)) return;
    if (!chat.ready || !chat.rooms.any((r) => r.id == 'faction')) return;
    if (appInBackground()) return;
    // API key may still be loading
    _emblemNext = now.add(Duration(seconds: 15 << _emblemTries++));
    fetchEmblem().then((image) {
      if (image == null) return;
      _emblemDone = true;
      final url = image.startsWith('http') ? image : 'https://factiontags.torn.com/$image';
      chat.setEmblem('faction', image.isEmpty ? null : url);
    });
  }

  Future<void> _warmImages(ChatInboxSnapshot? saved) async {
    try {
      final store = chatRuntime().imageStore;
      final urls = [
        if (saved != null) ...[
          for (final r in saved.rooms) ?r.emblemUrl,
          for (final r in saved.rooms) ?r.peer?.avatarUrl,
        ],
        ...await store.recent(),
      ];
      await store.warm(urls.take(48));
    } catch (_) {}
  }

  void setEnabled(bool value) {
    // Back to the default safe spot
    if (value && !_prefs.inAppEnabled) _prefs.setBubbleSpot(const []);
    _prefs.setInAppEnabled(value);
    _syncRun();
    _publishAppIconMenu();
  }

  // Off hides the chat entirely
  Future<void> setRemoteEnabled(bool value) async {
    if (value == remoteEnabled.value) return;
    remoteEnabled.value = value;
    await _prefs.store.setNativeChatRemoteEnabled(value);
    if (!engineEnabled) return;
    if (value && !_started) return start();
    _pushRules = '';
    if (value) {
      _syncPush();
      _onStarted?.call();
      chatRuntime().factionEvents.start();
      chatRuntime().factionHeadlines.start();
      _syncRun();
    } else {
      _platform.setPushRules('');
      _syncRun();
      _onStopped?.call();
      chatRuntime().factionEvents.stop();
      chatRuntime().factionHeadlines.stop();
      _windows.closeLinkWindow();
      _windows.leaveScreens();
    }
    _reportMode();
    _publishAppIconMenu();
  }
}

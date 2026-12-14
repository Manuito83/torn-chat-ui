import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' show FlutterView;

import 'package:get/get.dart';
import 'package:material_ui/material_ui.dart';
import '../models/chat_models.dart';
import '../models/chat_source.dart';
import '../pages/chat_conversation_page.dart';
import '../pages/chat_page.dart';
import '../providers/chat_api.dart';
import '../providers/chat_api_host.dart';
import '../providers/chat_controller.dart';
import '../providers/chat_faction_events.dart';
import '../providers/chat_faction_headlines.dart';
import '../providers/chat_faction_roster.dart';
import '../providers/chat_image_store.dart';
import '../providers/chat_kept_rooms.dart';
import '../providers/chat_link_info.dart';
import '../providers/chat_notepad.dart';
import '../providers/chat_platform_host.dart';
import '../providers/chat_player_card.dart';
import '../providers/chat_player_rooms.dart';
import '../providers/chat_prefs.dart';
import '../providers/chat_prefs_store.dart';
import '../providers/chat_room_photos.dart';
import '../providers/chat_stats_host.dart';
import '../providers/chat_translate.dart';
import 'chat_feature_slots.dart';
import 'chat_session.dart';
import 'chat_share_widgets.dart';
import 'chat_windows.dart';

ChatRuntime chatRuntime() {
  if (!Get.isRegistered<ChatRuntime>()) throw StateError('No chat registered, call registerChatRuntime first');
  return Get.find<ChatRuntime>();
}

/// Each app calls this once at startup
ChatRuntime registerChatRuntime(ChatRuntime chat) {
  if (Get.isRegistered<ChatRuntime>()) Get.delete<ChatRuntime>(force: true);
  Get.put<ChatRuntime>(chat, permanent: true);
  return chat;
}

class ChatScope extends InheritedWidget {
  const ChatScope({super.key, required this.chat, required super.child});

  final ChatRuntime chat;

  static ChatRuntime of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<ChatScope>()?.chat ?? chatRuntime();

  static ChatRuntime read(BuildContext context) =>
      context.getInheritedWidgetOfExactType<ChatScope>()?.chat ?? chatRuntime();

  @override
  bool updateShouldNotify(ChatScope oldWidget) => chat != oldWidget.chat;
}

/// Pass it to registerChatRuntime and ChatScope
class ChatRuntime {
  ChatRuntime({
    ChatPrefsStore? prefsStore,
    required this.apiHost,
    this.statsHost = const NoopChatStatsHost(),
    required this.platformHost,
    ChatFeatureSlots? slots,
    ChatSource? source,
  }) : _prefsStore = prefsStore ?? MemoryChatPrefsStore(),
       _slots = slots,
       _givenSource = source;

  final ChatPrefsStore _prefsStore;
  final ChatApiHost apiHost;
  final ChatStatsHost statsHost;
  final ChatPlatformHost platformHost;
  final ChatFeatureSlots? _slots;
  final ChatSource? _givenSource;

  @protected
  ChatFeatureSlots createSlots() => const ChatFeatureSlots();

  @protected
  ChatSource createSource() => _givenSource ?? (throw StateError('No chat source, pass one or override createSource'));

  @protected
  ChatSession createSession() => ChatSession(onStartShareIn: ChatShareIn.start);

  late final ChatFeatureSlots slots = _slots ?? createSlots();
  late final ChatPrefs prefs = ChatPrefs(_prefsStore, () => platformHost.launchers, platformHost.launchersChanges)
    ..addListener(() => windows.dropBubbles());
  late final ChatSource _source = createSource();
  late final TornChatApi api = TornChatApi(prefs, apiHost, playerCards, roster);
  late final ChatController controller = ChatController(_source, prefs, api, () => previews.busy, statsHost);
  late final ChatPlayerRooms playerRooms = ChatPlayerRooms(_source, controller, prefs, keptRooms);
  late final ChatKeptRooms keptRooms = ChatKeptRooms(_source, controller, prefs);
  late final ChatRoomPhotos roomPhotos = ChatRoomPhotos();
  late final ChatTranslator translator = ChatTranslator();
  late final ChatNotepad notepad = ChatNotepad(
    _source,
    readCache: _prefsStore.getNativeChatNotesCache,
    writeCache: _prefsStore.setNativeChatNotesCache,
  );
  late final ChatFactionEvents factionEvents = ChatFactionEvents(controller, prefs, apiHost);
  late final ChatFactionHeadlines factionHeadlines = ChatFactionHeadlines(controller, prefs, apiHost);
  late final ChatPlayerCards playerCards = ChatPlayerCards(apiHost);
  late final ChatLinkPreviews previews = ChatLinkPreviews(apiHost, playerCards, statsHost);
  late final ChatImages images = ChatImages(prefs, previews);
  late final ChatImageStore imageStore = ChatImageStore();
  late final ChatFactionRoster roster = ChatFactionRoster(apiHost, previews);
  late BigWindowKeyboardProbe keyboardProbe = BigWindowKeyboardProbe.stats(statsHost);
  late ChatController Function() bankChat = () => controller;

  late final ChatWindows windows = ChatWindows(
    this,
    sessionOk: () => sessionOk(),
    unlisted: (id) => isUnlisted(id),
    buildChatPage: (roomId, messageId, saved) =>
        ChatPage(initialRoomId: roomId, initialMessageId: messageId, openSaved: saved),
    buildConversationPage: (roomId, messageId) => ChatConversationPage(roomId: roomId, focusMessageId: messageId),
  );
  late final ChatSession session = createSession();

  @visibleForTesting
  late Future<void> Function() sendTouch = _source.touch;
  late bool Function() sessionOk = () => controller.ready && controller.connection == ChatConnection.connected;
  @visibleForTesting
  late bool Function(String) isUnlisted = (id) => controller.isUnlisted(id);

  bool get tickerOn =>
      prefs.ticker &&
      session.usable &&
      !windows.screenOpen.value &&
      windows.quickWindows.value.isEmpty &&
      (windows.bigWindow.value?.minimized ?? true) &&
      !platformHost.browserTabMissing.value;

  /// Taps and typing only, never scrolls
  void touch() {
    if (platformHost.browserTabMissing.value) return;
    unawaited(sendTouch());
  }

  // Read fresh at tap time
  Future<bool> tapsOpenChat() async =>
      session.engineEnabled &&
      await prefs.store.getNativeChatRemoteEnabled() &&
      await prefs.store.getNativeChatEnabled();

  String get translateTarget => prefs.translateTo.isEmpty ? ChatTranslator.deviceLanguage() : prefs.translateTo;

  /// From the full page
  Future<void> goToTornTab() async {
    if (windows.navigatorKey?.currentState == null) return;
    final room = controller.currentRoomId;
    windows.openBigWindow();
    windows.setBigWindowRoom(room);
    await platformHost.openTornHome(keepChat: true);
  }
}

/// Field blurred before the keyboard settles
class BigWindowKeyboardProbe with WidgetsBindingObserver {
  BigWindowKeyboardProbe(this._send, {DateTime Function()? clock}) : _clock = clock ?? DateTime.now;

  BigWindowKeyboardProbe.stats(ChatStatsHost stats)
    : this((reason) => stats.reportNonFatal('Big window keyboard closed', reason, StackTrace.current));

  final void Function(String reason) _send;
  final DateTime Function() _clock;
  int conversations = 0;
  DateTime? _since;
  double _height = 0;
  double _insetBefore = 0;
  double _insetMax = 0;
  int _metrics = 0;
  final List<String> _states = [];
  bool _sent = false;
  bool _watching = false;

  static FlutterView? get _view => WidgetsBinding.instance.platformDispatcher.implicitView;

  static double get _inset => switch (_view) {
    final view? => view.viewInsets.bottom / view.devicePixelRatio,
    null => 0,
  };

  void focused() {
    if (_sent) return;
    if (!_watching) {
      _watching = true;
      WidgetsBinding.instance.addObserver(this);
    }
    final view = _view;
    _since = _clock();
    _height = view == null ? 0 : view.physicalSize.height / view.devicePixelRatio;
    _insetBefore = _insetMax = _inset;
    _metrics = 0;
    _states.clear();
  }

  void dismissed() => _since = null;

  void lost({required bool fieldGone, required bool fullscreen, bool disposed = false}) {
    final since = _since;
    _since = null;
    if (since == null || _sent || _insetBefore > 0) return;
    final ms = _clock().difference(since).inMilliseconds;
    if (ms > 1500 || disposed) return;
    _sent = true;
    _send(
      'PDA: big window field lost focus early (ms: $ms, height: ${_height.round()}, '
      'insetMax: ${_insetMax.round()}, insetAfter: ${_inset.round()}, metrics: $_metrics, '
      'lifecycle: ${_states.isEmpty ? 'none' : _states.join('>')}, fieldGone: $fieldGone, '
      'fullscreen: $fullscreen, conversations: $conversations)',
    );
  }

  @override
  void didChangeMetrics() {
    if (_since == null) return;
    _metrics++;
    _insetMax = math.max(_insetMax, _inset);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (_since != null) _states.add(state.name);
  }
}

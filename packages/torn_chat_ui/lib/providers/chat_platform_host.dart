import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:torn_chat_core/split_side.dart';

import '../models/chat_reminder.dart';
import 'chat_prefs.dart';

enum ChatAppTheme { light, dark, extraDark }

typedef ChatWebViewConfig = ({
  bool hardwareAcceleration,
  String userAgent,
  int androidScale,
  bool iosPinch,
  bool remoteDebugging,
  bool renderProcessGone,
});

abstract class ChatPlatformHost {
  const ChatPlatformHost();

  /// Player facing only, never stored or sent
  String get appName;

  String? get appIconAsset => null;

  bool get hasBrowser => false;

  bool get hasSideMenu => false;

  Set<ChatLauncher> get launchers => {
    ChatLauncher.bubble,
    if (hasBrowser) ChatLauncher.browser,
    if (hasSideMenu) ...[ChatLauncher.menuHeader, ChatLauncher.menuBar],
  };

  /// Fires when launchers change
  Listenable? get launchersChanges => null;

  /// App buttons that fill the message box
  bool get sharesToChat => false;

  /// Sign-in settings path, null if none
  String? get loginSettingsPath => null;

  /// Side menu settings path, null if none
  String? get sideMenuSettingsPath => null;

  /// Highlight words path, null if none
  String? get highlightSettingsPath => null;

  bool get engineEnabled;

  bool get engineActive;

  void startEngine();

  Future<void> stopEngine();

  Stream<Map<dynamic, dynamic>> get engineData => const Stream.empty();

  /// App icon shortcuts
  Future<void> publishShortcuts() async {}

  Stream<String?> get notificationTaps => const Stream.empty();

  Future<void> showAlertNotification({
    required int id,
    required String message,
    required String payload,
    required String toneCode,
  }) async {}

  Future<void> setPushRules(String encodedRules) async {}

  Future<void> cancelAllChatNotifications() async {}

  GlobalKey<NavigatorState> get navigatorKey;

  Future<void> openUrl(String url, {bool newTab = false, bool longTap = false, bool forceApp = false});

  Future<void> openTornHome({bool keepChat = false});

  /// Link shared from another app
  Future<void> openSharedLink(String url);

  void openAppSettings() {}

  /// Torn tab lost, chat paused
  ValueListenable<bool> get browserTabMissing;

  ValueListenable<bool> get browserTabExists;

  void watchBrowserTab() {}

  void checkBrowserTab() {}

  void syncBrowserTabFreeze() {}

  List<String> get browserTabUrls => const [];

  /// Null without a browser
  Listenable? get browserTabsChanges => null;

  ({bool enabled, List<String> words, int color})? get browserHighlight => null;

  Listenable? get browserHighlightChanges => null;

  void setBrowserHighlightWords(List<String> words) {}

  ChatWebViewConfig webViewConfigOf(BuildContext context);

  ValueListenable<Rect?>? splitDividerOf(BuildContext context) => null;

  SplitSide? get focusedSplitSide => null;

  SplitSide? splitSideOfTab(String tabUid) => null;

  ValueListenable<bool>? get inPip => null;

  bool shareOnDownload(BuildContext context) => false;

  Listenable? get browserSettingsChanges => null;

  /// Null without a browser
  bool? get webChatHidden => null;

  Future<void> setWebChatHidden(bool hidden) async {}

  /// Hide Torn's chat only in all tabs
  bool get webChatPerTab => true;

  ChatAppTheme themeOf(BuildContext context, {bool listen = true});

  ({bool tornTime, bool h12}) clockSettingOf(BuildContext context, {bool listen = true});

  Future<void> scheduleReminder(BuildContext context, ChatReminder reminder) async {}

  Future<void> cancelReminder(int id) async {}
}

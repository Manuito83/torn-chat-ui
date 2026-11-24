import 'package:material_ui/material_ui.dart';
import '../models/chat_time.dart';
import '../providers/chat_prefs.dart';
import 'chat_scope.dart';

/// Chat times as the app settings say
ChatClock chatClockOf(BuildContext context, {bool listen = true}) {
  final chat = ChatScope.read(context);
  final app = chat.platformHost.clockSettingOf(context, listen: listen);
  final tornTime = switch (chat.prefs.chatTimes) {
    ChatTimes.app => app.tornTime,
    ChatTimes.tct => true,
    ChatTimes.local => false,
  };
  return ChatClock(tornTime: tornTime, h12: app.h12);
}

/// Outside builds, TCT until the app starts
ChatClock chatAppClock() {
  final context = chatRuntime().windows.navigatorKey?.currentContext;
  return context == null ? ChatClock(tornTime: true) : chatClockOf(context, listen: false);
}

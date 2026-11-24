import 'dart:async';
import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';
import '../models/chat_models.dart';
import '../models/chat_share.dart';
import '../providers/chat_controller.dart';
import 'chat_scope.dart';
import 'chat_toast.dart';
import 'chat_widgets.dart';

Future<ChatRoom?> showChatRoomPicker(BuildContext context, ChatController chat, String title) {
  final prefs = ChatScope.read(context).prefs;
  return showModalBottomSheet<ChatRoom>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (context) => DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.6,
      maxChildSize: 0.9,
      builder: (context, scroll) => Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
            child: Text(title, style: Theme.of(context).textTheme.titleMedium),
          ),
          Expanded(
            // Rooms can still be loading
            child: ListenableBuilder(
              listenable: chat,
              builder: (context, _) {
                final targets = chat.conversations
                    .where((r) => r.canWrite && !prefs.hiddenRooms.contains(r.id))
                    .toList();
                return ListView.builder(
                  controller: scroll,
                  padding: EdgeInsets.only(bottom: MediaQuery.viewPaddingOf(context).bottom),
                  itemCount: targets.length,
                  itemBuilder: (context, index) {
                    final room = targets[index];
                    return ListTile(
                      leading: ChatRoomAvatar(room: room, size: 40),
                      title: Text(room.name, maxLines: 1, overflow: TextOverflow.ellipsis),
                      subtitle: room.isDm ? const Text('Private chat') : null,
                      onTap: () => Navigator.of(context).pop(room),
                    );
                  },
                );
              },
            ),
          ),
        ],
      ),
    ),
  );
}

/// Android share sheet into the chat
class ChatShareIn {
  ChatShareIn._();

  static const MethodChannel _channel = MethodChannel('tornpda.share');
  static const Duration expiry = Duration(minutes: 2);

  static void start() {
    if (!Platform.isAndroid) return;
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'shared') unawaited(_receive(ChatShared.from(call.arguments)));
    });
    _channel.invokeMethod('take').then((raw) => _receive(ChatShared.from(raw)), onError: (_) {});
  }

  static void offer(String roomId, ChatShared shared) {
    chatRuntime().controller.sharePending.value = (roomId: roomId, shared: shared, at: DateTime.now());
  }

  /// Picks a chat, leaves [text], never sends
  static Future<void> shareText(String text) async {
    final runtime = chatRuntime();
    final navigator = runtime.platformHost.navigatorKey.currentState;
    if (navigator == null) return;
    runtime.windows.hideQuickWindows();
    final room = await showChatRoomPicker(navigator.context, runtime.controller, 'Share to');
    if (room == null) return;
    offer(room.id, ChatShared(text: text.trim()));
    await runtime.windows.open(navigator, roomId: room.id);
  }

  /// Android copies it to a cache file
  static Future<Uint8List> readImage(String uri) async {
    final file = File('${(await getTemporaryDirectory()).path}/chat_share/shared');
    await _channel.invokeMethod<void>('readImage', {'uri': uri});
    try {
      return await file.readAsBytes();
    } finally {
      if (await file.exists()) await file.delete();
    }
  }

  static ChatShared? take(String roomId) {
    final pending = chatRuntime().controller.sharePending;
    final drop = pending.value;
    if (drop == null || drop.roomId != roomId) return null;
    pending.value = null;
    return DateTime.now().difference(drop.at) > expiry ? null : drop.shared;
  }

  static Future<void> _receive(ChatShared? shared) async {
    if (shared == null) return;
    final runtime = chatRuntime();
    final navigatorKey = runtime.platformHost.navigatorKey;
    for (var i = 0; i < 50 && navigatorKey.currentState == null; i++) {
      await Future.delayed(const Duration(milliseconds: 200));
    }
    final chat = runtime.controller;
    final session = runtime.session;
    // Rooms arrive a few seconds after launch
    for (var i = 0; i < 40 && session.compiled && chat.conversations.isEmpty; i++) {
      await Future.delayed(const Duration(milliseconds: 250));
    }
    final navigator = navigatorKey.currentState;
    if (navigator == null) return;
    if (!session.compiled || chat.conversations.isEmpty) {
      final link = shared.tornLink;
      if (link != null) {
        await runtime.platformHost.openSharedLink(link);
        return;
      }
      chatToast(
        session.compiled
            ? 'The chat is not connected yet, share it again in a moment'
            : '${runtime.platformHost.appName} can only open Torn links shared from other apps',
        seconds: 4,
      );
      return;
    }
    runtime.windows.hideQuickWindows();
    final room = await showChatRoomPicker(
      navigator.context,
      chat,
      shared.image != null ? 'Share image to' : 'Share to',
    );
    if (room == null) return;
    offer(room.id, shared);
    await runtime.windows.open(navigator, roomId: room.id);
  }
}

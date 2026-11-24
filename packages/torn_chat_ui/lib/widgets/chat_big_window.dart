import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/semantics.dart';
import 'package:provider/provider.dart';
import '../models/chat_models.dart';
import '../pages/chat_conversation_page.dart';
import '../pages/chat_page.dart';
import '../providers/chat_controller.dart';
import 'chat_inbox_view.dart';
import 'chat_quick_window.dart';
import 'chat_scope.dart';
import 'chat_widgets.dart';

class ChatBigWindowView extends StatefulWidget {
  const ChatBigWindowView({
    super.key,
    required this.chat,
    required this.roomId,
    required this.fullscreen,
    required this.onClose,
    this.onMinimize,
    this.onFullscreen,
    this.onDrag,
    this.onDragEnd,
    this.onResize,
    this.onResizeEnd,
    this.moves,
    this.onSettings,
  });

  final ChatController chat;

  /// Null shows the list
  final String? roomId;
  final bool fullscreen;
  final VoidCallback onClose;
  final VoidCallback? onMinimize;
  final VoidCallback? onFullscreen;
  final ValueChanged<Offset>? onDrag;
  final ValueChanged<Velocity>? onDragEnd;
  final ValueChanged<Offset>? onResize;
  final VoidCallback? onResizeEnd;
  final Map<CustomSemanticsAction, VoidCallback>? moves;
  final VoidCallback? onSettings;

  @override
  State<ChatBigWindowView> createState() => _ChatBigWindowViewState();
}

/// Tap closes the keyboard, iOS drag too
class ChatListKeyboardDismiss extends StatelessWidget {
  const ChatListKeyboardDismiss({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    void dismiss() {
      final scope = FocusScope.of(context);
      if (!scope.hasFocus || scope.hasPrimaryFocus) return;
      ChatScope.read(context).keyboardProbe.dismissed();
      FocusManager.instance.primaryFocus?.unfocus();
    }

    return NotificationListener<ScrollUpdateNotification>(
      onNotification: (update) {
        if (update.dragDetails != null && Theme.of(context).platform == TargetPlatform.iOS) dismiss();
        return false;
      },
      child: GestureDetector(onTap: dismiss, child: child),
    );
  }
}

class _ChatBigWindowViewState extends State<ChatBigWindowView> {
  late final ChatRuntime _runtime;
  EditableTextState? _field;
  FocusScopeNode? _scope;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _scope = FocusScope.of(context);
  }

  void _watchField() {
    final node = FocusManager.instance.primaryFocus;
    final field = node?.context?.findAncestorStateOfType<EditableTextState>();
    final inside = field != null && node!.ancestors.contains(_scope);
    final now = inside ? field : null;
    if (now == _field) return;
    final old = _field;
    _field = now;
    if (old != null) _runtime.keyboardProbe.lost(fieldGone: !old.mounted, fullscreen: widget.fullscreen);
    if (now != null) _runtime.keyboardProbe.focused();
  }

  @override
  void initState() {
    super.initState();
    _runtime = ChatScope.read(context);
    if (widget.roomId != null) _runtime.keyboardProbe.conversations++;
    if (defaultTargetPlatform == TargetPlatform.android) FocusManager.instance.addListener(_watchField);
    if (widget.roomId == null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) widget.chat.attach();
      });
    }
  }

  @override
  void didUpdateWidget(ChatBigWindowView old) {
    super.didUpdateWidget(old);
    if (old.roomId == widget.roomId) return;
    if (widget.roomId != null) _runtime.keyboardProbe.conversations++;
    _release(old.roomId);
    if (widget.roomId == null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) widget.chat.attach();
      });
    } else if (old.roomId == null) {
      widget.chat.detach();
    }
  }

  @override
  void dispose() {
    if (defaultTargetPlatform == TargetPlatform.android) FocusManager.instance.removeListener(_watchField);
    if (_field != null) {
      _runtime.keyboardProbe.lost(fieldGone: true, disposed: true, fullscreen: widget.fullscreen);
    }
    _release(widget.roomId);
    if (widget.roomId == null) widget.chat.detach();
    super.dispose();
  }

  // A small window may hold the room
  void _release(String? roomId) {
    if (roomId == null) return;
    final chat = widget.chat;
    final windows = _runtime.windows;
    Future.microtask(() {
      if (!windows.quickWindows.value.contains(roomId)) chat.closeConversation(roomId);
    });
  }

  void _pick(ChatUser user) {
    widget.chat.addDraftDm(user);
    _runtime.windows.setBigWindowRoom(ChatRoom.dmId(user.id));
  }

  List<PopupMenuItem<VoidCallback>> _moreItems() {
    final chat = widget.chat;
    if (widget.roomId != null || !chat.available) return const [];
    return [
      PopupMenuItem(value: () => ChatInboxButtons.pickFriend(context, chat, _pick), child: const Text('Friends')),
      if (chat.ready)
        PopupMenuItem(
          value: () => ChatInboxButtons.pickNewChat(context, chat, _pick),
          child: const Text('New private chat'),
        ),
    ];
  }

  Widget _listFrame(BuildContext context, PreferredSizeWidget? tabBar, Widget body) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Column(
      children: [
        if (tabBar != null)
          Theme(
            data: theme.copyWith(
              tabBarTheme: theme.tabBarTheme.copyWith(
                labelColor: scheme.onSurface,
                unselectedLabelColor: scheme.onSurfaceVariant,
                indicatorColor: theme.tabBarTheme.indicatorColor ?? scheme.primary,
              ),
            ),
            child: tabBar,
          ),
        Expanded(child: body),
      ],
    );
  }

  Widget _header(BuildContext context) {
    final style = Theme.of(context).textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700);
    return ListenableBuilder(
      listenable: widget.chat,
      builder: (context, _) => Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text('Chat', style: style),
                DefaultTextStyle.merge(
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  child: ChatConnectionLine(state: widget.chat.connection),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final roomId = widget.roomId;
    final windows = _runtime.windows;
    return ChatWindowBox(
      header: _header(context),
      onDismiss: windows.bigWindowBack,
      moves: widget.moves,
      onClose: widget.onClose,
      onSettings: widget.onSettings,
      onMinimize: widget.onMinimize,
      onFullscreen: widget.onFullscreen,
      fullscreen: widget.fullscreen,
      onExpand: windows.expandBigWindow,
      moreItems: _moreItems,
      onDrag: widget.onDrag,
      onDragEnd: widget.onDragEnd,
      onResize: widget.onResize,
      onResizeEnd: widget.onResizeEnd,
      child: ChangeNotifierProvider<ChatController>.value(
        value: widget.chat,
        child: roomId == null
            ? ChatInboxView(
                chat: widget.chat,
                onOpen: windows.setBigWindowRoom,
                onSaved: () => windows.expandBigWindow(saved: true),
                frame: _listFrame,
              )
            : ChatConversationPage(
                key: ValueKey(roomId),
                roomId: roomId,
                embedded: true,
                onBack: () => windows.setBigWindowRoom(null),
                onOpenRoom: windows.setBigWindowRoom,
                onGone: () => windows.setBigWindowRoom(null),
                onPopOut: windows.popOutBigWindow,
                narrowBelow: 280,
              ),
      ),
    );
  }
}

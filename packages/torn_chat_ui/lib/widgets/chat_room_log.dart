import 'package:material_ui/material_ui.dart';

import '../models/chat_models.dart';
import '../models/chat_room_line.dart';
import '../providers/chat_controller.dart';
import 'chat_player_room_widgets.dart';
import 'chat_link_widgets.dart';
import 'chat_scope.dart';
import 'chat_widgets.dart';

/// Room line, names open the player card
class ChatRoomLineText extends StatelessWidget {
  const ChatRoomLineText({
    super.key,
    required this.message,
    this.time,
    this.tappable = true,
    this.textAlign,
    this.style,
  });

  final ChatMessage message;
  final String? time;
  final bool tappable;
  final TextAlign? textAlign;
  final TextStyle? style;

  @override
  Widget build(BuildContext context) {
    final nameStyle = style?.copyWith(fontWeight: FontWeight.w600);
    return Text.rich(
      TextSpan(
        children: [
          for (final (text, user) in chatRoomLineParts(message))
            if (user == null || user.id <= 0)
              TextSpan(text: text)
            else
              WidgetSpan(
                alignment: PlaceholderAlignment.baseline,
                baseline: TextBaseline.alphabetic,
                child: GestureDetector(
                  onTap: tappable ? () => showChatPlayerActions(context, user, roomId: message.roomId) : null,
                  child: Text(text, style: nameStyle, textScaler: TextScaler.noScaling),
                ),
              ),
          if (time != null)
            TextSpan(
              text: '  $time',
            ),
        ],
      ),
      textAlign: textAlign,
      style: style,
    );
  }
}

Future<void> showChatRoomLog(BuildContext context, ChatRoom room) => showModalBottomSheet<void>(
  context: context,
  isScrollControlled: true,
  useSafeArea: true,
  showDragHandle: true,
  builder: (_) => _RoomLogSheet(room: room, chat: ChatScope.read(context).controller),
);

class _RoomLogSheet extends StatefulWidget {
  const _RoomLogSheet({required this.room, required this.chat});

  final ChatRoom room;
  final ChatController chat;

  @override
  State<_RoomLogSheet> createState() => _RoomLogSheetState();
}

class _RoomLogSheetState extends State<_RoomLogSheet> {
  static const _pages = 4;
  static const _enough = 15;

  bool _loading = false;
  bool _failed = false;

  String get _roomId => widget.room.id;

  ChatMessage? get _oldest => widget.chat.messagesFor(_roomId).where((m) => !m.isLocal).firstOrNull;

  List<ChatMessage> get _lines =>
      widget.chat.messagesFor(_roomId).where((m) => m.isSystem && !m.isLocal).toList().reversed.toList();

  @override
  void initState() {
    super.initState();
    if (_lines.length < _enough) WidgetsBinding.instance.addPostFrameCallback((_) => _loadOlder());
  }

  // Pages may have messages only
  Future<void> _loadOlder() async {
    if (_loading || !mounted) return;
    setState(() {
      _loading = true;
      _failed = false;
    });
    final goal = _lines.length + _enough;
    var arrived = true;
    for (var page = 0; page < _pages && arrived && mounted && _lines.length < goal; page++) {
      if (!widget.chat.hasOlder(_roomId)) break;
      arrived = await widget.chat.waitForOlder(_roomId);
    }
    if (!mounted) return;
    setState(() {
      _loading = false;
      _failed = !arrived;
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final soft = theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant);
    final clock = chatClockOf(context);
    return DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.7,
      maxChildSize: 0.95,
      builder: (context, scroll) => ListenableBuilder(
        listenable: widget.chat,
        builder: (context, _) {
          final lines = _lines;
          final older = widget.chat.hasOlder(_roomId);
          final oldest = _oldest;
          return ListView.builder(
            controller: scroll,
            padding: const EdgeInsets.only(bottom: 24),
            itemCount: lines.length + 2,
            itemBuilder: (context, i) {
              if (i == 0) {
                return ListTile(
                  leading: ChatRoomAvatar(room: widget.room, size: 40),
                  title: const Text('Room log'),
                  subtitle: Text('${widget.room.name} - ${clock.tornTime ? 'TCT' : 'Local time'}'),
                );
              }
              if (i <= lines.length) {
                final line = lines[i - 1];
                return Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      ChatRoomLineText(message: line, style: theme.textTheme.bodyMedium),
                      Text(clock.stamp(line.createdAt), style: soft),
                    ],
                  ),
                );
              }
              return Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
                child: Column(
                  children: [
                    if (lines.isEmpty && !_loading) Text('Nothing in the log yet', style: theme.textTheme.bodyMedium),
                    if (_failed) Text('Could not load older lines', style: soft),
                    if (oldest != null)
                      Text(
                        older
                            ? 'Loaded back to ${clock.stamp(oldest.createdAt)}'
                            : 'Torn has nothing before ${clock.stamp(oldest.createdAt)}',
                        style: soft,
                      ),
                    if (_loading)
                      const Padding(padding: EdgeInsets.all(12), child: ChatRoomSpinner())
                    else if (older)
                      TextButton(onPressed: _loadOlder, child: const Text('Load older')),
                  ],
                ),
              );
            },
          );
        },
      ),
    );
  }
}

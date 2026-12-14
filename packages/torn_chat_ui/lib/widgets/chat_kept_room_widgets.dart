import 'package:material_ui/material_ui.dart';

import '../models/chat_kept_room.dart';
import '../models/chat_models.dart';
import '../models/chat_short_text.dart';
import '../providers/chat_player_rooms.dart';
import 'chat_scope.dart';
import 'chat_widgets.dart';

class _DeletedRoomAvatar extends StatelessWidget {
  const _DeletedRoomAvatar(this.kept, {required this.size});

  final ChatKeptRoom kept;
  final double size;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return SizedBox.square(
      dimension: size,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          Opacity(
            opacity: 0.55,
            child: ChatRoomAvatar(room: kept.room, size: size),
          ),
          Positioned(
            right: -3,
            bottom: -3,
            child: Container(
              padding: const EdgeInsets.all(3),
              decoration: BoxDecoration(
                color: Colors.red.shade700,
                shape: BoxShape.circle,
                border: Border.all(color: scheme.surface, width: 1.5),
              ),
              child: const Icon(Icons.delete_rounded, size: 12, color: Colors.white),
            ),
          ),
        ],
      ),
    );
  }
}

/// Deleted room in the chat list
class ChatDeletedRoomTile extends StatelessWidget {
  const ChatDeletedRoomTile({super.key, required this.kept});

  final ChatKeptRoom kept;

  @override
  Widget build(BuildContext context) {
    final clock = chatClockOf(context);
    final chat = ChatScope.of(context).controller;
    final last = kept.messages.where((m) => !m.isSystem && !chat.isHidden(m.sender)).lastOrNull;
    return ListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: 16),
      leading: _DeletedRoomAvatar(kept, size: 48),
      title: Text(kept.room.name, maxLines: 1, overflow: TextOverflow.ellipsis),
      subtitle: Text(
        last == null
            ? 'Deleted'
            : 'Deleted - ${last.sender.name}: ${chatShortText(last.content, last.createdAt, clock: clock.clock)}',
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
      onTap: () => _showDeletedRoom(context, kept),
    );
  }
}

Future<void> _showDeletedRoom(BuildContext context, ChatKeptRoom kept) => showModalBottomSheet<void>(
  context: context,
  isScrollControlled: true,
  useSafeArea: true,
  showDragHandle: true,
  builder: (_) => _DeletedRoomSheet(kept: kept, rooms: ChatScope.read(context).playerRooms),
);

class _DeletedRoomSheet extends StatelessWidget {
  const _DeletedRoomSheet({required this.kept, required this.rooms});

  final ChatKeptRoom kept;
  final ChatPlayerRooms rooms;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final clock = chatClockOf(context);
    final chat = ChatScope.of(context).controller;
    final messages = kept.messages.where((m) => !chat.isHidden(m.sender)).toList();
    return SizedBox(
      height: MediaQuery.sizeOf(context).height * 0.9,
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
            child: Row(
              children: [
                _DeletedRoomAvatar(kept, size: 44),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(kept.room.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: theme.textTheme.titleLarge),
                      Text(
                        'This room was deleted. Its last messages are saved on this phone',
                        style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                FilledButton.tonal(
                  onPressed: () {
                    Navigator.pop(context);
                    rooms.removeDeleted(kept.room.id);
                  },
                  child: const Text('Remove'),
                ),
              ],
            ),
          ),
          const Divider(height: 1),
          Expanded(
            child: ListView.builder(
              reverse: true,
              padding: const EdgeInsets.symmetric(vertical: 8),
              itemCount: messages.length,
              itemBuilder: (context, index) {
                final i = messages.length - 1 - index;
                final m = messages[i];
                final older = i > 0 ? messages[i - 1] : null;
                final newer = i < messages.length - 1 ? messages[i + 1] : null;
                final newDay = older == null || !clock.sameDay(older.createdAt, m.createdAt);
                return Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (newDay) ChatDaySeparator(day: m.createdAt),
                    ChatMessageBubble(
                      message: m,
                      isMine: m.sender.id == chat.myUserId,
                      isFirstInGroup: !chatSameGroup(clock, older, m),
                      isLastInGroup: !chatSameGroup(clock, m, newer),
                    ),
                  ],
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

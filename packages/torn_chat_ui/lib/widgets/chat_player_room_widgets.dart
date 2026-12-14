import 'package:material_ui/material_ui.dart';

import '../models/chat_kept_room.dart';
import '../models/chat_models.dart';
import '../models/chat_rooms.dart';
import '../providers/chat_player_rooms.dart';
import 'chat_kept_room_widgets.dart';
import 'chat_room_form_sheet.dart';
import 'chat_room_invite.dart';
import 'chat_room_log.dart';
import 'chat_room_members_sheet.dart';
import 'chat_scope.dart';
import 'chat_toast.dart';
import 'chat_widgets.dart';

/// Invitations and rooms gone
class ChatRoomNotices extends StatelessWidget {
  const ChatRoomNotices({super.key, required this.rooms, this.showDeleted = true});

  final ChatPlayerRooms rooms;
  final bool showDeleted;

  Future<void> _run(ChatRoom room, Future<ChatRoomError?> call, [String? done]) async {
    final error = await call;
    if (error != null) return chatToast(error.textFor(room.name), seconds: 4);
    if (done != null) chatToast(done);
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: rooms,
      builder: (context, _) {
        final invites = rooms.invites;
        final removals = rooms.removals;
        final deleted = showDeleted ? rooms.deleted : const <ChatKeptRoom>[];
        if (invites.isEmpty && removals.isEmpty && deleted.isEmpty) return const SizedBox.shrink();
        final theme = Theme.of(context);
        final soft = theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant);
        Widget card(List<Widget> children) => Container(
          margin: const EdgeInsets.fromLTRB(12, 6, 12, 0),
          padding: const EdgeInsets.fromLTRB(12, 10, 8, 6),
          decoration: BoxDecoration(
            color: theme.colorScheme.surfaceContainerHigh,
            borderRadius: BorderRadius.circular(14),
          ),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: children),
        );
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (invites.isNotEmpty)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 10, 16, 0),
                child: Text('Room invitations (${invites.length})', style: theme.textTheme.labelLarge),
              ),
            for (final invite in invites)
              card([
                Row(
                  children: [
                    ChatRoomAvatar(room: invite.room, size: 40),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(invite.room.name, style: theme.textTheme.titleSmall),
                          if (invite.invitedBy case final host?) Text('Invited by ${host.name}', style: soft),
                          if (invite.room.description case final about? when about.isNotEmpty) Text(about, style: soft),
                          if (invite.room.access case final access?) Text(chatRoomAccessLabel(access), style: soft),
                        ],
                      ),
                    ),
                  ],
                ),
                Row(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: rooms.isBusy(invite.room.id)
                      ? const [Padding(padding: EdgeInsets.all(12), child: ChatRoomSpinner())]
                      : [
                          TextButton(
                            onPressed: () => _run(invite.room, rooms.decline(invite.room.id)),
                            child: const Text('Decline'),
                          ),
                          const SizedBox(width: 4),
                          FilledButton.tonal(
                            onPressed: () =>
                                _run(invite.room, rooms.join(invite.room.id), 'Joined ${invite.room.name}'),
                            child: const Text('Accept'),
                          ),
                        ],
                ),
              ]),
            for (final kept in deleted) ChatDeletedRoomTile(key: ValueKey(kept.room.id), kept: kept),
            for (final removal in removals)
              card([
                Row(
                  children: [
                    Icon(Icons.info_outline_rounded, color: theme.colorScheme.onSurfaceVariant),
                    const SizedBox(width: 12),
                    Expanded(child: Text(chatRoomRemovalText(removal), style: theme.textTheme.bodyMedium)),
                    TextButton(
                      onPressed: rooms.isBusy(removal.room.id)
                          ? null
                          : () => _run(removal.room, rooms.dismiss(removal.room.id)),
                      child: const Text('OK'),
                    ),
                  ],
                ),
              ]),
          ],
        );
      },
    );
  }
}

class ChatRoomSpinner extends StatelessWidget {
  const ChatRoomSpinner({super.key, this.size = 20});

  final double size;

  @override
  Widget build(BuildContext context) =>
      SizedBox(width: size, height: size, child: const CircularProgressIndicator(strokeWidth: 2.5));
}

/// Shown while Torn works on the room
class ChatRoomBusyMark extends StatelessWidget {
  const ChatRoomBusyMark({super.key, required this.roomId});

  final String roomId;

  @override
  Widget build(BuildContext context) {
    final rooms = ChatScope.of(context).playerRooms;
    return ListenableBuilder(
      listenable: rooms,
      builder: (context, _) => rooms.isBusy(roomId)
          ? const Padding(
              padding: EdgeInsets.symmetric(horizontal: 10),
              child: Center(child: ChatRoomSpinner()),
            )
          : const SizedBox.shrink(),
    );
  }
}

/// [onGone] once the room is left or deleted
List<PopupMenuEntry<VoidCallback>> chatPlayerRoomMenu(BuildContext context, ChatRoom room, VoidCallback onGone) {
  final rooms = ChatScope.read(context).playerRooms;
  if (room.type != ChatRoomType.custom || !rooms.enabled) return const [];
  final free = !rooms.isBusy(room.id);
  PopupMenuItem<VoidCallback> item(String label, VoidCallback action) =>
      PopupMenuItem(enabled: free, value: action, child: Text(label));
  Future<void> thenGone(Future<bool> done) async {
    if (await done && context.mounted) onGone();
  }

  return [
    item('Room info', () => showChatRoomInfo(context, room)),
    if (room.can.contains('view_members')) item('Members', () => showChatRoomMembers(context, room)),
    item('Room log', () => showChatRoomLog(context, room)),
    if (room.can.contains('edit')) item('Room settings', () => showChatRoomForm(context, room: room)),
    if (room.can.contains('invite')) item('Invite player', () => showChatRoomInvite(context, room)),
    if (room.can.contains('leave')) item('Leave room', () => thenGone(leaveChatRoom(context, room))),
    if (room.can.contains('delete')) item('Delete room', () => thenGone(deleteChatRoom(context, room))),
  ];
}

Future<void> showChatRoomInfo(BuildContext context, ChatRoom room) => showModalBottomSheet<void>(
  context: context,
  isScrollControlled: true,
  useSafeArea: true,
  showDragHandle: true,
  builder: (_) => _RoomInfoSheet(room: room, rooms: ChatScope.read(context).playerRooms),
);

class _RoomInfoSheet extends StatefulWidget {
  const _RoomInfoSheet({required this.room, required this.rooms});

  final ChatRoom room;
  final ChatPlayerRooms rooms;

  @override
  State<_RoomInfoSheet> createState() => _RoomInfoSheetState();
}

class _RoomInfoSheetState extends State<_RoomInfoSheet> {
  late final Future<int?>? _counted = widget.room.memberCount != null
      ? null
      : widget.rooms.members(widget.room.id).then((r) => r.value?.total);

  @override
  Widget build(BuildContext context) {
    final room = widget.room;
    final theme = Theme.of(context);
    final soft = theme.textTheme.bodyMedium?.copyWith(color: theme.colorScheme.onSurfaceVariant);
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              ChatRoomAvatar(room: room, size: 48),
              const SizedBox(width: 14),
              Expanded(child: Text(room.name, style: theme.textTheme.titleLarge)),
            ],
          ),
          const SizedBox(height: 14),
          if (room.description case final about? when about.isNotEmpty) ...[
            Text(about, style: theme.textTheme.bodyLarge),
            const SizedBox(height: 10),
          ],
          if (room.access case final access?)
            Text('${chatRoomAccessLabel(access)} - ${chatRoomAccessHint(access)}', style: soft),
          const SizedBox(height: 6),
          if (room.memberCount case final count?)
            Text(chatRoomMembersLabel(count), style: soft)
          else
            FutureBuilder(
              future: _counted,
              builder: (context, snapshot) {
                if (snapshot.connectionState != ConnectionState.done) {
                  return const Align(alignment: Alignment.centerLeft, child: ChatRoomSpinner(size: 16));
                }
                final count = snapshot.data;
                return count == null ? const SizedBox.shrink() : Text(chatRoomMembersLabel(count), style: soft);
              },
            ),
        ],
      ),
    );
  }
}

Future<bool> confirmInChatRoom(BuildContext context, String title, String text, String yes, String no) async =>
    await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(title),
        content: Text(text),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: Text(no)),
          FilledButton(onPressed: () => Navigator.pop(context, true), child: Text(yes)),
        ],
      ),
    ) ??
    false;

/// True once out of the room
Future<bool> leaveChatRoom(BuildContext context, ChatRoom room) async {
  final rooms = ChatScope.read(context).playerRooms;
  const title = 'Leave room';
  final sure = await confirmInChatRoom(
    context,
    title,
    'Leave ${room.name}? You will need to join or be invited again',
    'Leave',
    'Cancel',
  );
  if (!sure) return false;
  var error = await rooms.leave(room.id);
  if (error != null && error.needsConfirm) {
    final deletes = error.confirm == 'remove_members';
    if (!context.mounted) return false;
    final again = await confirmInChatRoom(
      context,
      title,
      error.textFor(room.name),
      deletes ? 'Delete room' : 'Yes',
      deletes ? 'Cancel' : 'No',
    );
    if (!again) return false;
    error = await rooms.leave(room.id, confirm: error.confirm);
  }
  if (error != null) {
    chatToast(error.textFor(room.name), seconds: 4);
    return false;
  }
  chatToast('You left ${room.name}');
  return true;
}

/// True once Torn deleted it
Future<bool> deleteChatRoom(BuildContext context, ChatRoom room) async {
  final rooms = ChatScope.read(context).playerRooms;
  final sure = await confirmInChatRoom(
    context,
    'Delete room',
    'Delete ${room.name}?\nIt is removed for everyone, pending invitations included',
    'Delete room',
    'Cancel',
  );
  if (!sure) return false;
  final error = await rooms.delete(room.id);
  if (error != null) {
    chatToast(error.textFor(room.name), seconds: 4);
    return false;
  }
  chatToast('${room.name} deleted');
  return true;
}

import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../models/chat_models.dart';
import '../models/chat_room_form.dart';
import '../models/chat_rooms.dart';
import '../providers/chat_player_rooms.dart';
import 'chat_player_room_widgets.dart';
import 'chat_room_form_sheet.dart';
import 'chat_scope.dart';
import 'chat_toast.dart';
import 'chat_widgets.dart';

Future<void> showChatRoomBrowser(BuildContext context, ValueChanged<String> onOpen) async {
  final rooms = ChatScope.read(context).playerRooms;
  unawaited(rooms.browse());
  unawaited(rooms.loadLimits());
  final roomId = await showModalBottomSheet<String>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    builder: (_) => _RoomBrowserSheet(rooms: rooms),
  );
  if (roomId != null) onOpen(roomId);
}

class _RoomBrowserSheet extends StatefulWidget {
  const _RoomBrowserSheet({required this.rooms});

  final ChatPlayerRooms rooms;

  @override
  State<_RoomBrowserSheet> createState() => _RoomBrowserSheetState();
}

class _RoomBrowserSheetState extends State<_RoomBrowserSheet> {
  Timer? _debounce;

  @override
  void dispose() {
    _debounce?.cancel();
    super.dispose();
  }

  void _onChanged(String text) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 400), () => widget.rooms.browse(text));
  }

  Future<void> _join(ChatRoom room) async {
    final error = await widget.rooms.join(room.id);
    chatToast(error?.textFor(room.name) ?? 'Joined ${room.name}', seconds: error == null ? 2 : 4);
  }

  Future<void> _create() async {
    final roomId = await showChatRoomForm(context);
    if (roomId != null && mounted) Navigator.pop(context, roomId);
  }

  Widget _createRow(BuildContext context) {
    final rooms = widget.rooms;
    final limits = rooms.limits;
    final theme = Theme.of(context);
    final block = limits == null ? null : chatRoomCreateBlock(limits);
    if (block != null) {
      return Padding(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
        child: Text(block, style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
      );
    }
    return ListTile(
      leading: CircleAvatar(
        radius: 20,
        backgroundColor: theme.colorScheme.primaryContainer,
        foregroundColor: theme.colorScheme.onPrimaryContainer,
        child: const Icon(Icons.add_rounded),
      ),
      title: const Text('Create room'),
      subtitle: Text(
        limits != null
            ? 'Your own chat room, invite others to join'
            : rooms.limitsFailed
            ? 'Torn did not answer, tap to try again'
            : 'Checking with Torn',
      ),
      onTap: limits != null ? _create : rooms.limitsFailed ? rooms.loadLimits : null,
    );
  }

  Widget _row(BuildContext context, ChatRoom room, {bool pinned = false}) {
    final rooms = widget.rooms;
    final theme = Theme.of(context);
    final joined = rooms.isJoined(room.id);
    final about = room.description ?? '';
    return ListTile(
      leading: ChatRoomAvatar(room: room, size: 40),
      title: Row(
        children: [
          Flexible(child: Text(room.name, maxLines: 1, overflow: TextOverflow.ellipsis)),
          if (pinned) ...[
            const SizedBox(width: 6),
            Icon(Icons.star_rounded, size: 16, color: theme.colorScheme.tertiary),
          ],
        ],
      ),
      subtitle: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (about.isNotEmpty) Text(about, maxLines: 2, overflow: TextOverflow.ellipsis),
          if (room.memberCount case final count?) Text(chatRoomMembersLabel(count)),
        ],
      ),
      isThreeLine: about.isNotEmpty,
      trailing: rooms.isBusy(room.id)
          ? const ChatRoomSpinner(size: 24)
          : joined
          ? Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.check_rounded, size: 18, color: theme.colorScheme.primary),
                const SizedBox(width: 4),
                Text('Joined', style: theme.textTheme.labelLarge?.copyWith(color: theme.colorScheme.primary)),
              ],
            )
          : FilledButton.tonal(onPressed: () => _join(room), child: const Text('Join')),
      onTap: joined && rooms.isListed(room.id) ? () => Navigator.pop(context, room.id) : null,
    );
  }

  @override
  Widget build(BuildContext context) {
    final rooms = widget.rooms;
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SizedBox(
        height: MediaQuery.sizeOf(context).height * 0.8,
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
              child: TextField(
                textInputAction: TextInputAction.search,
                onChanged: _onChanged,
                onSubmitted: rooms.browse,
                decoration: InputDecoration(
                  hintText: 'Search chat rooms',
                  prefixIcon: const Icon(Icons.search_rounded),
                  filled: true,
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(24), borderSide: BorderSide.none),
                ),
              ),
            ),
            Expanded(
              child: ListenableBuilder(
                listenable: rooms,
                builder: (context, _) {
                  final pinned = rooms.featured;
                  final found = rooms.found;
                  final error = rooms.browseError;
                  final empty = found.isEmpty && pinned.isEmpty;
                  final retry = FilledButton.tonal(
                    onPressed: empty ? () => rooms.browse(rooms.search) : rooms.browseMore,
                    child: const Text('Try again'),
                  );
                  final Widget? state = !empty
                      ? null
                      : rooms.browsing
                      ? const ChatStateMessage(icon: Icons.groups_rounded, busy: true, title: 'Loading chat rooms')
                      : error != null
                      ? ChatStateMessage(
                          icon: Icons.cloud_off_rounded,
                          title: 'Could not load chat rooms',
                          subtitle: error.message,
                          action: retry,
                        )
                      : ChatStateMessage(
                          icon: Icons.search_off_rounded,
                          title: 'No rooms found',
                          subtitle: rooms.search.isEmpty ? null : 'Try another name',
                        );
                  final head = rooms.search.isEmpty ? 1 : 0;
                  if (state != null) {
                    return Column(
                      children: [
                        if (head > 0) _createRow(context),
                        Expanded(child: state),
                      ],
                    );
                  }
                  final tail = rooms.hasMore || rooms.browsing || error != null;
                  final listed = [...pinned, ...found];
                  return ListView.builder(
                    padding: EdgeInsets.only(bottom: MediaQuery.paddingOf(context).bottom + 16),
                    itemCount: head + listed.length + (tail ? 1 : 0),
                    itemBuilder: (context, index) {
                      if (index < head) return _createRow(context);
                      final at = index - head;
                      if (at < listed.length) return _row(context, listed[at], pinned: at < pinned.length);
                      if (error != null) {
                        return Padding(
                          padding: const EdgeInsets.all(16),
                          child: Column(children: [Text(error.message), const SizedBox(height: 8), retry]),
                        );
                      }
                      if (!rooms.browsing) WidgetsBinding.instance.addPostFrameCallback((_) => rooms.browseMore());
                      return const Padding(
                        padding: EdgeInsets.all(20),
                        child: Center(child: ChatRoomSpinner()),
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
}

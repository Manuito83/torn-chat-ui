import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../models/chat_models.dart';
import '../providers/chat_player_rooms.dart';
import '../providers/chat_room_members.dart';
import 'chat_link_widgets.dart';
import 'chat_player_room_widgets.dart';
import 'chat_scope.dart';
import 'chat_toast.dart';
import 'chat_widgets.dart';

Future<void> showChatRoomMembers(BuildContext context, ChatRoom room) => showModalBottomSheet<void>(
  context: context,
  isScrollControlled: true,
  useSafeArea: true,
  showDragHandle: true,
  builder: (_) => _RoomMembersSheet(room: room, rooms: ChatScope.read(context).playerRooms),
);

class _RoomMembersSheet extends StatefulWidget {
  const _RoomMembersSheet({required this.room, required this.rooms});

  final ChatRoom room;
  final ChatPlayerRooms rooms;

  @override
  State<_RoomMembersSheet> createState() => _RoomMembersSheetState();
}

class _RoomMembersSheetState extends State<_RoomMembersSheet> {
  late final ChatRoomMembers _list = ChatRoomMembers(widget.rooms, widget.room.id);

  @override
  void dispose() {
    _list.dispose();
    super.dispose();
  }

  void _tell(ChatRoomError? error, [String? done]) {
    if (error != null) return chatToast(error.textFor(widget.room.name), seconds: 4);
    if (done != null) chatToast(done);
  }

  Future<void> _remove(ChatRoomMember member) async {
    final name = member.user.name;
    if (!member.invited) {
      final text = 'Are you sure you want to remove $name from this room?';
      if (!await confirmInChatRoom(context, 'Remove member', text, 'Remove', 'Cancel')) return;
    }
    _tell(await _list.remove(member), member.invited ? 'Invitation for $name cancelled' : '$name removed');
  }

  Future<void> _demote(ChatRoomMember member) async {
    final name = member.user.name;
    const title = 'Demote operator';
    final text = 'Are you sure you want to remove operator status from $name?';
    if (!await confirmInChatRoom(context, title, text, 'Demote', 'Cancel')) return;
    var error = await _list.demote(member);
    if (error != null && error.needsConfirm) {
      if (!mounted) return;
      if (!await confirmInChatRoom(context, title, error.textFor(widget.room.name), 'Yes', 'No')) return;
      error = await _list.demote(member, confirm: error.confirm);
    }
    _tell(error, '$name demoted');
  }

  Widget _actions(ChatRoomMember member) {
    if (_list.isBusy(member.user.id)) return const ChatRoomSpinner(size: 24);
    final actions = widget.rooms.actionsOn(widget.room.id, member);
    if (actions.isEmpty) return const SizedBox.shrink();
    return PopupMenuButton<ChatMemberAction>(
      tooltip: 'Manage ${member.user.name}',
      onSelected: (action) async => switch (action) {
        ChatMemberAction.promote => _tell(await _list.promote(member), '${member.user.name} promoted to operator'),
        ChatMemberAction.demote => await _demote(member),
        ChatMemberAction.remove => await _remove(member),
      },
      itemBuilder: (_) => [
        for (final action in actions)
          PopupMenuItem(
            value: action,
            child: Text(switch (action) {
              ChatMemberAction.promote => 'Promote',
              ChatMemberAction.demote => 'Demote',
              ChatMemberAction.remove => member.invited ? 'Cancel invitation' : 'Remove',
            }),
          ),
      ],
    );
  }

  Widget _row(BuildContext context, ChatRoomMember member) {
    final scheme = Theme.of(context).colorScheme;
    final joined = member.joinedAt;
    final inviter = _list.inviterOf(member);
    final line = member.invited
        ? (inviter == null ? 'Invited' : 'Invited by $inviter')
        : joined == null
        ? null
        : 'Joined ${DateFormat.yMMMd().format(chatClockOf(context).wallClock(joined))}';
    final owner = member.role == ChatRoomRole.owner;
    return ListTile(
      key: ValueKey(member.user.id),
      leading: Opacity(
        opacity: member.invited ? 0.5 : 1,
        child: ChatAvatar(user: member.user, size: 40),
      ),
      title: Row(
        children: [
          Flexible(child: Text(member.user.name, maxLines: 1, overflow: TextOverflow.ellipsis)),
          if (member.role != ChatRoomRole.member) ...[
            const SizedBox(width: 8),
            Badge(
              label: Text(owner ? 'Owner' : 'Operator'),
              backgroundColor: owner ? scheme.tertiaryContainer : scheme.secondaryContainer,
              textColor: owner ? scheme.onTertiaryContainer : scheme.onSecondaryContainer,
            ),
          ],
        ],
      ),
      subtitle: line == null ? null : Text(line),
      trailing: _actions(member),
      onTap: () => showChatPlayerActions(context, member.user),
    );
  }

  Widget _members(BuildContext context) {
    final members = _list.members;
    final error = _list.error;
    if (members.isEmpty) {
      if (_list.loading) {
        return const ChatStateMessage(icon: Icons.groups_rounded, busy: true, title: 'Loading members');
      }
      return ChatStateMessage(
        icon: error == null ? Icons.groups_rounded : Icons.cloud_off_rounded,
        title: error == null ? 'No members to show' : 'Could not load the members',
        subtitle: error?.textFor(widget.room.name),
        action: FilledButton.tonal(onPressed: _list.reload, child: const Text('Try again')),
      );
    }
    return ListView.builder(
      padding: EdgeInsets.only(bottom: MediaQuery.paddingOf(context).bottom + 16),
      itemCount: members.length + (_list.hasMore || error != null ? 1 : 0),
      itemBuilder: (context, index) {
        if (index < members.length) return _row(context, members[index]);
        if (error != null) {
          return Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              children: [
                Text(error.textFor(widget.room.name)),
                const SizedBox(height: 8),
                FilledButton.tonal(onPressed: _list.loadMore, child: const Text('Try again')),
              ],
            ),
          );
        }
        if (!_list.loading) WidgetsBinding.instance.addPostFrameCallback((_) => _list.loadMore());
        return const Padding(
          padding: EdgeInsets.all(20),
          child: Center(child: ChatRoomSpinner()),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: MediaQuery.sizeOf(context).height * 0.8,
      child: ListenableBuilder(
        listenable: Listenable.merge([_list, widget.rooms]),
        builder: (context, _) => Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 8, 4),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      _list.total == null ? 'Members' : 'Members (${_list.total})',
                      style: Theme.of(context).textTheme.titleLarge,
                    ),
                  ),
                  IconButton(
                    tooltip: _list.outdated ? 'Members changed, reload' : 'Reload',
                    onPressed: _list.loading ? null : () async => _tell(await _list.reload()),
                    icon: Badge(isLabelVisible: _list.outdated, child: const Icon(Icons.refresh_rounded)),
                  ),
                ],
              ),
            ),
            Expanded(child: _members(context)),
          ],
        ),
      ),
    );
  }
}

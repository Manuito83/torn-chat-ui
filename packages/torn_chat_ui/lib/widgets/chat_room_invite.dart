import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../models/chat_models.dart';
import '../models/chat_room_form.dart';
import '../providers/chat_controller.dart';
import '../providers/chat_player_lookup.dart';
import '../providers/chat_player_rooms.dart';
import 'chat_player_room_widgets.dart';
import 'chat_scope.dart';
import 'chat_toast.dart';
import 'chat_widgets.dart';

Future<void> showChatRoomInvite(BuildContext context, ChatRoom room) {
  final chat = ChatScope.read(context);
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    builder: (_) => _InviteSheet(room: room, rooms: chat.playerRooms, chat: chat.controller),
  );
}

class _InviteSheet extends StatefulWidget {
  const _InviteSheet({required this.room, required this.rooms, required this.chat});

  final ChatRoom room;
  final ChatPlayerRooms rooms;
  final ChatController chat;

  @override
  State<_InviteSheet> createState() => _InviteSheetState();
}

class _InviteSheetState extends State<_InviteSheet> {
  final TextEditingController _name = TextEditingController();
  Timer? _searchTimer;
  Timer? _giveUp;
  String? _searched;
  int? _sending;
  String? _refused;

  @override
  void dispose() {
    _searchTimer?.cancel();
    _giveUp?.cancel();
    final searched = _searched;
    final chat = widget.chat;
    if (searched != null) scheduleMicrotask(() => chat.endSearch(searched));
    _name.dispose();
    super.dispose();
  }

  void _onName(String text) {
    _searchTimer?.cancel();
    _giveUp?.cancel();
    setState(() => _refused = null);
    final query = text.trim();
    if (!chatPlayerNeedsSearch(widget.chat, query)) return;
    _searchTimer = Timer(const Duration(milliseconds: 400), () {
      _searched = query;
      widget.chat.search(query);
      _giveUp = Timer(const Duration(seconds: 10), () {
        if (widget.chat.searching && mounted) setState(() => _refused = 'Torn did not answer, try the player ID');
      });
    });
  }

  Future<void> _invite(ChatUser user) async {
    if (_sending != null) return;
    setState(() {
      _sending = user.id;
      _refused = null;
    });
    final error = await widget.rooms.invite(widget.room.id, user.id);
    final who = user.name.isEmpty ? '[${user.id}]' : user.name;
    final refused = error?.textFor(widget.room.name);
    if (!mounted) return chatToast(refused ?? 'Invitation sent to $who', seconds: refused == null ? 2 : 4);
    setState(() {
      _sending = null;
      _refused = refused;
      if (error == null) _name.clear();
    });
    if (error == null) chatToast('Invitation sent to $who');
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final soft = theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant);
    return Padding(
      padding: EdgeInsets.fromLTRB(20, 0, 20, MediaQuery.viewInsetsOf(context).bottom + 24),
      child: ListenableBuilder(
        listenable: widget.chat,
        builder: (context, _) {
          final chat = widget.chat;
          final query = _name.text.trim();
          final id = chatPlayerIdIn(query);
          final matches = id != null
              ? [ChatUser(id: id, name: '')]
              : query.length < 2
              ? const <ChatUser>[]
              : chatPlayerMatches(chat, query);
          final lookingUp =
              id == null && ((_searchTimer?.isActive ?? false) || (chat.searching && chat.searchQuery == query));
          return Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Invite to ${widget.room.name}', style: theme.textTheme.titleLarge),
              const SizedBox(height: 12),
              TextField(
                controller: _name,
                autofocus: true,
                enabled: _sending == null,
                onChanged: _onName,
                textInputAction: TextInputAction.search,
                decoration: const InputDecoration(hintText: 'Player name or ID'),
              ),
              const SizedBox(height: 8),
              if (_refused case final refused?)
                Text(refused, style: theme.textTheme.bodyMedium?.copyWith(color: theme.colorScheme.error))
              else if (query.length < 2 && id == null)
                Text('Type a name or an ID', style: soft)
              else if (matches.isEmpty && !lookingUp)
                Text('No player found', style: soft),
              ConstrainedBox(
                constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.35),
                child: ListView(
                  shrinkWrap: true,
                  children: [
                    for (final user in matches)
                      ListTile(
                        contentPadding: EdgeInsets.zero,
                        leading: user.name.isEmpty
                            ? const CircleAvatar(radius: 18, child: Icon(Icons.person_rounded, size: 20))
                            : ChatAvatar(user: user, size: 36),
                        title: Text(user.name.isEmpty ? 'Player [${user.id}]' : '${user.name} [${user.id}]'),
                        trailing: _sending == user.id
                            ? const ChatRoomSpinner()
                            : FilledButton.tonal(
                                onPressed: _sending == null ? () => _invite(user) : null,
                                child: const Text('Invite'),
                              ),
                      ),
                    if (lookingUp && _refused == null)
                      const Padding(
                        padding: EdgeInsets.all(12),
                        child: Center(child: ChatRoomSpinner()),
                      ),
                  ],
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

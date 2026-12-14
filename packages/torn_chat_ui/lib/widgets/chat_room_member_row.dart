import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../models/chat_models.dart';
import '../models/chat_room_roster.dart';
import 'chat_link_widgets.dart';
import 'chat_widgets.dart';

const chatMemberFilterLook = {
  ChatMemberFilter.online: ('online', Icons.circle),
  ChatMemberFilter.friends: ('friends', Icons.favorite_rounded),
  ChatMemberFilter.faction: ('faction', Icons.shield_rounded),
  ChatMemberFilter.company: ('company', Icons.work_rounded),
};

class ChatRoomMemberRow extends StatelessWidget {
  const ChatRoomMemberRow({
    super.key,
    required this.member,
    required this.roster,
    required this.inviter,
    required this.trailing,
    this.onTap,
  });

  final ChatRoomMember member;
  final ChatRoomRoster roster;
  final String? inviter;
  final Widget trailing;

  /// Opens the player when null
  final VoidCallback? onTap;

  String? _line(BuildContext context) {
    if (member.invited) return inviter == null ? 'Invited' : 'Invited by $inviter';
    final joined = member.joinedAt;
    final spoke = roster.spoke[member.user.id];
    final now = DateTime.now();
    return [
      if (joined != null) 'Joined ${DateFormat.yMMMd().format(chatClockOf(context).wallClock(joined))}',
      if (spoke != null)
        'wrote ${switch (ChatLastAction.ago(spoke, now)) {
          null => 'now',
          final ago => '$ago ago',
        }}',
    ].join(' - ');
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final id = member.user.id;
    final owner = member.role == ChatRoomRole.owner;
    final presence = roster.presence[id];
    final line = _line(context);
    return ListTile(
      leading: Opacity(
        opacity: member.invited ? 0.5 : 1,
        child: ChatAvatar(user: member.user, size: 40),
      ),
      title: Row(
        children: [
          if (presence != null) ...[
            ChatPresenceDot(presence: presence, foreground: scheme.onSurface, spoken: true),
            const SizedBox(width: 6),
          ],
          Flexible(child: Text(member.user.name, maxLines: 1, overflow: TextOverflow.ellipsis)),
          for (final filter in ChatMemberFilter.values)
            if (filter != ChatMemberFilter.online && roster.fits(member, filter)) ...[
              const SizedBox(width: 6),
              Icon(
                chatMemberFilterLook[filter]!.$2,
                size: 14,
                color: scheme.primary,
                semanticLabel: chatMemberFilterLook[filter]!.$1,
              ),
            ],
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
      subtitle: line == null || line.isEmpty ? null : Text(line),
      trailing: trailing,
      onTap: onTap ?? () => showChatPlayerActions(context, member.user),
    );
  }
}

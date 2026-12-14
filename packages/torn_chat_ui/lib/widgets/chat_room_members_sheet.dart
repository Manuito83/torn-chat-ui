import 'dart:async';
import 'dart:math';

import 'package:material_ui/material_ui.dart';

import '../models/chat_models.dart';
import '../models/chat_room_roster.dart';
import '../providers/chat_player_rooms.dart';
import '../providers/chat_room_members.dart';
import 'chat_player_room_widgets.dart';
import 'chat_room_member_row.dart';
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

const _sorts = {
  ChatMemberSort.rank: ('Rank', Icons.military_tech_outlined),
  ChatMemberSort.online: ('Online', Icons.circle_outlined),
  ChatMemberSort.oldest: ('Oldest members', Icons.history_rounded),
  ChatMemberSort.newest: ('Newest members', Icons.fiber_new_rounded),
  ChatMemberSort.spoke: ('Last message', Icons.chat_outlined),
  ChatMemberSort.name: ('Name', Icons.sort_by_alpha_rounded),
};

class _RoomMembersSheet extends StatefulWidget {
  const _RoomMembersSheet({required this.room, required this.rooms});

  final ChatRoom room;
  final ChatPlayerRooms rooms;

  @override
  State<_RoomMembersSheet> createState() => _RoomMembersSheetState();
}

class _RoomMembersSheetState extends State<_RoomMembersSheet> {
  late final ChatRoomMembers _list = ChatRoomMembers(widget.rooms, widget.room.id);
  late final ChatRuntime _chat = ChatScope.read(context);
  final _search = TextEditingController();
  late final Timer _presence;
  final Set<ChatMemberFilter> _filters = {};
  bool _invitedOpen = false;
  int? _inviter;

  /// Null outside the cancel mode
  Set<int>? _picked;

  @override
  void initState() {
    super.initState();
    _search.addListener(() => setState(() {}));
    _presence = Timer.periodic(const Duration(minutes: 1), (_) => _list.askPresence());
    WidgetsBinding.instance.addPostFrameCallback((_) => unawaited(_askCircles()));
  }

  Future<void> _askCircles() async {
    final api = _chat.api;
    final me = _chat.apiHost.playerId;
    unawaited(_chat.controller.refreshFriends().whenComplete(() => mounted ? setState(() {}) : null));
    if (_chat.roster.members.isEmpty && _chat.apiHost.factionId != 0) unawaited(api.roster('faction'));
    if (api.companyCache?.$2 == me || _chat.apiHost.companyId == 0) return;
    final rows = await api.roster('company');
    if (rows == null) return;
    api.companyCache = (DateTime.now(), me, rows);
    if (mounted) setState(() {});
  }

  ChatRoomRoster _roster() {
    final chat = _chat.controller;
    final company = _chat.api.companyCache;
    return ChatRoomRoster(
      _list.members,
      presence: {for (final m in _list.members) m.user.id: ?chat.presenceOf(m.user.id)},
      spoke: ChatRoomRoster.lastMessages(chat.messagesFor(widget.room.id)),
      friends: {for (final u in chat.friends ?? const <ChatUser>[]) u.id, ..._chat.prefs.chatFriends.keys},
      faction: {for (final m in _chat.roster.members) m.id},
      company: {
        if (company != null && company.$2 == _chat.apiHost.playerId)
          for (final (u, _) in company.$3) u.id,
      },
    );
  }

  @override
  void dispose() {
    _presence.cancel();
    _search.dispose();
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

  bool _canCancel(ChatRoomMember m) =>
      m.invited && widget.rooms.actionsOn(widget.room.id, m).contains(ChatMemberAction.remove);

  Future<void> _cancelPicked(Set<int> picked) async {
    final what = picked.length == 1 ? 'invitation' : 'invitations';
    final text = 'Are you sure you want to cancel ${picked.length} $what? Keep this list open until it ends.';
    if (!await confirmInChatRoom(context, 'Cancel invitations', text, 'Cancel $what', 'Back')) return;
    final (:done, :error) = await _list.cancelInvites(picked);
    if (mounted) setState(() => _picked = null);
    chatToast(
      ['$done ${done == 1 ? 'invitation' : 'invitations'} cancelled', ?error?.textFor(widget.room.name)].join(' - '),
      seconds: error == null ? 2 : 5,
    );
  }

  Widget _row(ChatRoomMember member, ChatRoomRoster roster) {
    final id = member.user.id;
    final picked = _picked;
    if (picked == null || !member.invited) {
      return ChatRoomMemberRow(
        key: ValueKey(id),
        member: member,
        roster: roster,
        inviter: _list.inviterOf(member),
        trailing: _actions(member),
      );
    }
    void pick() => setState(() => picked.remove(id) || picked.add(id));
    final mine = _canCancel(member);
    final can = mine && _list.cancelling == null;
    return ChatRoomMemberRow(
      key: ValueKey(id),
      member: member,
      roster: roster,
      inviter: _list.inviterOf(member),
      trailing: mine
          ? Checkbox(value: picked.contains(id), onChanged: can ? (_) => pick() : null)
          : const SizedBox.shrink(),
      onTap: can ? pick : null,
    );
  }

  Widget _section(String title, {required Widget sliver, List<Widget> actions = const [], VoidCallback? onTap}) {
    final theme = Theme.of(context);
    return SliverMainAxisGroup(
      slivers: [
        PinnedHeaderSliver(
          child: Material(
            color: theme.bottomSheetTheme.backgroundColor ?? theme.colorScheme.surfaceContainerLow,
            child: InkWell(
              onTap: onTap,
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 44),
                child: Padding(
                  padding: const EdgeInsets.only(left: 20, right: 8),
                  child: Row(
                    children: [
                      Expanded(child: Text(title, style: theme.textTheme.titleSmall)),
                      ...actions,
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
        sliver,
      ],
    );
  }

  Widget _invitedSection(ChatRoomRoster roster, List<ChatRoomMember> shown, int total) {
    final open = _invitedOpen || _search.text.trim().isNotEmpty || _picked != null;
    final inviters = roster.inviters;
    final cancellable = shown.where(_canCancel).map((m) => m.user.id).toSet();
    final picked = _picked;
    final running = _list.cancelling;
    return _section(
      shown.length == total ? 'Invited ($total)' : 'Invited (${shown.length} of $total)',
      onTap: () => setState(() => _invitedOpen = !_invitedOpen),
      actions: [
        if (open && (inviters.length > 1 || _inviter != null))
          PopupMenuButton<int>(
            tooltip: 'Invited by',
            initialValue: _inviter ?? 0,
            icon: Icon(_inviter == null ? Icons.person_search_outlined : Icons.person_search_rounded),
            onSelected: (id) => setState(() => _inviter = id == 0 ? null : id),
            itemBuilder: (_) => [
              const PopupMenuItem(value: 0, child: Text('Invited by anyone')),
              for (final (:user, :count) in inviters)
                PopupMenuItem(value: user.id, child: Text('${_list.nameOf(user) ?? '[${user.id}]'} ($count)')),
            ],
          ),
        if (open && picked == null && cancellable.length > 1 && !_list.loading)
          TextButton(onPressed: () => setState(() => _picked = {}), child: const Text('Select')),
        if (picked == null) Icon(open ? Icons.expand_less_rounded : Icons.expand_more_rounded),
        if (picked != null && running == null) ...[
          TextButton(
            onPressed: () =>
                setState(() => picked.containsAll(cancellable) ? picked.clear() : picked.addAll(cancellable)),
            child: Text(picked.containsAll(cancellable) ? 'None' : 'All'),
          ),
          IconButton(
            tooltip: 'Stop selecting',
            onPressed: () => setState(() => _picked = null),
            icon: const Icon(Icons.close_rounded),
          ),
        ],
      ],
      sliver: open
          ? SliverList.builder(itemCount: shown.length, itemBuilder: (_, i) => _row(shown[i], roster))
          : const SliverToBoxAdapter(),
    );
  }

  Widget _cancelBar(Set<int> picked) {
    final running = _list.cancelling;
    final count = picked.length;
    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
        child: SizedBox(
          width: double.infinity,
          child: FilledButton(
            onPressed: count == 0 || running != null ? null : () => _cancelPicked(picked),
            child: Text(
              running != null
                  ? 'Cancelling ${running.done} of ${running.total}'
                  : count == 1
                  ? 'Cancel 1 invitation'
                  : 'Cancel ${count == 0 ? '' : '$count '}invitations',
            ),
          ),
        ),
      ),
    );
  }

  Widget _members() {
    final error = _list.error;
    if (_list.members.isEmpty) {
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
    final roster = _roster();
    // Rows must not move while picking
    final sort = _picked == null ? _chat.prefs.roomMembersSort : ChatMemberSort.name;
    final waiting = roster.members.where((m) => m.invited).length;
    final inside = roster.members.length - waiting;
    final joined = roster.pick(invited: false, query: _search.text, filters: _filters, sort: sort);
    final invited = roster.pick(invited: true, query: _search.text, filters: _filters, invitedBy: _inviter, sort: sort);
    return Column(
      children: [
        _filterRow(roster),
        Expanded(
          child: CustomScrollView(
            slivers: [
              if (error != null)
                SliverToBoxAdapter(
                  child: ListTile(
                    title: Text(error.textFor(widget.room.name)),
                    subtitle: const Text('Some members are missing'),
                    trailing: TextButton(onPressed: _list.loadMore, child: const Text('Try again')),
                  ),
                ),
              if (waiting > 0) _invitedSection(roster, invited, waiting),
              _section(
                joined.length == inside ? 'Members ($inside)' : 'Members (${joined.length} of $inside)',
                sliver: SliverList.builder(itemCount: joined.length, itemBuilder: (_, i) => _row(joined[i], roster)),
              ),
              SliverPadding(padding: EdgeInsets.only(bottom: MediaQuery.paddingOf(context).bottom + 16)),
            ],
          ),
        ),
        if (_picked case final picked? when waiting > 0)
          _cancelBar({
            for (final m in invited)
              if (picked.contains(m.user.id)) m.user.id,
          }),
      ],
    );
  }

  Widget _filterRow(ChatRoomRoster roster) {
    final counts = {for (final f in ChatMemberFilter.values) f: roster.count(f)};
    final shown = ChatMemberFilter.values.where((f) => counts[f]! > 0 || _filters.contains(f));
    if (shown.isEmpty) return const SizedBox(height: 8);
    return SizedBox(
      height: 48,
      child: ListView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 16),
        children: [
          for (final f in shown)
            Padding(
              padding: const EdgeInsets.only(right: 6),
              child: FilterChip(
                label: Text('${counts[f]} ${chatMemberFilterLook[f]!.$1}'),
                avatar: Icon(
                  chatMemberFilterLook[f]!.$2,
                  size: 14,
                  color: f == ChatMemberFilter.online ? Colors.green : null,
                ),
                selected: _filters.contains(f),
                showCheckmark: false,
                visualDensity: VisualDensity.compact,
                onSelected: (on) => setState(() => on ? _filters.add(f) : _filters.remove(f)),
              ),
            ),
        ],
      ),
    );
  }

  Widget _header() {
    final theme = Theme.of(context);
    final sort = _chat.prefs.roomMembersSort;
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 0, 8, 4),
      child: Row(
        children: [
          Expanded(child: Text('Members', style: theme.textTheme.titleLarge)),
          PopupMenuButton<ChatMemberSort>(
            tooltip: 'Sort by',
            initialValue: sort,
            onSelected: (value) => setState(() => _chat.prefs.setRoomMembersSort(value)),
            itemBuilder: (_) => [
              for (final MapEntry(key: value, value: (label, icon)) in _sorts.entries)
                PopupMenuItem(
                  value: value,
                  child: Row(children: [Icon(icon, size: 18), const SizedBox(width: 12), Text(label)]),
                ),
            ],
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 10),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.swap_vert_rounded, size: 18, color: theme.colorScheme.primary),
                  const SizedBox(width: 4),
                  Text(_sorts[sort]!.$1, style: theme.textTheme.labelLarge?.copyWith(color: theme.colorScheme.primary)),
                ],
              ),
            ),
          ),
          IconButton(
            tooltip: _list.outdated ? 'Members changed, reload' : 'Reload',
            onPressed: _list.loading || _list.cancelling != null ? null : () async => _tell(await _list.reload()),
            icon: Badge(isLabelVisible: _list.outdated, child: const Icon(Icons.refresh_rounded)),
          ),
        ],
      ),
    );
  }

  Widget _searchField() => Padding(
    padding: const EdgeInsets.fromLTRB(16, 0, 16, 4),
    child: TextField(
      controller: _search,
      textInputAction: TextInputAction.search,
      decoration: InputDecoration(
        isDense: true,
        filled: true,
        hintText: 'Search name or ID',
        prefixIcon: const Icon(Icons.search_rounded, size: 20),
        suffixIcon: _search.text.isEmpty
            ? null
            : IconButton(
                tooltip: 'Clear search',
                icon: const Icon(Icons.close_rounded, size: 18),
                onPressed: _search.clear,
              ),
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(20), borderSide: BorderSide.none),
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    final inset = MediaQuery.viewInsetsOf(context).bottom;
    return Padding(
      padding: EdgeInsets.only(bottom: inset),
      child: SizedBox(
        height: max(0, min(size.height * 0.8, size.height - inset - MediaQuery.paddingOf(context).top - 72)),
        child: ListenableBuilder(
          listenable: Listenable.merge([_list, widget.rooms, _chat.roster]),
          builder: (context, _) {
            final total = _list.total ?? 0;
            return Column(
              children: [
                _header(),
                _searchField(),
                SizedBox(
                  height: 2,
                  child: _list.loading && _list.members.isNotEmpty
                      ? LinearProgressIndicator(
                          value: _list.hasMore && total > 0 ? min(1, _list.members.length / total) : null,
                        )
                      : null,
                ),
                Expanded(child: _members()),
              ],
            );
          },
        ),
      ),
    );
  }
}

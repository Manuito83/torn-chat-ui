import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:torn_chat_core/travel.dart';
import '../models/chat_models.dart';
import '../models/chat_status.dart';
import '../providers/chat_api.dart';
import '../providers/chat_controller.dart';
import 'chat_link_widgets.dart';
import 'chat_scope.dart';
import 'chat_widgets.dart';

typedef _Row = (ChatUser, ChatPresence?, DateTime?);

const _sorts = [
  ('status', 'Status', Icon(Icons.monitor_heart_outlined, size: 18)),
  ('online', 'Online', Icon(Icons.circle, size: 12, color: Colors.green)),
  ('name', 'Name', Icon(Icons.sort_by_alpha_rounded, size: 18)),
];

/// Pops with the chosen friend
class ChatFriendsSheet extends StatefulWidget {
  const ChatFriendsSheet({super.key, this.api});

  final ChatApi? api;

  @override
  State<ChatFriendsSheet> createState() => _ChatFriendsSheetState();
}

class _ChatFriendsSheetState extends State<ChatFriendsSheet> with SingleTickerProviderStateMixin {
  Timer? _timer;
  Timer? _tick;
  final _now = ValueNotifier(DateTime.now());
  late final TabController _tab;
  int? _asking;
  late final ChatRuntime _runtime;
  late final ChatApi _api = widget.api ?? _runtime.api;
  late final List<String> _tabs = [
    'torn',
    if (_runtime.slots.watchAppFriends != null) 'pda',
    'chat',
    'faction',
    'company',
  ];

  @override
  void initState() {
    super.initState();
    _runtime = ChatScope.read(context);
    final chat = context.read<ChatController>();
    WidgetsBinding.instance.addPostFrameCallback((_) => chat.refreshFriends());
    _timer = Timer.periodic(const Duration(seconds: 30), (_) {
      chat.refreshFriends(force: true);
      _ask(_tab.index);
    });
    final saved = _runtime.slots.watchAppFriends?.call(context, listen: false).length ?? 0;
    // Unknown Torn list counts as having rows
    final hasRows = {
      'torn': chat.friends?.isNotEmpty ?? !chat.friendsFailed,
      'pda': saved > 0,
      'chat': _runtime.prefs.chatFriends.isNotEmpty,
      'faction': _has('faction'),
      'company': _has('company'),
    };
    final last = _tabs.indexOf(_runtime.prefs.friendsTab);
    final first = _tabs.indexWhere((t) => hasRows[t]!);
    _tab =
        TabController(
          length: _tabs.length,
          vsync: this,
          initialIndex: last >= 0 && hasRows[_tabs[last]]! ? last : (first < 0 ? 0 : first),
        )..addListener(() {
          if (_tab.indexIsChanging) return;
          _runtime.prefs.setFriendsTab(_tabs[_tab.index]);
          setState(() {});
          _ask(_tab.index);
        });
    WidgetsBinding.instance.addPostFrameCallback((_) => _ask(_tab.index));
  }

  // Unknown membership counts as having one
  bool _has(String tab) => (tab == 'faction' ? _runtime.apiHost.factionId : _runtime.apiHost.companyId) != 0;

  int get _me => _runtime.apiHost.playerId;

  (DateTime, int, List<(ChatUser, ChatLastAction)>)? get _company {
    final cache = _runtime.api.companyCache;
    return cache?.$2 == _me ? cache : null;
  }

  Future<void> _ask(int index) async {
    final tab = _tabs[index];
    if ((tab != 'faction' && tab != 'company') || _asking == index || !_has(tab)) return;
    final faction = tab == 'faction';
    final at = faction ? _runtime.roster.membersAt : _company?.$1;
    if (at != null &&
        DateTime.now().difference(at) < (faction ? const Duration(seconds: 25) : const Duration(minutes: 5))) {
      return;
    }
    setState(() => _asking = index);
    try {
      final rows = await _api.roster(tab);
      if (!faction) _runtime.api.companyCache = (DateTime.now(), _me, rows ?? _company?.$3 ?? const []);
    } finally {
      if (mounted) setState(() => _asking = null);
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    _tick?.cancel();
    _now.dispose();
    _tab.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      ListenableBuilder(listenable: _runtime.prefs, builder: (context, _) => _sheet(context));

  Widget _sheet(BuildContext context) {
    final chat = context.watch<ChatController>();
    final theme = Theme.of(context);
    final now = DateTime.now();
    final small = theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant);
    int byName(_Row a, _Row b) => a.$1.name.toLowerCase().compareTo(b.$1.name.toLowerCase());
    int byPresence(_Row a, _Row b) =>
        (a.$2?.index ?? 3) != (b.$2?.index ?? 3) ? (a.$2?.index ?? 3).compareTo(b.$2?.index ?? 3) : byName(a, b);
    int byStatus(_Row a, _Row b) {
      final status = ChatPlayerStatus.compare(a.$1.playerStatus, b.$1.playerStatus, now);
      return status != 0 ? status : byPresence(a, b);
    }

    final sort = _runtime.prefs.friendsSort;
    final byChoice = switch (sort) {
      'name' => byName,
      'online' => byPresence,
      _ => byStatus,
    };
    final lists = <String, List<_Row>>{
      'torn': [for (final u in chat.friends ?? const <ChatUser>[]) (u, chat.presenceOf(u.id), chat.lastSeenOf(u.id))],
      if (_runtime.slots.watchAppFriends case final saved?) 'pda': [...saved(context)]..sort(byPresence),
      'chat': [
        for (final e in _runtime.prefs.chatFriends.entries)
          (ChatUser(id: e.key, name: e.value), chat.presenceOf(e.key), chat.lastSeenOf(e.key)),
      ]..sort(byPresence),
      'faction': [
        for (final m in _runtime.roster.members)
          (
            ChatUser(
              id: m.id,
              name: m.name,
              playerStatus: ChatPlayerStatus.from(m.status.state, m.status.description, m.status.until),
            ),
            ChatPresence.parse(m.lastAction.status),
            DateTime.fromMillisecondsSinceEpoch(m.lastAction.timestamp * 1000),
          ),
      ]..sort(byChoice),
      'company': [for (final (u, a) in _company?.$3 ?? const <(ChatUser, ChatLastAction)>[]) (u, a.presence, a.at)]
        ..sort(byChoice),
    };
    final current = _tabs[_tab.index];
    final sortable = current == 'faction' || current == 'company';
    final shown = lists[current]!;
    final online = shown.where((r) => r.$2 == ChatPresence.online).length;

    if (shown.any((r) => r.$1.playerStatus?.left(now) != null)) {
      _tick ??= Timer.periodic(const Duration(seconds: 1), (_) => _now.value = DateTime.now());
    } else {
      _tick?.cancel();
      _tick = null;
    }

    Widget list(String tab) {
      final rows = lists[tab]!;
      if (tab == 'torn' && chat.friends == null) {
        if (!chat.friendsFailed) return const SizedBox.shrink();
        return const ChatStateMessage(
          icon: Icons.key_off_outlined,
          title: 'Torn friends not available',
          subtitle: 'Your API key cannot read your Torn friends list',
        );
      }
      if (rows.isEmpty) {
        return ChatStateMessage(
          icon: Icons.people_outline_rounded,
          title: tab == 'faction' || tab == 'company' ? 'Nobody to show' : 'No friends to show',
          subtitle: tab == 'chat' ? 'Add them from a player\'s details' : null,
        );
      }
      return ListView(
        children: [
          for (final (user, presence, seen) in rows)
            ListTile(
              leading: ChatAvatar(user: user, size: 40),
              title: switch (user.playerStatus) {
                null => Text(user.name),
                final status => Row(
                  children: [
                    Expanded(child: Text(user.name, maxLines: 1, overflow: TextOverflow.ellipsis)),
                    const SizedBox(width: 8),
                    ValueListenableBuilder(
                      valueListenable: _now,
                      builder: (_, now, _) => _pill(status, now, theme),
                    ),
                  ],
                ),
              },
              subtitle: presence == null
                  ? Text('[${user.id}]', style: small)
                  : ChatConnectionLine(state: ChatConnection.connected, presence: presence, lastSeen: seen),
              trailing: IconButton(
                tooltip: 'Player actions',
                icon: const Icon(Icons.more_vert_rounded),
                onPressed: () => showChatPlayerActions(context, user),
              ),
              onTap: chat.ready ? () => Navigator.pop(context, user) : null,
              onLongPress: () => showChatPlayerActions(context, user),
            ),
        ],
      );
    }

    return SizedBox(
      height: MediaQuery.sizeOf(context).height * 0.7,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 8, 0),
            child: SizedBox(
              height: 32,
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      shown.isEmpty ? 'Friends' : 'Friends - $online online',
                      style: theme.textTheme.titleMedium,
                    ),
                  ),
                  if (sortable)
                    PopupMenuButton<String>(
                      tooltip: 'Sort by',
                      initialValue: sort,
                      onSelected: (value) => setState(() => _runtime.prefs.setFriendsSort(value)),
                      itemBuilder: (_) => [
                        for (final (value, label, icon) in _sorts)
                          PopupMenuItem(
                            value: value,
                            child: Row(
                              children: [
                                SizedBox(width: 18, child: Center(child: icon)),
                                const SizedBox(width: 12),
                                Text(label),
                              ],
                            ),
                          ),
                      ],
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(Icons.swap_vert_rounded, size: 18, color: theme.colorScheme.primary),
                            const SizedBox(width: 4),
                            Text(
                              _sorts.firstWhere((s) => s.$1 == sort, orElse: () => _sorts.first).$2,
                              style: theme.textTheme.labelLarge?.copyWith(color: theme.colorScheme.primary),
                            ),
                          ],
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
          TabBar(
            controller: _tab,
            isScrollable: true,
            tabAlignment: TabAlignment.start,
            labelPadding: const EdgeInsets.symmetric(horizontal: 14),
            tabs: [
              for (final tab in _tabs)
                Tab(
                  text: switch (tab) {
                    'torn' => 'Torn',
                    'pda' => _runtime.slots.appFriendsTabLabel,
                    'chat' => 'Chat',
                    'faction' => 'Faction',
                    _ => 'Company',
                  },
                  height: 40,
                ),
            ],
          ),
          SizedBox(
            height: 2,
            child: (current == 'torn' ? chat.loadingFriends : _asking == _tab.index)
                ? const LinearProgressIndicator()
                : null,
          ),
          Expanded(
            child: TabBarView(controller: _tab, children: [for (final tab in _tabs) list(tab)]),
          ),
        ],
      ),
    );
  }

  Widget _pill(ChatPlayerStatus status, DateTime now, ThemeData theme) {
    final (MaterialColor base, IconData icon) = switch (status.state) {
      'Okay' => (Colors.green, Icons.check_rounded),
      'Hospital' => (Colors.red, Icons.local_hospital_rounded),
      'Jail' => (Colors.brown, Icons.lock_rounded),
      'Traveling' => (Colors.blue, Icons.flight_rounded),
      'Abroad' => (Colors.blue, Icons.location_city_rounded),
      'Federal' => (Colors.blueGrey, Icons.gavel_rounded),
      _ => (Colors.grey, Icons.help_outline_rounded),
    };
    final dark = theme.brightness == Brightness.dark;
    final tone = dark ? base.shade300 : base.shade700;
    final turns = switch (getTravelDirection(description: status.description)) {
      TravelDirection.outbound => 1,
      TravelDirection.returning => 3,
      TravelDirection.none => 0,
    };
    return Container(
      padding: const EdgeInsets.fromLTRB(6, 2, 8, 2),
      decoration: BoxDecoration(
        color: base.withValues(alpha: dark ? 0.22 : 0.12),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          RotatedBox(
            quarterTurns: turns,
            child: Icon(icon, size: 13, color: tone),
          ),
          const SizedBox(width: 4),
          Text(
            status.label(now),
            style: theme.textTheme.labelSmall?.copyWith(color: tone, fontWeight: FontWeight.normal),
          ),
        ],
      ),
    );
  }
}

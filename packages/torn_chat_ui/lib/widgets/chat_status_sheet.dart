import 'package:material_ui/material_ui.dart';
import '../models/chat_status.dart';
import '../models/chat_template.dart';
import 'chat_link_widgets.dart';
import 'chat_scope.dart';

/// Slots from memory, status call if stale
Future<Map<String, String>> chatSlotValues({String? name, String? me, bool fetch = false}) async {
  final apiHost = chatRuntime().apiHost;
  final chain = apiHost.ownChain;
  var bars = await apiHost.fetchOwnBars();
  final now = DateTime.now().millisecondsSinceEpoch ~/ 1000;
  if (fetch && now - (bars?.serverTime ?? 0) > ChatStatus.barsMaxAge.inSeconds) {
    try {
      bars = await apiHost.fetchOwnBars(force: true) ?? bars;
    } catch (_) {}
  }
  final chat = chatRuntime().controller;
  final id = [chat.myUserId, apiHost.playerId].firstWhere((v) => v != null && v > 0, orElse: () => null);
  return ChatTemplate.values(
    now: now,
    bars: bars,
    chainCurrent: chain.current,
    chainSeconds: chain.seconds,
    name: name,
    me: me,
    item: chat.lastItem,
    faction: apiHost.factionName,
    bazaar: id == null ? null : chatPlayerUrl('bazaar', id),
    trade: id == null ? null : chatPlayerUrl('trade', id),
    profile: id == null ? null : chatPlayerUrl('profile', id),
  );
}

Future<void> showChatStatusSheet(BuildContext context, ValueChanged<String> onInsert) async {
  final bars = await ChatScope.read(context).apiHost.fetchOwnBars();
  if (!context.mounted) return;
  return showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    builder: (context) => _StatusSheet(bars: bars, onInsert: onInsert),
  );
}

class _StatusSheet extends StatefulWidget {
  const _StatusSheet({required this.bars, required this.onInsert});

  final ChatPlayerBars? bars;
  final ValueChanged<String> onInsert;

  @override
  State<_StatusSheet> createState() => _StatusSheetState();
}

class _StatusSheetState extends State<_StatusSheet> {
  late final ChatRuntime _runtime;
  late final Set<String> _on = {..._runtime.prefs.statusPieces};
  late ChatPlayerBars? _bars = widget.bars;
  bool _loading = false;

  @override
  void initState() {
    super.initState();
    _runtime = ChatScope.read(context);
    final now = DateTime.now().millisecondsSinceEpoch ~/ 1000;
    final age = now - (_bars?.serverTime ?? 0);
    if (age <= ChatStatus.barsMaxAge.inSeconds) return;
    _loading = true;
    _fetch();
  }

  // One call per sheet, only when stale
  Future<void> _fetch() async {
    ChatPlayerBars? fetched;
    try {
      fetched = await _runtime.apiHost.fetchOwnBars(force: true);
    } catch (_) {
      fetched = null;
    }
    if (!mounted) return;
    setState(() {
      if (fetched != null) _bars = fetched;
      _loading = false;
    });
  }

  List<ChatStatusPiece> _pieces() {
    final bars = _bars;
    if (bars == null) return const [];
    final chain = _runtime.apiHost.ownChain;
    return ChatStatus.pieces(
      bars: bars,
      now: DateTime.now().millisecondsSinceEpoch ~/ 1000,
      chainCurrent: chain.current,
      chainSeconds: chain.seconds,
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final pieces = _pieces();
    final text = ChatStatus.compose(pieces, _on);
    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text('Insert my status', style: theme.textTheme.titleMedium),
            const SizedBox(height: 8),
            if (_loading)
              const Padding(
                padding: EdgeInsets.all(8),
                child: SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)),
              )
            else if (pieces.isEmpty)
              Text(
                'Could not load your status. Check your API key and try again later',
                style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
              ),
            for (final piece in pieces)
              CheckboxListTile(
                dense: true,
                contentPadding: EdgeInsets.zero,
                controlAffinity: ListTileControlAffinity.leading,
                title: Text(piece.label),
                secondary: Text(piece.text, style: theme.textTheme.bodySmall),
                value: _on.contains(piece.key),
                onChanged: (value) => setState(() => value == true ? _on.add(piece.key) : _on.remove(piece.key)),
              ),
            if (text.isNotEmpty)
              Container(
                width: double.infinity,
                margin: const EdgeInsets.only(top: 8),
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: theme.colorScheme.surfaceContainerHighest,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(text),
              ),
            const SizedBox(height: 8),
            Align(
              alignment: Alignment.centerRight,
              child: FilledButton(
                onPressed: text.isEmpty
                    ? null
                    : () {
                        final keys = pieces.map((p) => p.key).toSet();
                        _runtime.prefs.setStatusPieces({..._runtime.prefs.statusPieces.difference(keys), ..._on});
                        Navigator.of(context).pop();
                        widget.onInsert(text);
                      },
                child: const Text('Insert'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

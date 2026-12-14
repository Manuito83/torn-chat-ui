import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../models/chat_faction_headlines.dart';
import '../models/chat_links.dart';
import '../models/chat_player_card.dart';
import 'chat_link_widgets.dart';
import 'chat_scope.dart';

/// One line that unfolds into the list
class ChatFactionHeadlinesBanner extends StatefulWidget {
  const ChatFactionHeadlinesBanner({super.key});

  @override
  State<ChatFactionHeadlinesBanner> createState() => _ChatFactionHeadlinesBannerState();
}

class _ChatFactionHeadlinesBannerState extends State<ChatFactionHeadlinesBanner> {
  bool _open = false;
  Timer? _timer;
  DateTime? _armed;

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  // Rebuild at the next change
  void _arm(DateTime? at) {
    if (at == _armed) return;
    _timer?.cancel();
    _armed = at;
    if (at == null) return;
    final wait = at.difference(DateTime.now());
    _timer = Timer(wait.isNegative ? Duration.zero : wait, () {
      _armed = null;
      if (mounted) setState(() {});
    });
  }

  @override
  Widget build(BuildContext context) {
    final runtime = ChatScope.read(context);
    final headlines = runtime.factionHeadlines;
    return ListenableBuilder(
      listenable: Listenable.merge([headlines, runtime.prefs]),
      builder: (context, _) {
        final now = DateTime.now();
        final shown = headlines.shown;
        final next = headlines.nextChange;
        final later = now.add(const Duration(hours: 1));
        var wake = next == null || next.isBefore(later) ? next : later;
        if (chatHeadlinesTick(shown, now) case final tick?) {
          final at = now.add(tick);
          if (wake == null || at.isBefore(wake)) wake = at;
        }
        _arm(wake);
        if (shown.isEmpty) return const SizedBox.shrink();
        return _bar(context, shown, now);
      },
    );
  }

  Widget _bar(BuildContext context, List<ChatFactionHeadline> shown, DateTime now) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final first = shown.first;
    final urgent = first.urgent && !_open;
    final tint = urgent ? _onUrgent(theme) : scheme.primary;
    final style = theme.textTheme.bodySmall?.copyWith(
      color: urgent ? _onUrgent(theme) : scheme.onSurface,
      fontWeight: urgent || _open ? FontWeight.w600 : null,
    );
    final label = shown.length == 1 ? '1 faction headline' : '${shown.length} faction headlines';
    return Material(
      color: scheme.surfaceContainerLow,
      child: Container(
        decoration: BoxDecoration(
          border: Border(bottom: BorderSide(color: scheme.outlineVariant)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            Semantics(
              button: true,
              expanded: _open,
              label: '$label: ${first.text}',
              excludeSemantics: true,
              child: Material(
                color: urgent ? scheme.errorContainer : Colors.transparent,
                child: InkWell(
                  onTap: () => setState(() => _open = !_open),
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(minHeight: 40),
                    child: Padding(
                      padding: const EdgeInsets.only(left: 14, right: 8),
                      child: Row(
                        children: [
                          Icon(urgent ? Icons.priority_high_rounded : Icons.campaign_outlined, size: 18, color: tint),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              _open ? label : first.text,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: style,
                            ),
                          ),
                          if (_left(first, now) case final left? when !_open) ...[
                            const SizedBox(width: 6),
                            Text(left, style: style),
                          ],
                          if (!_open && shown.length > 1) ...[
                            const SizedBox(width: 6),
                            Text('+${shown.length - 1}', style: style),
                          ],
                          Icon(_open ? Icons.expand_less_rounded : Icons.expand_more_rounded, size: 20, color: tint),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
            if (_open)
              for (final h in shown) _line(context, h, now),
          ],
        ),
      ),
    );
  }

  Widget _line(BuildContext context, ChatFactionHeadline h, DateTime now) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final color = h.urgent ? _onUrgent(theme) : scheme.onSurface;
    final small = theme.textTheme.bodySmall;
    final url = h.url;
    final left = _left(h, now);
    return Container(
      margin: const EdgeInsets.fromLTRB(8, 0, 8, 4),
      padding: const EdgeInsets.only(left: 6, top: 4, bottom: 4),
      decoration: BoxDecoration(color: h.urgent ? scheme.errorContainer : null, borderRadius: BorderRadius.circular(8)),
      child: Row(
        children: [
          SizedBox(width: 28, child: h.urgent ? Icon(Icons.priority_high_rounded, size: 18, color: color) : null),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  h.text,
                  style: small?.copyWith(color: color, fontWeight: h.urgent ? FontWeight.w600 : null),
                ),
                if (left != null)
                  Text('Ends in $left', style: small?.copyWith(color: h.urgent ? color : scheme.onSurfaceVariant)),
              ],
            ),
          ),
          if (url != null)
            IconButton(
              tooltip: 'Open link',
              color: color,
              icon: const Icon(Icons.open_in_new_rounded, size: 18),
              onPressed: () {
                final link = ChatLink.parse(url);
                if (link != null) openChatLink(context, link);
              },
            ),
          IconButton(
            tooltip: 'Hide this headline',
            color: color,
            icon: const Icon(Icons.close_rounded, size: 18),
            onPressed: () => ChatScope.read(context).factionHeadlines.close(h.id),
          ),
        ],
      ),
    );
  }

  // Pale red on dark red reads badly
  Color _onUrgent(ThemeData theme) =>
      theme.brightness == Brightness.dark ? Colors.white : theme.colorScheme.onErrorContainer;

  String? _left(ChatFactionHeadline h, DateTime now) =>
      h.countdown ? ChatPlayerCard.span(h.endAt.difference(now)) : null;
}

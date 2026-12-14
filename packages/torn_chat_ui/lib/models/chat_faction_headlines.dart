import 'chat_links.dart';

class ChatFactionHeadline {
  const ChatFactionHeadline({
    required this.id,
    required this.text,
    required this.startAt,
    required this.endAt,
    this.link,
    this.urgent = false,
    this.countdown = false,
  });

  final int id;
  final String text;
  final String? link;
  final bool urgent;
  final DateTime startAt;
  final DateTime endAt;
  final bool countdown;

  bool liveAt(DateTime now) => !now.isBefore(startAt) && now.isBefore(endAt);

  String? get url => tornWebUrl(link);

  /// Null when the answer is unusable
  static List<ChatFactionHeadline>? parse(Map<String, dynamic>? json) {
    final rows = json?['headlines'];
    if (rows is! List) return null;
    DateTime at(Object? seconds) => DateTime.fromMillisecondsSinceEpoch((seconds as int) * 1000);
    return [
      for (final r in rows)
        if (r is Map &&
            r['id'] is int &&
            r['headline'] is String &&
            (r['headline'] as String).trim().isNotEmpty &&
            r['start_at'] is int &&
            r['end_at'] is int)
          ChatFactionHeadline(
            id: r['id'] as int,
            text: (r['headline'] as String).replaceAll(RegExp(r'\s+'), ' ').trim(),
            link: r['link'] is String ? r['link'] as String : null,
            urgent: r['importance'] == 'urgent',
            startAt: at(r['start_at']),
            endAt: at(r['end_at']),
            countdown: r['has_countdown'] == true,
          ),
    ];
  }
}

/// Urgent first, then newest
List<ChatFactionHeadline> chatHeadlinesShown(
  List<ChatFactionHeadline> all, {
  required DateTime now,
  Set<int> closed = const {},
  bool urgentOnly = false,
}) {
  final shown = all.where((h) => h.liveAt(now) && !closed.contains(h.id) && (h.urgent || !urgentOnly)).toList();
  return shown..sort((a, b) {
    if (a.urgent != b.urgent) return a.urgent ? -1 : 1;
    return b.startAt.compareTo(a.startAt);
  });
}

/// Next start or end, null when none
DateTime? chatHeadlinesNextChange(List<ChatFactionHeadline> all, DateTime now) {
  DateTime? next;
  for (final h in all) {
    for (final at in [h.startAt, h.endAt]) {
      if (at.isAfter(now) && (next == null || at.isBefore(next))) next = at;
    }
  }
  return next;
}

/// Wait until a countdown changes text
Duration? chatHeadlinesTick(List<ChatFactionHeadline> shown, DateTime now) {
  Duration? wait;
  for (final h in shown) {
    final left = h.endAt.difference(now);
    if (!h.countdown || left <= Duration.zero) continue;
    final next = left.inSeconds < 60 ? const Duration(seconds: 1) : Duration(seconds: left.inSeconds % 60 + 1);
    if (wait == null || next < wait) wait = next;
  }
  return wait;
}

/// Forgets closed ids Torn no longer sends
Set<int> chatHeadlinesClosedKept(Set<int> closed, List<ChatFactionHeadline> all) => {
  for (final h in all)
    if (closed.contains(h.id)) h.id,
};

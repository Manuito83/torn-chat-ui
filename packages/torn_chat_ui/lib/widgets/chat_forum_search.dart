import 'package:material_ui/material_ui.dart';

import '../models/chat_forum.dart';
import '../models/chat_forum_search.dart';
import '../models/chat_links.dart';
import '../models/chat_models.dart';
import '../models/chat_money.dart';
import 'chat_forum_reader.dart';
import 'chat_scope.dart';

Future<void> showChatForumSearch(
  BuildContext context, {
  String text = '',
  int? author,
  String? authorName,
  ValueChanged<String>? onInsert,
}) {
  ChatScope.read(context).statsHost.countStat(author == null ? 'forum_search' : 'forum_posts');
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    builder: (_) => ChatForumSearchSheet(text: text, author: author, authorName: authorName, onInsert: onInsert),
  );
}

class ChatForumSearchSheet extends StatefulWidget {
  const ChatForumSearchSheet({super.key, this.text = '', this.author, this.authorName, this.onInsert});

  final String text;
  final int? author;
  final String? authorName;

  /// Null hides the add link button
  final ValueChanged<String>? onInsert;

  @override
  State<ChatForumSearchSheet> createState() => _ChatForumSearchSheetState();
}

class _ChatForumSearchSheetState extends State<ChatForumSearchSheet> {
  late final TextEditingController _text = TextEditingController(text: widget.text);
  final FocusNode _focus = FocusNode();
  List<ChatForumHit> _hits = const [];
  Map<String, String>? _query;
  String? _next;
  int? _total;
  bool _loading = false;
  bool _failed = false;
  bool _limited = false;
  bool _searched = false;
  int _run = 0;

  @override
  void initState() {
    super.initState();
    if (ChatForumSearch.query(text: widget.text, author: widget.author) != null) {
      _search();
    } else {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _focus.requestFocus();
      });
    }
  }

  @override
  void dispose() {
    _text.dispose();
    _focus.dispose();
    super.dispose();
  }

  Future<void> _search({bool more = false}) async {
    final last = _query;
    final next = _next;
    final query = more
        ? (last == null || next == null ? null : {...last, 'cursor': next})
        : ChatForumSearch.query(text: _text.text, author: widget.author);
    if (query == null) return;
    if (!more) _query = query;
    final run = ++_run;
    setState(() {
      _loading = true;
      _failed = false;
      _limited = false;
      if (!more) {
        _hits = const [];
        _next = null;
        _total = null;
      }
    });
    final result = await ChatScope.read(context).previews.forumSearch(query);
    if (!mounted || run != _run) return;
    final page = result.page;
    setState(() {
      _loading = false;
      _searched = true;
      if (page == null) {
        _limited = result.errorId == ChatForumSearch.rateLimited;
        _failed = !_limited;
        return;
      }
      _hits = more ? ChatForumSearch.merge(_hits, page.hits) : page.hits;
      _next = page.hits.isEmpty ? null : page.next;
      _total = page.total ?? _total;
    });
  }

  void _open(ChatForumHit hit) {
    final link = ChatLink.parse(ChatForum.webLink(hit.threadId, forum: hit.forumId));
    if (link != null) showChatForumReader(context, link);
  }

  void _insert(ChatForumHit hit) {
    widget.onInsert?.call(ChatForum.webLink(hit.threadId, forum: hit.forumId, to: hit.post.id));
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final small = theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant);
    final found = _hits.firstOrNull?.post.author ?? '';
    final name = found.isEmpty ? widget.authorName : found;
    final title = widget.author == null ? 'Forum search' : 'Forum posts${name == null ? '' : ' by $name'}';
    final now = DateTime.now();
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SizedBox(
        height: MediaQuery.sizeOf(context).height * 0.8,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 4),
              child: Row(
                children: [
                  Expanded(child: Text(title, style: theme.textTheme.titleMedium)),
                  if (_total case final total? when _hits.isNotEmpty)
                    Text(total == 1 ? '1 post' : '${chatCount(total)} posts', style: small),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: TextField(
                controller: _text,
                focusNode: _focus,
                textInputAction: TextInputAction.search,
                onSubmitted: (_) => _search(),
                decoration: InputDecoration(
                  hintText: widget.author == null ? 'Words, +must, -not, "a phrase"' : 'Filter their posts',
                  isDense: true,
                  suffixIcon: IconButton(tooltip: 'Search', icon: const Icon(Icons.search_rounded), onPressed: _search),
                ),
              ),
            ),
            SizedBox(height: 2, child: _loading && _hits.isEmpty ? const LinearProgressIndicator(minHeight: 2) : null),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.only(bottom: 16),
                children: [
                  for (final hit in _hits)
                    ListTile(
                      isThreeLine: true,
                      title: Text(
                        hit.threadTitle.isEmpty ? 'Thread ${hit.threadId}' : hit.threadTitle,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                      subtitle: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            [
                              if (hit.post.author.isNotEmpty && widget.author == null) hit.post.author,
                              switch (ChatLastAction.ago(hit.post.createdAt, now)) {
                                null => 'just now',
                                final ago => '$ago ago',
                              },
                              if (hit.isTopic) 'first post',
                            ].join(' - '),
                            style: small,
                          ),
                          if (hit.snippet() case final text when text.isNotEmpty)
                            Text(text, maxLines: 3, overflow: TextOverflow.ellipsis),
                        ],
                      ),
                      onTap: () => _open(hit),
                      trailing: widget.onInsert == null
                          ? null
                          : IconButton(
                              tooltip: 'Add link to message',
                              icon: const Icon(Icons.add_link_rounded),
                              onPressed: () => _insert(hit),
                            ),
                    ),
                  if (_limited)
                    _note(small, 'Too many forum searches, try again in a minute')
                  else if (_failed)
                    _note(small, "Couldn't search the forum", retry: () => _search(more: _hits.isNotEmpty))
                  else if (_loading && _hits.isNotEmpty)
                    const Padding(
                      padding: EdgeInsets.all(12),
                      child: Center(
                        child: SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2)),
                      ),
                    )
                  else if (_next != null)
                    Center(
                      child: TextButton(onPressed: () => _search(more: true), child: const Text('Load more')),
                    )
                  else if (_searched && _hits.isEmpty)
                    _note(small, 'No posts found'),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _note(TextStyle? style, String text, {VoidCallback? retry}) => Padding(
    padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
    child: Row(
      children: [
        Flexible(child: Text(text, style: style)),
        if (retry != null) TextButton(onPressed: retry, child: const Text('Retry')),
      ],
    ),
  );
}

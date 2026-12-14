import 'chat_forum.dart';

class ChatForumHit {
  const ChatForumHit({
    required this.post,
    required this.threadId,
    required this.forumId,
    required this.threadTitle,
    required this.isTopic,
  });

  final ChatForumPost post;
  final int threadId;
  final int? forumId;
  final String threadTitle;
  final bool isTopic;

  static ChatForumHit? fromJson(Object? json) {
    final post = ChatForumPost.fromJson(json);
    if (post == null || json is! Map || json['thread_id'] is! int) return null;
    return ChatForumHit(
      post: post,
      threadId: json['thread_id'] as int,
      forumId: json['forum_id'] is int ? json['forum_id'] as int : null,
      threadTitle: json['thread_title'] is String ? (json['thread_title'] as String).trim() : '',
      isTopic: json['is_topic'] == true,
    );
  }

  /// One line, cut at a word
  String snippet([int max = 160]) {
    final flat = post.content.replaceAll(RegExp(r'\s+'), ' ').trim();
    if (flat.length <= max) return flat;
    final cut = flat.lastIndexOf(' ', max);
    return '${flat.substring(0, cut > max ~/ 2 ? cut : max)}...';
  }
}

class ChatForumSearchPage {
  const ChatForumSearchPage(this.hits, {this.next, this.total});

  final List<ChatForumHit> hits;
  final String? next;
  final int? total;

  /// Null without a results list
  static ChatForumSearchPage? fromJson(Object? json) {
    final list = chatForumRows(json, 'search');
    if (list == null) return null;
    return ChatForumSearchPage(
      list.rows.map(ChatForumHit.fromJson).whereType<ChatForumHit>().toList(),
      next: _cursorOf(list.next),
      total: list.total,
    );
  }

  static String? _cursorOf(String? link) {
    final cursor = link == null ? null : Uri.tryParse(link)?.queryParameters['cursor'];
    return cursor == null || cursor.isEmpty ? null : cursor;
  }
}

class ChatForumSearch {
  ChatForumSearch._();

  static const int rateLimited = 5;

  /// Null without text or author
  static Map<String, String>? query({String text = '', int? author}) {
    final name = text.trim();
    if (name.isEmpty && author == null) return null;
    return {if (name.isNotEmpty) 'name': name, if (author != null) 'target': '$author'};
  }

  /// Later pages may repeat a post
  static List<ChatForumHit> merge(List<ChatForumHit> shown, List<ChatForumHit> more) {
    final ids = {for (final h in shown) h.post.id};
    return [...shown, ...more.where((h) => ids.add(h.post.id))];
  }
}

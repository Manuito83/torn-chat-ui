import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import '../models/chat_youtube.dart';
import 'chat_link_widgets.dart';
import 'chat_scope.dart';
import 'package:url_launcher/url_launcher.dart';

Future<void> openInYoutube(String url) async {
  final windows = chatRuntime().windows;
  windows.playingVideo.value = null;
  try {
    if (await launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication)) return;
  } catch (_) {}
  await windows.openLink(url);
}

/// Player plus its title and buttons
class ChatYoutubeInline extends StatelessWidget {
  const ChatYoutubeInline({
    super.key,
    required this.videoId,
    required this.url,
    required this.title,
    required this.color,
  });

  final String videoId;
  final String url;
  final String title;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return ChatInsertFrame(
      color: color,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 320),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            AspectRatio(
              aspectRatio: 16 / 9,
              child: ChatYoutubePlayer(key: ValueKey(videoId), videoId: videoId, url: url),
            ),
            Row(
              children: [
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.only(left: 8),
                    child: Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodySmall?.copyWith(color: color),
                    ),
                  ),
                ),
                IconButton(
                  tooltip: 'Open in YouTube',
                  icon: const Icon(Icons.open_in_new_rounded, size: 18),
                  onPressed: () => openInYoutube(url),
                ),
                IconButton(
                  tooltip: 'Stop the video',
                  icon: const Icon(Icons.close_rounded, size: 18),
                  onPressed: () => ChatScope.read(context).windows.playingVideo.value = null,
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class ChatYoutubePlayer extends StatefulWidget {
  const ChatYoutubePlayer({super.key, required this.videoId, required this.url});

  final String videoId;
  final String url;

  @override
  State<ChatYoutubePlayer> createState() => _ChatYoutubePlayerState();
}

class _ChatYoutubePlayerState extends State<ChatYoutubePlayer> with WidgetsBindingObserver {
  late final InAppWebViewSettings _settings;
  Timer? _timeout;
  ValueListenable<bool>? _pip;
  bool _failed = false;
  late final ChatRuntime _runtime;

  @override
  void initState() {
    super.initState();
    _runtime = ChatScope.read(context);
    final config = _runtime.platformHost.webViewConfigOf(context);
    _settings = InAppWebViewSettings(
      mediaPlaybackRequiresUserGesture: false,
      allowsInlineMediaPlayback: true,
      transparentBackground: true,
      supportZoom: false,
      useShouldOverrideUrlLoading: true,
      javaScriptBridgeForMainFrameOnly: true,
      hardwareAcceleration: config.hardwareAcceleration,
      isInspectable: kDebugMode || config.remoteDebugging,
      // Never take the app down
      useOnRenderProcessGone: true,
    );
    _timeout = Timer(const Duration(seconds: 20), _fail);
    WidgetsBinding.instance.addObserver(this);
    _pip = _runtime.platformHost.inPip?..addListener(_onPip);
  }

  void _onPip() {
    if (_pip?.value ?? false) _runtime.windows.playingVideo.value = null;
  }

  @override
  void dispose() {
    _timeout?.cancel();
    _pip?.removeListener(_onPip);
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused || state == AppLifecycleState.hidden) {
      _runtime.windows.playingVideo.value = null;
    }
  }

  void _fail() {
    _timeout?.cancel();
    if (mounted && !_failed) setState(() => _failed = true);
  }

  void _onPlayer(List<dynamic> args) {
    final message = args.isEmpty ? null : args.first;
    if (message is! Map) return;
    if (message['state'] == 'ready') _timeout?.cancel();
    if (message['state'] == 'error') _fail();
  }

  NavigationActionPolicy _navigate(NavigationAction action) {
    final url = action.request.url;
    if (!action.isForMainFrame || url == null || url.scheme == 'about') return NavigationActionPolicy.ALLOW;
    if (url.toString().replaceFirst(RegExp(r'/$'), '') == ChatYoutube.origin) return NavigationActionPolicy.ALLOW;
    openInYoutube(url.scheme.startsWith('http') ? url.toString() : widget.url);
    return NavigationActionPolicy.CANCEL;
  }

  @override
  Widget build(BuildContext context) {
    if (_failed) return _error(context);
    return InAppWebView(
      initialData: InAppWebViewInitialData(data: ChatYoutube.page(widget.videoId), baseUrl: WebUri(ChatYoutube.origin)),
      initialSettings: _settings,
      onWebViewCreated: (c) => c.addJavaScriptHandler(handlerName: 'pdaYoutube', callback: _onPlayer),
      shouldOverrideUrlLoading: (_, action) async => _navigate(action),
      onWebContentProcessDidTerminate: (_) => _fail(),
      onRenderProcessGone: (_, _) => _fail(),
    );
  }

  Widget _error(BuildContext context) {
    final theme = Theme.of(context);
    return ColoredBox(
      color: Colors.black,
      child: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text("This video can't play here", style: theme.textTheme.bodyMedium?.copyWith(color: Colors.white)),
            TextButton.icon(
              onPressed: () => openInYoutube(widget.url),
              icon: const Icon(Icons.open_in_new_rounded, size: 18),
              label: const Text('Open in YouTube'),
              style: TextButton.styleFrom(foregroundColor: Colors.white),
            ),
          ],
        ),
      ),
    );
  }
}

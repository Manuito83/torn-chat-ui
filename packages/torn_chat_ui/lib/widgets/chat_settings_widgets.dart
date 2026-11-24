import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import '../providers/chat_prefs.dart';
import 'chat_help.dart';
import 'chat_scope.dart';

class ChatSettingsText extends StatelessWidget {
  const ChatSettingsText(this.text, {super.key, this.style}) : _hint = false;

  const ChatSettingsText.hint(this.text, {super.key}) : style = null, _hint = true;

  final String text;
  final TextStyle? style;
  final bool _hint;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final look = _hint ? theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant) : style;
    return Semantics(container: true, child: Text(text, style: look));
  }
}

class ChatSettingsTile extends StatelessWidget {
  const ChatSettingsTile({super.key, required this.title, this.subtitle, required this.control});

  final String title;
  final String? subtitle;
  final Widget Function(bool below) control;

  @override
  Widget build(BuildContext context) {
    final text = subtitle == null ? null : Text(subtitle!);
    if (!chatLargeText(MediaQuery.textScalerOf(context))) {
      return ListTile(title: Text(title), subtitle: text, trailing: control(false));
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        ListTile(title: Text(title), subtitle: text),
        Padding(padding: const EdgeInsets.fromLTRB(16, 0, 16, 8), child: control(true)),
      ],
    );
  }
}

class ChatLauncherPicker extends StatelessWidget {
  const ChatLauncherPicker({super.key});

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: ChatScope.of(context).prefs,
    builder: (context, _) {
      const labels = {
        ChatLauncher.bubble: 'Bubble',
        ChatLauncher.browser: 'Browser',
        ChatLauncher.menuHeader: 'Menu header',
        ChatLauncher.menuBar: 'Menu bar',
      };
      final prefs = ChatScope.of(context).prefs;
      final offered = prefs.launchers;
      final inUse = prefs.launcher;
      final options = [
        for (final e in labels.entries)
          if (offered.contains(e.key)) (e.key, e.value),
      ];
      // Four do not fit in one row
      final rows = [for (var i = 0; i < options.length; i += 2) options.sublist(i, math.min(i + 2, options.length))];
      return Column(
        spacing: 8,
        children: [
          for (final row in rows)
            SizedBox(
              width: double.infinity,
              child: SegmentedButton<ChatLauncher>(
                showSelectedIcon: false,
                emptySelectionAllowed: true,
                style: const ButtonStyle(padding: WidgetStatePropertyAll(EdgeInsets.symmetric(horizontal: 4))),
                segments: [for (final (value, label) in row) ButtonSegment(value: value, label: Text(label))],
                selected: {inUse}.intersection({for (final (value, _) in row) value}),
                onSelectionChanged: (v) {
                  if (v.isNotEmpty) ChatScope.read(context).prefs.setLauncher(v.first);
                },
              ),
            ),
        ],
      );
    },
  );
}

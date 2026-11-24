import 'package:material_ui/material_ui.dart';
import '../../providers/chat_prefs.dart';
import '../../widgets/chat_alerts_widgets.dart';
import '../../widgets/chat_scope.dart';
import '../../widgets/chat_settings_widgets.dart';
import 'chat_settings_subpage.dart';

class ChatLauncherSettingsPage extends StatelessWidget {
  const ChatLauncherSettingsPage({super.key});

  @override
  Widget build(BuildContext context) {
    return ChatSettingsSubpage(
      title: 'Chat button',
      description: 'Where the chat button lives, with your unread count',
      builder: (context) {
        final chat = ChatScope.of(context);
        final prefs = chat.prefs;
        final openIconMenu = chat.slots.onOpenAppIconMenu?.call(context);
        final app = chat.platformHost.appName;
        return [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 6),
            child: Column(
              children: [
                if (chat.slots.diagramBuilder case final diagram?) ...[
                  KeyedSubtree(
                    key: ValueKey(prefs.launcher),
                    child: diagram(context, [
                      switch (prefs.launcher) {
                        ChatLauncher.bubble => 'chatBubble',
                        ChatLauncher.browser => 'chatBrowser',
                        ChatLauncher.menuHeader => 'chatDrawer',
                        ChatLauncher.menuBar => 'chatMenuBar',
                      },
                    ], showCaption: true),
                  ),
                  const SizedBox(height: 12),
                ],
                const ChatLauncherPicker(),
              ],
            ),
          ),
          ChatSettingsNote(
            'Tap it to open ${prefs.launcherTap == ChatLauncherTap.full ? 'the full chat' : 'a chat window'}, '
            'long press it for Window, Full chat and Chat settings',
          ),
          const ListTile(title: Text('Tapping the button opens')),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: SizedBox(
              width: double.infinity,
              child: SegmentedButton<ChatLauncherTap>(
                showSelectedIcon: false,
                segments: const [
                  ButtonSegment(value: ChatLauncherTap.full, label: Text('Full chat')),
                  ButtonSegment(value: ChatLauncherTap.window, label: Text('Window')),
                ],
                selected: {prefs.launcherTap},
                onSelectionChanged: (v) => prefs.setLauncherTap(v.first),
              ),
            ),
          ),
          if (prefs.launcher != ChatLauncher.bubble)
            SwitchListTile(
              title: const Text('Minimize chats to small bubbles'),
              subtitle: const Text('One bubble per chat, tap it to bring the chat back. Off, windows only close'),
              value: prefs.miniBubbles,
              onChanged: prefs.setMiniBubbles,
            ),
          SwitchListTile(
            title: const Text('Reopen chats as I left them'),
            subtitle: const Text('Windows and the full chat you had open come back after a restart'),
            value: prefs.reopenChats,
            onChanged: prefs.setReopenChats,
          ),
          if (openIconMenu != null)
            ListTile(
              title: const Text('App icon menu'),
              subtitle: Text('Pick what a long press on the $app icon shows'),
              trailing: const Icon(Icons.chevron_right_rounded),
              onTap: openIconMenu,
            ),
          ListTile(
            title: const Text('Chat icon on Torn profiles'),
            subtitle: Text(
              prefs.profileIcon == ChatProfileIcon.pda
                  ? 'Opens a private chat window in $app'
                  : 'Opens the chat on Torn\'s own page',
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: SizedBox(
              width: double.infinity,
              child: SegmentedButton<ChatProfileIcon>(
                showSelectedIcon: false,
                segments: [
                  ButtonSegment(value: ChatProfileIcon.pda, label: Text(app)),
                  const ButtonSegment(value: ChatProfileIcon.torn, label: Text('Torn')),
                ],
                selected: {prefs.profileIcon},
                onSelectionChanged: (v) => prefs.setProfileIcon(v.first),
              ),
            ),
          ),
          if (prefs.launcher == ChatLauncher.bubble) ...const [
            ChatGlowSettings(),
            ChatSettingsNote('Same as ticker follows the ticker levels in Alerts'),
          ],
        ];
      },
    );
  }
}

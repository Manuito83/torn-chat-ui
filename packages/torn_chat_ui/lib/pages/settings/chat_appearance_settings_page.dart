import 'package:material_ui/material_ui.dart';
import '../../providers/chat_prefs.dart';
import '../../widgets/chat_appearance_widgets.dart';
import '../../widgets/chat_color_widgets.dart';
import '../../widgets/chat_scope.dart';
import '../../widgets/chat_settings_widgets.dart';
import 'chat_settings_subpage.dart';

class ChatAppearanceSettingsPage extends StatelessWidget {
  const ChatAppearanceSettingsPage({super.key});

  @override
  Widget build(BuildContext context) {
    return ChatSettingsSubpage(
      title: 'Appearance',
      builder: (context) {
        final prefs = ChatScope.of(context).prefs;
        final custom = [
          for (final (theme, label) in const [('light', 'Light'), ('dark', 'Dark'), ('extraDark', 'Extra dark')])
            if (!prefs.colorsFor(theme).isEmpty) label,
        ];
        return [
          const ChatAppearanceSettings(),
          ChatSettingsTile(
            title: 'Chat times',
            subtitle: 'Messages, chat list and reminders. 12 or 24 hours as in the app settings',
            control: (below) => DropdownButton<ChatTimes>(
              isExpanded: below,
              value: prefs.chatTimes,
              underline: const SizedBox.shrink(),
              items: const [
                DropdownMenuItem(value: ChatTimes.app, child: Text('As in app settings')),
                DropdownMenuItem(value: ChatTimes.tct, child: Text('Torn City Time (TCT)')),
                DropdownMenuItem(value: ChatTimes.local, child: Text('Local time')),
              ],
              onChanged: (v) => prefs.setChatTimes(v!),
            ),
          ),
          ChatSettingsTile(
            title: 'Chat animations',
            subtitle: 'How new messages and the chat list move. Off with reduced motion',
            control: (below) => DropdownButton<ChatAnimations>(
              isExpanded: below,
              value: prefs.animations,
              underline: const SizedBox.shrink(),
              items: const [
                DropdownMenuItem(value: ChatAnimations.quick, child: Text('Quick')),
                DropdownMenuItem(value: ChatAnimations.smooth, child: Text('Smooth')),
                DropdownMenuItem(value: ChatAnimations.verySmooth, child: Text('Very smooth')),
              ],
              onChanged: (v) => prefs.setAnimations(v!),
            ),
          ),
          ChatSettingsLink(
            leading: const Icon(Icons.palette_rounded),
            title: 'Colors',
            subtitle: custom.isEmpty ? 'Default' : 'Custom in ${custom.join(', ')}',
            page: ChatSettingsSubpage(
              title: 'Colors',
              description: 'One set per app theme',
              builder: (_) => const [ChatColorSettings()],
            ),
          ),
        ];
      },
    );
  }
}

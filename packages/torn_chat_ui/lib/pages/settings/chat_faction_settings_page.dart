import 'package:material_ui/material_ui.dart';
import '../../widgets/chat_faction_events_widgets.dart';
import '../../widgets/chat_scope.dart';
import 'chat_settings_subpage.dart';

class ChatFactionSettingsPage extends StatelessWidget {
  const ChatFactionSettingsPage({super.key});

  @override
  Widget build(BuildContext context) {
    return ChatSettingsSubpage(
      title: 'Faction room',
      description: 'Enemy chain, who is online, events and the chain and war summaries call the API',
      builder: (context) {
        final chat = ChatScope.of(context);
        final prefs = chat.prefs;
        return [
          ...?chat.slots.factionOpsSettingsBuilder?.call(context),
          SwitchListTile(
            title: const Text("I'm a banker"),
            subtitle: const Text('Money requests from other members get a button that opens the vault page filled in'),
            value: prefs.factionBanker,
            onChanged: prefs.setFactionBanker,
          ),
          ChatFactionEventsSetting(prefs: prefs),
          ListenableBuilder(
            listenable: chat.factionHeadlines,
            builder: (context, _) => SwitchListTile(
              title: const Text('Faction headlines'),
              subtitle: Text(
                chat.factionHeadlines.denied
                    ? 'Your API key cannot read faction headlines. Give it faction access, then turn this off and on'
                    : "Your faction's announcements above the chat. Needs faction API access",
              ),
              value: prefs.factionHeadlines,
              onChanged: prefs.setFactionHeadlines,
            ),
          ),
          if (prefs.factionHeadlines)
            SwitchListTile(
              title: const Text('Only urgent headlines'),
              subtitle: const Text('Hide the normal ones. With no urgent headline, the line stays hidden'),
              value: prefs.headlinesUrgentOnly,
              onChanged: prefs.setHeadlinesUrgentOnly,
            ),
        ];
      },
    );
  }
}

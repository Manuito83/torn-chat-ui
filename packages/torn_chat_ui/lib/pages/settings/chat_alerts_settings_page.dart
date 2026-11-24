import 'package:material_ui/material_ui.dart';
import '../../widgets/chat_alert_row.dart';
import '../../widgets/chat_alerts_widgets.dart';
import '../../widgets/chat_scope.dart';
import 'chat_settings_subpage.dart';

class ChatAlertsSettingsPage extends StatelessWidget {
  const ChatAlertsSettingsPage({super.key});

  @override
  Widget build(BuildContext context) {
    return ChatSettingsSubpage(
      title: 'Alerts',
      builder: (context) {
        final chat = ChatScope.of(context);
        final prefs = chat.prefs;
        final openAlerts = chat.slots.onOpenAppAlerts;
        final highlightPath = chat.platformHost.highlightSettingsPath;
        final words = prefs.browserWords;
        final alerting = words.where(prefs.alertWords.contains).length;
        final seconds = prefs.tickerSeconds == 0 ? 'until dismissed' : '${prefs.tickerSeconds} s';
        return [
          const ChatSettingsHeading('Phone'),
          AlertRow(
            title: 'DM notifications',
            subtitle: alertDmPushText,
            value: prefs.dmPush,
            onChanged: prefs.setDmPush,
          ),
          if (openAlerts != null) ...[
            const ChatSettingsNote('Same switch as in Alerts'),
            Align(
              alignment: Alignment.centerLeft,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 8),
                child: TextButton(onPressed: openAlerts, child: const Text('Open Alerts')),
              ),
            ),
          ],
          const ChatSettingsHeading('While the app is open'),
          const ChatAlertSettings(),
          ChatSettingsLink(
            leading: const Icon(Icons.subtitles_rounded),
            title: 'Ticker',
            subtitle: prefs.ticker
                ? '${prefs.tickerTop ? 'Top' : 'Bottom'} - $seconds - ${prefs.tickerMax} at a time'
                : 'Off',
            page: ChatSettingsSubpage(title: 'Ticker', builder: (_) => const [ChatTickerSettings()]),
          ),
          ChatSettingsLink(
            leading: const Icon(Icons.highlight_rounded),
            title: 'Highlight words',
            subtitle: words.isEmpty
                ? 'None'
                : '${words.length} ${words.length == 1 ? 'word' : 'words'}, $alerting alerting',
            page: ChatSettingsSubpage(
              title: 'Highlight words',
              description:
                  '${highlightPath == null ? 'Words that highlight in the chat' : 'Same list as $highlightPath'}. '
                  'The bell alerts only in chats set to Everything',
              builder: (_) => const [ChatHighlightWords()],
            ),
          ),
          const ChatSettingsNote('Each chat has its own level, mute and sound: long press it in the chat list'),
        ];
      },
    );
  }
}

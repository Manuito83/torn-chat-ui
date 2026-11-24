import 'package:material_ui/material_ui.dart';
import '../models/chat_time.dart';
import '../providers/chat_backup.dart';
import '../providers/chat_prefs.dart';
import '../widgets/chat_alias_widgets.dart';
import '../widgets/chat_intro_sheet.dart';
import '../widgets/chat_reminder_widgets.dart';
import '../widgets/chat_scope.dart';
import '../widgets/chat_toast.dart';
import '../widgets/chat_widgets.dart';
import 'settings/chat_alerts_settings_page.dart';
import 'settings/chat_appearance_settings_page.dart';
import 'settings/chat_faction_settings_page.dart';
import 'settings/chat_launcher_settings_page.dart';
import 'settings/chat_messages_settings_page.dart';
import 'settings/chat_people_settings_page.dart';
import 'settings/chat_rooms_settings_page.dart';
import 'settings/chat_settings_subpage.dart';
import 'settings/chat_upload_settings_page.dart';
import 'settings/chat_writing_settings_page.dart';

Future<void> showChatSettings(NavigatorState navigator, {bool alerts = false, bool imageUpload = false}) {
  final opened = navigator.push(ChatSettingsRoute(const ChatSettingsPage()));
  if (alerts) navigator.push(ChatSettingsRoute(const ChatAlertsSettingsPage()));
  if (imageUpload) navigator.push(ChatSettingsRoute(const ChatUploadSettingsPage()));
  return opened;
}

/// From any page, above the chat windows
Future<void> showChatSettingsFrom(BuildContext context, {bool alerts = false}) => showChatSettings(
  ChatScope.read(context).windows.navigatorKey?.currentState ?? Navigator.of(context),
  alerts: alerts,
);

class ChatSettingsPage extends StatelessWidget {
  const ChatSettingsPage({super.key});

  String _alertsSummary(ChatPrefs prefs, ChatClock clock) {
    return [
      prefs.mentions ? 'Mentions on' : 'Mentions off',
      prefs.ticker ? 'Ticker ${prefs.tickerTop ? 'top' : 'bottom'}' : 'Ticker off',
      if (prefs.quietHours && prefs.alertNotify) 'Quiet ${clock.minutesClock(prefs.quietFrom)} to ${clock.minutesClock(prefs.quietTo)}',
    ].join(' - ');
  }

  String? _import(ChatRuntime chat, String text, bool replace) {
    final ChatBackup backup;
    try {
      backup = ChatBackup.parse(text, app: chat.platformHost.appName);
    } on FormatException catch (e) {
      return e.message;
    }
    chat.prefs.applyBackup(backup, replace: replace);
    if (replace && backup.inAppEnabled != null && backup.inAppEnabled != chat.prefs.inAppEnabled) {
      chat.session.setEnabled(backup.inAppEnabled!);
    }
    chat.slots.onBackupApplied?.call(replace ? backup.appIconMenu : null);
    chatToast('Chat settings imported', seconds: 2);
    return null;
  }

  @override
  Widget build(BuildContext context) {
    return ChatSettingsSubpage(
      title: 'Chat settings',
      builder: (context) {
        final chat = ChatScope.of(context);
        final prefs = chat.prefs;
        return [
          SwitchListTile(
            title: const Text('In-app chat'),
            subtitle: Text('Read and write Torn chat inside ${chat.platformHost.appName}'),
            value: prefs.inAppEnabled,
            onChanged: chat.session.setEnabled,
          ),
          if (chat.session.compiled) const ChatHideWebChatTile(title: 'Hide Torn\'s web chat in browser tabs'),
          const SizedBox(height: 8),
          ChatSettingsLink(
            leading: const Icon(Icons.ads_click_rounded),
            title: 'Chat button',
            subtitle: switch (prefs.launcher) {
              ChatLauncher.bubble => 'Bubble',
              ChatLauncher.browser => 'Browser',
              ChatLauncher.menuHeader => 'Menu header',
              ChatLauncher.menuBar => 'Menu bar',
            },
            page: const ChatLauncherSettingsPage(),
          ),
          ChatSettingsLink(
            leading: const Icon(Icons.notifications_rounded),
            title: 'Alerts',
            subtitle: _alertsSummary(prefs, chatClockOf(context)),
            page: const ChatAlertsSettingsPage(),
          ),
          const ChatSettingsLink(
            leading: Icon(Icons.view_agenda_rounded),
            title: 'Rooms',
            subtitle: 'Placement, live or frozen, unread',
            page: ChatRoomsSettingsPage(),
          ),
          const ChatSettingsLink(
            leading: Icon(Icons.text_fields_rounded),
            title: 'Appearance',
            subtitle: 'Bubbles, text size, colors',
            page: ChatAppearanceSettingsPage(),
          ),
          const ChatSettingsLink(
            leading: Icon(Icons.perm_media_rounded),
            title: 'Messages & links',
            subtitle: 'Images, previews, prices, translate',
            page: ChatMessagesSettingsPage(),
          ),
          const ChatSettingsLink(
            leading: Icon(Icons.edit_note_rounded),
            title: 'Writing & actions',
            subtitle: 'Quick actions, replies, long press',
            page: ChatWritingSettingsPage(),
          ),
          ChatSettingsLink(
            leading: const Icon(Icons.badge_rounded),
            title: 'People',
            subtitle: '${prefs.people.length} customized - ${prefs.ignored.length} ignored',
            page: const ChatPeopleSettingsPage(),
          ),
          const ChatSettingsLink(
            leading: Icon(Icons.shield_rounded),
            title: 'Faction room',
            subtitle: 'Chain, war, events',
            page: ChatFactionSettingsPage(),
          ),
          const ChatSettingsHeading('More'),
          ListTile(
            leading: const Icon(Icons.lightbulb_outline_rounded),
            title: const Text('How the chat works'),
            subtitle: const Text('The bubble, the chat icon and where things are'),
            onTap: () => showChatIntro(context, always: true),
          ),
          ListTile(
            leading: const Icon(Icons.alarm_rounded),
            title: const Text('Reminders'),
            subtitle: Text('${prefs.pendingReminders.length} pending'),
            onTap: () => showChatRemindersList(context),
          ),
          ListTile(
            leading: const Icon(Icons.settings_backup_restore_rounded),
            title: const Text('Back up chat settings'),
            subtitle: const Text('Move your nicknames, notes, colors and preferences to another device'),
            trailing: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                ChatExportMenu(
                  tooltip: 'Export chat settings',
                  text: () =>
                      ChatBackup.export(prefs, DateTime.now(), appIconMenu: chat.slots.exportAppIconMenu?.call()),
                  copied: 'Chat settings copied',
                ),
                IconButton(
                  tooltip: 'Import chat settings',
                  icon: const Icon(Icons.download_rounded),
                  onPressed: () => showDialog<void>(
                    context: context,
                    builder: (_) => ChatImportDialog(
                      title: 'Import chat settings',
                      hint:
                          'Paste the exported text or pick a file. Merge keeps what you already have and adds the '
                          'rest. Replace overwrites everything with the backup',
                      label: 'Chat settings',
                      actions: [
                        ('Merge', (text) => _import(chat, text, false)),
                        ('Replace', (text) => _import(chat, text, true)),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
          if (chat.slots.testingSettingsPageBuilder case final testing?
              when prefs.testingFor(chat.controller.myUserId)) ...[
            const ChatSettingsHeading('Testing'),
            ChatSettingsLink(
              leading: const Icon(Icons.science_outlined),
              title: 'Faction room tests',
              subtitle: prefs.testFactionRoom == null ? 'Test faction room, simulated chain' : 'Test faction room on',
              page: testing(context),
            ),
          ],
        ];
      },
    );
  }
}

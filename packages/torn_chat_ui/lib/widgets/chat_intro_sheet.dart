import 'package:material_ui/material_ui.dart';
import 'chat_appearance_widgets.dart';
import 'chat_help.dart';
import 'chat_scope.dart';
import 'chat_settings_widgets.dart';

/// Once, unless [always]
Future<void> showChatIntro(BuildContext context, {bool always = false}) async {
  if (!always) {
    final prefs = ChatScope.read(context).prefs;
    if (prefs.introSeen) return;
    prefs.setIntroSeen(true);
  }
  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    builder: (context) => _ChatIntro(welcome: !always),
  );
}

class ChatHideWebChatTile extends StatelessWidget {
  const ChatHideWebChatTile({super.key, required this.title, this.contentPadding});

  final String title;
  final EdgeInsetsGeometry? contentPadding;

  @override
  Widget build(BuildContext context) {
    final host = ChatScope.read(context).platformHost;
    final changes = host.browserSettingsChanges;
    if (changes == null || host.webChatHidden == null) return const SizedBox.shrink();
    return ListenableBuilder(
      listenable: changes,
      builder: (context, _) => SwitchListTile(
        title: Text(title),
        subtitle: Text(
          host.webChatPerTab
              ? 'In all tabs. Each tab\'s chat icon can still bring it back'
              : 'In all tabs. The chat icon can still bring it back',
        ),
        contentPadding: contentPadding,
        value: host.webChatHidden ?? false,
        onChanged: host.setWebChatHidden,
      ),
    );
  }
}

class _ChatIntro extends StatelessWidget {
  const _ChatIntro({required this.welcome});

  final bool welcome;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final small = theme.textTheme.bodyMedium?.copyWith(color: scheme.onSurfaceVariant);
    Widget entry(IconData icon, String title, String text) => Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 40,
            height: 40,
            decoration: BoxDecoration(color: scheme.secondaryContainer, shape: BoxShape.circle),
            child: Icon(icon, size: 22, color: scheme.onSecondaryContainer),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: theme.textTheme.titleSmall),
                const SizedBox(height: 2),
                Text(text, style: small),
              ],
            ),
          ),
        ],
      ),
    );
    final needs = welcome ? const <ChatNeed>{} : chatNeedsOf(context);
    Widget access() => Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.symmetric(horizontal: 12),
      decoration: BoxDecoration(
        color: scheme.secondaryContainer.withValues(alpha: 0.35),
        border: Border.all(color: scheme.secondary),
        borderRadius: BorderRadius.circular(12),
      ),
      child: ExpansionTile(
        leading: const Icon(Icons.accessibility_new_rounded),
        title: Text(ChatHelpGroup.accessibility.title, style: theme.textTheme.titleMedium),
        subtitle: Text(chatNeedsText(needs)),
        initiallyExpanded: true,
        tilePadding: EdgeInsets.zero,
        childrenPadding: const EdgeInsets.only(top: 4),
        shape: const Border(),
        collapsedShape: const Border(),
        children: [
          for (final e in chatHelpOf(ChatHelpGroup.accessibility, needs)) ...[
            entry(e.icon, e.title, e.text),
            if (e.needs.contains(ChatNeed.largeText) && needs.contains(ChatNeed.largeText))
              const Padding(padding: EdgeInsets.only(bottom: 12), child: ChatTextSizeSetting()),
          ],
        ],
      ),
    );
    return SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(20, 0, 20, 16 + MediaQuery.viewPaddingOf(context).bottom),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('In-app chat', style: theme.textTheme.titleLarge),
          const SizedBox(height: 4),
          Text('Read and write Torn chat without its panel', style: small),
          const SizedBox(height: 2),
          Text('It needs a Torn page open in the browser', style: small),
          const SizedBox(height: 18),
          if (welcome)
            for (final e in chatHelpShown().where((e) => e.spots.contains(ChatHelpSpot.intro)))
              entry(e.icon, e.title, e.text)
          else ...[
            for (final group in chatHelpGroupsOf(needs))
              if (needs.isNotEmpty && group == ChatHelpGroup.accessibility)
                access()
              else
                ExpansionTile(
                  title: Text(group.title, style: theme.textTheme.titleMedium),
                  initiallyExpanded: group == ChatHelpGroup.start,
                  tilePadding: EdgeInsets.zero,
                  childrenPadding: const EdgeInsets.only(top: 4),
                  shape: const Border(),
                  collapsedShape: const Border(),
                  children: [
                    for (final e in chatHelpShown().where((e) => e.group == group)) entry(e.icon, e.title, e.text),
                  ],
                ),
          ],
          if (welcome) ...[
            const ChatHideWebChatTile(title: 'Hide Torn\'s web chat in browser tabs', contentPadding: EdgeInsets.zero),
            ListenableBuilder(
              listenable: ChatScope.of(context).prefs,
              builder: (context, _) => Column(
                children: [
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('Chat button', style: theme.textTheme.bodyLarge),
                        const SizedBox(height: 6),
                        const ChatLauncherPicker(),
                      ],
                    ),
                  ),
                  SwitchListTile(
                    title: const Text('Ticker'),
                    subtitle: const Text('A line for each new message. Tap one to read it'),
                    contentPadding: EdgeInsets.zero,
                    value: ChatScope.of(context).prefs.ticker,
                    onChanged: ChatScope.read(context).prefs.setTicker,
                  ),
                ],
              ),
            ),
          ],
          const SizedBox(height: 4),
          SizedBox(
            width: double.infinity,
            child: FilledButton(onPressed: () => Navigator.pop(context), child: const Text('Got it')),
          ),
        ],
      ),
    );
  }
}

import 'package:material_ui/material_ui.dart';
import '../models/chat_links.dart';
import '../models/chat_models.dart';

class ChatFeatureSlots {
  const ChatFeatureSlots({
    this.factionTitlePillsBuilder,
    this.factionInboxFooterBuilder,
    this.factionTestStripBuilder,
    this.factionRosterActionsBuilder,
    this.activeWarEnemyId,
    this.specialMessageBuilder,
    this.localBannerBuilder,
    this.onDismissRetal,
    this.factionOpsSettingsBuilder,
    this.testingSettingsPageBuilder,
    this.isMapEnabled,
    this.mapLinkCardBuilder,
    this.onOpenMapLink,
    this.pickMapLink,
    this.factionMapBuilder,
    this.scriptLinkCardBuilder,
    this.listInstalledScripts,
    this.listBrowserTabs,
    this.getAppPlayerNote,
    this.onEditAppPlayerNote,
    this.fetchFairFight,
    this.playerFlagsOf,
    this.playerActionChipsBuilder,
    this.onOpenTargetsAndStakeouts,
    this.fetchOwnedItemQuantity,
    this.getOwnedPoints,
    this.onOpenAppIconMenu,
    this.exportAppIconMenu,
    this.onBackupApplied,
    this.onOpenAppAlerts,
    this.diagramBuilder,
    this.appFriendsTabLabel,
    this.watchAppFriends,
  });

  /// Null pills when nothing to show
  final Widget Function(
    BuildContext context,
    String roomId,
    Widget Function(BuildContext context, Widget? pills) builder, {
    bool chainOnly,
  })?
  factionTitlePillsBuilder;
  final Widget Function(BuildContext context)? factionInboxFooterBuilder;
  final Widget Function(BuildContext context, String roomId)? factionTestStripBuilder;
  final List<Widget> Function(BuildContext context, String roomId)? factionRosterActionsBuilder;
  final int? Function(BuildContext context)? activeWarEnemyId;
  final Widget? Function(BuildContext context, ChatMessage message, {required Color foreground, required bool isMine})?
  specialMessageBuilder;
  final Widget? Function(BuildContext context, ChatMessage message)? localBannerBuilder;
  final void Function(String messageId)? onDismissRetal;
  final List<Widget> Function(BuildContext context)? factionOpsSettingsBuilder;
  final WidgetBuilder? testingSettingsPageBuilder;

  final bool Function(BuildContext context)? isMapEnabled;
  final Widget? Function(BuildContext context, ChatLink link, Color color)? mapLinkCardBuilder;
  final Future<void> Function(BuildContext context, ChatLink link)? onOpenMapLink;
  final Future<String?> Function(BuildContext context)? pickMapLink;
  final Widget? Function(BuildContext context, int factionId)? factionMapBuilder;

  final Widget? Function(BuildContext context, ChatLink link, Color color)? scriptLinkCardBuilder;
  final List<({String name, String url})> Function(BuildContext context)? listInstalledScripts;
  final Future<List<({String title, String url})>> Function(BuildContext context)? listBrowserTabs;

  final String? Function(int playerId)? getAppPlayerNote;
  final Future<void> Function(BuildContext context, int playerId, String playerName)? onEditAppPlayerNote;
  final Future<({String text, Color? color})?> Function(BuildContext context, int playerId)? fetchFairFight;
  final ({bool targeted, bool watched}) Function(BuildContext context, int playerId)? playerFlagsOf;
  final List<Widget> Function(BuildContext context, int playerId)? playerActionChipsBuilder;
  final Future<void> Function(BuildContext context, int playerId, String playerName)? onOpenTargetsAndStakeouts;

  /// Stops asking once wanted is false
  final Future<int?> Function(BuildContext context, int itemId, String? itemType, bool Function() wanted)?
  fetchOwnedItemQuantity;
  final int? Function(BuildContext context)? getOwnedPoints;

  final VoidCallback? Function(BuildContext context)? onOpenAppIconMenu;
  final List<String>? Function()? exportAppIconMenu;
  final Future<void> Function(List<String>? slots)? onBackupApplied;
  final VoidCallback? onOpenAppAlerts;

  final Widget Function(BuildContext context, List<String> scenes, {bool showCaption})? diagramBuilder;

  final String? appFriendsTabLabel;
  final List<(ChatUser, ChatPresence?, DateTime?)> Function(BuildContext context, {bool listen})? watchAppFriends;
}

import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart';
import 'package:flutter/services.dart' show TextInputAction;

import '../models/chat_alerts.dart';
import '../models/chat_colors.dart';
import '../models/chat_emoji.dart';
import '../models/chat_filter.dart';
import '../models/chat_item_aliases.dart';
import '../models/chat_models.dart';
import '../models/chat_notepad.dart';
import '../models/chat_person.dart';
import '../models/chat_profile_icon.dart';
import '../models/chat_quick_rows.dart';
import '../models/chat_reminder.dart';
import '../models/chat_room_look.dart';
import '../models/chat_room_roster.dart';
import '../models/chat_rooms.dart';
import '../models/chat_saved.dart';
import '../models/chat_tone.dart';
import 'chat_backup.dart';
import 'chat_image_upload.dart';
import 'chat_prefs_keys.dart';
import 'chat_prefs_store.dart';

export '../models/chat_profile_icon.dart' show ChatProfileIcon;
export 'chat_prefs_keys.dart';

enum ChatGlobalsPlacement { top, mixed, tab }

enum ChatNotificationTap { window, inbox }

enum ChatTickerTap { window, expand }

enum ChatSwipeAction {
  off,
  message,
  profile,
  attack,
  trade,
  bazaar,
  mail;

  static ChatSwipeAction of(String name) => values.firstWhere((a) => a.name == name, orElse: () => message);
}

enum ChatGlowMode { ticker, custom, off }

enum ChatImageAutoLoad { never, torn, always }

enum ChatLauncher {
  bubble,
  browser,
  menuHeader,
  menuBar;

  /// This one if offered, else the bubble
  ChatLauncher among(Set<ChatLauncher> offered) => offered.contains(this) ? this : bubble;
}

enum ChatLauncherTap { full, window }

enum ChatQuickFrom { both, button, commands }

enum ChatTimes { app, tct, local }

enum ChatAnimations { quick, smooth, verySmooth }

enum ChatQuickRow {
  actions('Actions'),
  emoji('Emoji'),
  replies('Replies');

  const ChatQuickRow(this.title);

  final String title;

  static List<ChatQuickRow>? read(List<String> names) {
    final rows = [for (final name in names) ?values.asNameMap()[name]];
    return rows.length == 3 && names.length == 3 ? rows : null;
  }
}

class ChatPrefs extends ChangeNotifier {
  ChatPrefs([ChatPrefsStore? store, Set<ChatLauncher> Function()? offered, this.offeredChanges])
    : store = store ?? MemoryChatPrefsStore(),
      _offered = offered ?? (() => ChatLauncher.values.toSet()) {
    offeredChanges?.addListener(notifyListeners);
  }

  final ChatPrefsStore store;
  final Set<ChatLauncher> Function() _offered;
  final Listenable? offeredChanges;

  /// Chat buttons the app has right now
  Set<ChatLauncher> get launchers => _offered();

  // Mirrored for background isolates
  static const String dmPushKey = chatDmPushKey;
  static const Set<String> globalRooms = {'global', 'trade', 'poker'};
  static const int _maxSaved = 300;
  static const int maxQuickReplies = 20;

  List<ChatRemoteRoom> remoteRooms = const [];
  List<String> get bubbleOptions => [...ChatRooms.groups(remoteRooms), ChatRooms.other];
  List<String> get placedRooms => [
    'faction',
    'company',
    ChatRooms.travel,
    for (final r in remoteRooms) r.id,
    ChatRooms.other,
  ];

  /// Zero is until dismissed
  static const List<int> tickerSecondsOptions = [4, 6, 10, 0];
  static const List<int> tickerMaxOptions = [1, 2, 3];
  static const List<int> tickerLinesOptions = [1, 2];
  static const List<int> previewLinesOptions = [1, 2, 3];

  /// Seconds, 0 keeps images forever
  static const List<int> imgbbExpirationOptions = [0, 86400, 604800, 2592000, 15552000];
  static const int minListReplyCount = 1;
  static const int maxListReplyCount = 20;

  bool inAppEnabled = true;
  Set<String> bubbleRooms = {'faction', 'company', 'dm', ChatRooms.other};
  bool bubbleTotal = false;
  List<String> pinned = [];
  Set<String> hiddenRooms = {};

  /// DMs hidden from inbox, this device only
  Set<String> archived = {};
  ChatGlobalsPlacement globalsPlacement = ChatGlobalsPlacement.tab;
  Map<String, ChatGlobalsPlacement> roomPlacement = {};
  bool mentions = true;

  bool browserHighlight = false;
  Color? browserColor;

  /// Shared with the browser chat, lowercase
  List<String> browserWords = [];
  ChatAlertMatcher browserMatcher = ChatAlertMatcher();

  /// Subset of the shared list that alerts
  Set<String> alertWords = {};

  void Function(List<String> words)? wordsSink;
  static const int maxWordLength = 30;
  Set<String> muted = {};

  /// Timed mutes, [muted] is for good
  Map<String, DateTime> mutedUntil = {};

  /// Chip picked for each timed mute
  Map<String, ChatMuteFor> muteChoice = {};
  Timer? _unmuteTimer;
  bool mutedUnread = true;

  /// Rooms marked unread until opened
  Set<String> markedUnread = {};

  /// In hours, 0 is off
  int waitingHours = 3;

  /// Last message attended per DM
  Map<String, DateTime> waitingDismissed = {};
  Map<String, ChatAlertLevel> alertLevels = {};
  Map<String, ChatRoomFilter> roomFilters = {};
  Map<String, ChatFreeze> frozen = {};
  Timer? _thawTimer;
  final List<(String, DateTime, DateTime)> _thaws = [];

  /// Reported once per install
  Set<String> unknownRooms = {};
  void Function(String roomId)? unknownRoomSink;
  final Set<String> _seenRooms = {};
  bool _remoteReady = false;
  bool alertNotify = true;
  bool alertVibrate = false;
  Map<String, ChatTone> tones = {};
  bool soundForAll = false;
  ChatSound soundForAllType = ChatSound.keyboard;

  /// Torn's DM pushes, read in the background
  bool dmPush = true;
  bool quietHours = false;

  /// Minutes since midnight
  int quietFrom = 23 * 60;
  int quietTo = 8 * 60;

  /// Empty follows the device
  String translateTo = '';
  ChatNotificationTap notificationTap = ChatNotificationTap.window;
  ChatSwipeAction swipeLeft = ChatSwipeAction.message;
  bool ticker = true;

  /// Player's pick, even if not offered
  ChatLauncher chosenLauncher = ChatLauncher.bubble;

  /// Pick in use right now
  ChatLauncher get launcher => chosenLauncher.among(launchers);
  ChatLauncherTap launcherTap = ChatLauncherTap.full;
  ChatQuickFrom quickFrom = ChatQuickFrom.both;
  bool miniBubbles = true;
  bool reopenChats = false;
  ChatTimes chatTimes = ChatTimes.app;
  ChatAnimations animations = ChatAnimations.verySmooth;

  /// "roomId|title" as last published
  List<String> shortcutCache = [];

  /// Survives the system killing the app
  DateTime? pausedAt;
  bool tickerTop = true;
  Map<String, ChatAlertLevel> tickerLevels = {};
  ChatTickerTap tickerTap = ChatTickerTap.window;
  int tickerSeconds = 6;
  int tickerMax = 2;
  int tickerLines = 1;
  ChatGlowMode glowMode = ChatGlowMode.ticker;
  Map<String, ChatAlertLevel> glowLevels = {};

  /// Left, top, width, height and size preset
  List<String> windowFrame = [];

  /// Encoded by encodeChatWindow
  List<String> windows = [];

  /// Encoded by ChatBigWindow
  List<String> bigWindow = [];

  /// Encoded by ChatOnScreen
  List<String> onScreen = [];

  /// x and y fractions, then dock side
  List<String> bubbleSpot = [];
  bool imagesPrivate = true;
  bool imagesPublic = false;
  ChatImageAutoLoad linkPreviews = ChatImageAutoLoad.always;

  /// Groups where web previews wait
  Set<String> linkPreviewsOff = {...globalRooms};
  bool linkWindow = true;
  bool notepad = true;
  bool notePreviews = true;
  bool youtubeInline = true;
  ChatNoteSort noteSort = ChatNoteSort.torn;
  List<String> noteOrder = [];
  List<String> folderOrder = [];
  bool linkNewTab = false;
  ChatImageHost imageHost = ChatImageHost.imgbb;
  String imgurClientId = '';
  String imgbbKey = '';
  int imgbbExpiration = 0;
  String catboxUserhash = '';

  /// Only in Torn PDA, id to name
  Map<int, String> ignored = {};

  /// Friends only in chat, id to name
  Map<int, String> chatFriends = {};
  String friendsTab = '';

  /// Faction and company lists: status, online or name
  String friendsSort = 'status';

  /// Faction members sheet
  String rosterSort = 'status';
  bool rosterReversed = false;
  Map<String, String> rosterFilters = {};
  ChatMemberSort roomMembersSort = ChatMemberSort.rank;

  /// Only in chat, by player id
  Map<int, String> playerNotes = {};
  static const int playerNoteMax = 500;

  /// Look per player id
  Map<int, ChatPersonStyle> people = {};
  Map<String, ChatRoomLook> roomLooks = {};
  bool keepDeletedRooms = true;
  bool showJoins = true;
  Map<String, String> drafts = {};

  /// Newest first
  List<ChatSaved> savedMessages = [];
  List<String> quickReplies = [];
  bool itemPrice = true;
  List<ChatItemAlias> itemAliases = ChatItemAliases.defaults;
  ChatProfileIcon profileIcon = ChatProfileIcon.pda;
  List<String> quickOrder = [...chatQuickActionIds];
  Set<String> quickHidden = {};
  int quickRows = 3;
  List<ChatQuickRow> quickRowTypes = [...ChatQuickRow.values];
  static const List<String> messageActionIds = [
    'reply',
    'copy',
    'forward',
    'smiley',
    'pin',
    'save',
    'note',
    'translate',
    'share',
    'remind',
  ];
  List<String> messageActionOrder = [...messageActionIds];
  Set<String> messageActionHidden = {};
  List<String> emojiFavorites = [...ChatEmoji.defaultFavorites];
  Map<String, int> emojiCounts = {};
  bool priceCheck = true;
  bool slangEverywhere = false;
  bool moneyOnHand = false;
  bool warnApiKey = true;
  bool confirmPublic = false;
  bool enterSendsHardware = true;
  bool enterSendsSoft = false;
  bool playerColors = true;
  bool compactMode = false;
  bool showAvatars = true;
  double textScale = 1;
  double listTextScale = 1;
  int previewLines = 1;
  bool listReply = true;
  int listReplyCount = 3;

  /// By theme name, own notifier
  final ValueNotifier<Map<String, ChatColors>> colors = ValueNotifier(const {});
  bool factionChain = true;
  int lastChainReport = 0;
  int lastWarReport = 0;
  bool factionEvents = false;

  bool factionEventsDenied = false;
  bool factionHeadlines = true;
  bool headlinesUrgentOnly = false;
  Set<int> closedHeadlines = {};
  bool factionWar = true;

  /// Last tab of the chain sheet
  int chainSheetTab = 0;

  /// Attack link in hit calls
  bool hitCallLink = true;
  bool watchTurnsOnWatcher = true;
  bool watchRetals = false;

  /// Last chain watch length picked
  int watchHours = 1;
  bool factionEnemyChain = true;
  bool factionBanker = false;
  Set<String> statusPieces = {};

  /// One per conversation
  Map<String, ChatSaved> pinnedMessages = {};
  bool introSeen = false;
  List<ChatReminder> reminders = [];

  void syncBrowser({required bool enabled, required List<String> words, required int color}) {
    // Over 32 bits is the broken default
    final usable = color <= 0xFFFFFFFF ? Color(color).withAlpha(255) : null;
    if (enabled == browserHighlight && usable == browserColor && listEquals(words, browserWords)) return;
    browserHighlight = enabled;
    browserColor = usable;
    browserWords = List.of(words);
    browserMatcher = ChatAlertMatcher(keywords: browserWords);
    notifyListeners();
  }

  Future<void> load() async {
    inAppEnabled = await store.getNativeChatEnabled();
    bubbleRooms = (await store.getNativeChatBubbleRooms()).toSet();
    // Player rooms count by default, added once
    if (!await store.getNativeChatBubblePlayerRoomsAdded()) {
      bubbleRooms.add(ChatRooms.other);
      store.setNativeChatBubbleRooms(bubbleRooms.toList());
      store.setNativeChatBubblePlayerRoomsAdded(true);
    }
    bubbleTotal = await store.getNativeChatBubbleTotal();
    pinned = await store.getNativeChatPinned();
    hiddenRooms = (await store.getNativeChatHiddenRooms()).toSet();
    archived = (await store.getNativeChatArchived()).toSet();
    final placement = await store.getNativeChatGlobalsPlacement();
    globalsPlacement = ChatGlobalsPlacement.values.firstWhere(
      (p) => p.name == placement,
      orElse: () => ChatGlobalsPlacement.tab,
    );
    roomPlacement = {
      for (final pair in await store.getNativeChatRoomPlacement())
        if (pair.split('|') case [final room, final value])
          room: ChatGlobalsPlacement.values.firstWhere(
            (p) => p.name == value,
            orElse: () => ChatGlobalsPlacement.mixed,
          ),
    };
    mentions = await store.getNativeChatMentions();
    alertWords = (await store.getNativeChatAlertWords()).toSet();
    muted = (await store.getNativeChatMuted()).toSet();
    mutedUntil = {};
    muteChoice = {};
    for (final pair in await store.getNativeChatMutedUntil()) {
      final parts = pair.split('|');
      final choice = parts.length >= 3 ? ChatMuteFor.values.asNameMap()[parts.last] : null;
      if (choice != null) parts.removeLast();
      final ms = parts.length >= 2 ? int.tryParse(parts.removeLast()) : null;
      if (ms == null) continue;
      final id = parts.join('|');
      mutedUntil[id] = DateTime.fromMillisecondsSinceEpoch(ms);
      if (choice != null) muteChoice[id] = choice;
    }
    _scheduleUnmute();
    mutedUnread = await store.getNativeChatMutedUnread();
    markedUnread = (await store.getNativeChatMarkedUnread()).toSet();
    waitingHours = await store.getNativeChatWaitingHours();
    waitingDismissed = _decodeWaiting(await store.getNativeChatWaitingDismissed());
    alertLevels = {
      for (final pair in await store.getNativeChatAlertLevels())
        if (pair.contains('|'))
          pair.substring(0, pair.lastIndexOf('|')): ChatAlertLevel.values.firstWhere(
            (l) => l.name == pair.substring(pair.lastIndexOf('|') + 1),
            orElse: () => ChatAlertLevel.mentions,
          ),
    };
    final pausedRooms = await store.getNativeChatPausedRooms();
    frozen = ChatFreeze.decode(pausedRooms)..removeWhere((id, _) => hiddenRooms.contains(id));
    if (!listEquals(ChatFreeze.encode(frozen), pausedRooms)) {
      await store.setNativeChatPausedRooms(ChatFreeze.encode(frozen));
    }
    _scheduleThaw();
    unknownRooms = (await store.getNativeChatUnknownRooms()).toSet();
    alertNotify = await store.getNativeChatAlertNotify();
    alertVibrate = await store.getNativeChatAlertVibrate();
    tones = decodeChatTones(await store.getNativeChatTones());
    soundForAll = await store.getNativeChatSoundForAll();
    final allType = await store.getNativeChatSoundForAllType();
    soundForAllType = ChatSound.audible.firstWhere((s) => s.name == allType, orElse: () => ChatSound.keyboard);
    dmPush = await store.getTornChatDmPush();
    quietHours = await store.getNativeChatQuietHours();
    quietFrom = await store.getNativeChatQuietFrom();
    quietTo = await store.getNativeChatQuietTo();
    translateTo = await store.getNativeChatTranslateTo();
    final tap = await store.getNativeChatNotificationTap();
    notificationTap = ChatNotificationTap.values.firstWhere(
      (t) => t.name == tap,
      orElse: () => ChatNotificationTap.window,
    );
    swipeLeft = ChatSwipeAction.of(await store.getNativeChatSwipeLeft());
    ticker = await store.getNativeChatTicker();
    final launcherName = await store.getNativeChatLauncher();
    chosenLauncher = ChatLauncher.values.where((l) => l.name == launcherName).firstOrNull ?? ChatLauncher.bubble;
    final tapName = await store.getNativeChatLauncherTap();
    launcherTap = ChatLauncherTap.values.where((t) => t.name == tapName).firstOrNull ?? ChatLauncherTap.full;
    final quickName = await store.getNativeChatQuickFrom();
    quickFrom = ChatQuickFrom.values.where((q) => q.name == quickName).firstOrNull ?? ChatQuickFrom.both;
    miniBubbles = await store.getNativeChatMiniBubbles();
    reopenChats = await store.getNativeChatReopen();
    final timesName = await store.getNativeChatTimes();
    chatTimes = ChatTimes.values.where((t) => t.name == timesName).firstOrNull ?? ChatTimes.app;
    final animationsName = await store.getNativeChatAnimations();
    animations =
        ChatAnimations.values.where((a) => a.name == animationsName).firstOrNull ?? ChatAnimations.verySmooth;
    shortcutCache = await store.getNativeChatShortcutCache();
    final paused = await store.getNativeChatPausedAt();
    pausedAt = paused > 0 ? DateTime.fromMillisecondsSinceEpoch(paused) : null;
    tickerTop = await store.getNativeChatTickerTop();
    tickerLevels = {
      for (final pair in await store.getNativeChatTickerLevels())
        if (pair.split('|') case [final group, final level])
          group: ChatAlertLevel.values.firstWhere((l) => l.name == level, orElse: () => ChatAlertLevel.mentions),
    };
    final tickerTapName = await store.getNativeChatTickerTap();
    tickerTap = ChatTickerTap.values.firstWhere((t) => t.name == tickerTapName, orElse: () => ChatTickerTap.window);
    final seconds = await store.getNativeChatTickerSeconds();
    tickerSeconds = tickerSecondsOptions.contains(seconds) ? seconds : 6;
    final shownAtOnce = await store.getNativeChatTickerMax();
    tickerMax = tickerMaxOptions.contains(shownAtOnce) ? shownAtOnce : 2;
    final lines = await store.getNativeChatTickerLines();
    tickerLines = tickerLinesOptions.contains(lines) ? lines : 1;
    final glowName = await store.getNativeChatGlowMode();
    glowMode = ChatGlowMode.values.firstWhere((m) => m.name == glowName, orElse: () => ChatGlowMode.ticker);
    glowLevels = {
      for (final pair in await store.getNativeChatGlowLevels())
        if (pair.split('|') case [final group, final level])
          group: ChatAlertLevel.values.firstWhere((l) => l.name == level, orElse: () => ChatAlertLevel.mentions),
    };
    windowFrame = await store.getNativeChatWindowFrame();
    windows = await store.getNativeChatWindows();
    bigWindow = await store.getNativeChatBigWindow();
    onScreen = await store.getNativeChatOnScreen();
    bubbleSpot = await store.getNativeChatBubbleSpot();
    final (legacyPrivate, legacyPublic) = imagesFromLegacy(await store.getNativeChatImageAutoLoad());
    imagesPrivate = await store.getNativeChatImagesPrivate(legacyPrivate);
    imagesPublic = await store.getNativeChatImagesPublic(legacyPublic);
    final previews = await store.getNativeChatLinkPreviews();
    linkPreviews = ChatImageAutoLoad.values.firstWhere((v) => v.name == previews, orElse: () => ChatImageAutoLoad.always);
    linkPreviewsOff = (await store.getNativeChatLinkPreviewsOff([...globalRooms])).toSet();
    linkWindow = await store.getNativeChatLinkWindow();
    notepad = await store.getNativeChatNotepad();
    notePreviews = await store.getNativeChatNotePreviews();
    youtubeInline = await store.getNativeChatYoutubeInline();
    final sortName = await store.getNativeChatNoteSort();
    noteSort = ChatNoteSort.values.where((s) => s.name == sortName).firstOrNull ?? ChatNoteSort.torn;
    noteOrder = await store.getNativeChatNoteOrder();
    folderOrder = await store.getNativeChatFolderOrder();
    linkNewTab = await store.getNativeChatLinkNewTab();
    imgurClientId = await store.getChatImgurClientId();
    final host = await store.getChatImageHost();
    imageHost = ChatImageHost.values.firstWhere(
      (h) => h.name == host,
      orElse: () => imgurClientId.isNotEmpty ? ChatImageHost.imgur : ChatImageHost.imgbb,
    );
    imgbbKey = await store.getChatImgbbKey();
    final expiration = await store.getChatImgbbExpiration();
    imgbbExpiration = imgbbExpirationOptions.contains(expiration) ? expiration : 0;
    catboxUserhash = await store.getChatCatboxUserhash();
    ignored = {
      for (final pair in await store.getNativeChatIgnored())
        if (int.tryParse(pair.split('|').first) case final int id) id: pair.substring(pair.indexOf('|') + 1),
    };
    chatFriends = {
      for (final pair in await store.getNativeChatFriends())
        if (int.tryParse(pair.split('|').first) case final int id) id: pair.substring(pair.indexOf('|') + 1),
    };
    friendsTab = await store.getNativeChatFriendsTab();
    friendsSort = await store.getNativeChatFriendsSort();
    rosterSort = await store.getNativeChatRosterSort();
    roomMembersSort =
        ChatMemberSort.values.asNameMap()[await store.getNativeChatRoomMembersSort()] ?? ChatMemberSort.rank;
    rosterReversed = await store.getNativeChatRosterReversed();
    rosterFilters = {
      for (final pair in await store.getNativeChatRosterFilters())
        if (pair.indexOf(':') case final at when at > 0 && !pair.startsWith('mark:'))
          pair.substring(0, at): pair.substring(at + 1),
    };
    try {
      roomFilters = {
        for (final e in (jsonDecode(await store.getNativeChatRoomFilters()) as Map).entries)
          e.key as String: ChatRoomFilter(
            show: List<String>.from(e.value['show'] as List),
            hide: List<String>.from(e.value['hide'] as List),
          ),
      };
    } catch (_) {
      roomFilters = {};
    }
    try {
      drafts = Map<String, String>.from(jsonDecode(await store.getNativeChatDrafts()) as Map);
    } catch (_) {
      drafts = {};
    }
    try {
      savedMessages = (jsonDecode(await store.getNativeChatSaved()) as List)
          .map(ChatSaved.fromJson)
          .nonNulls
          .toList();
    } catch (_) {
      savedMessages = [];
    }
    quickReplies = await store.getNativeChatQuickReplies();
    itemPrice = await store.getNativeChatItemPrice();
    itemAliases = ChatItemAliases.decode(await store.getNativeChatItemAliases());
    quickOrder = chatQuickWithAll(await store.getNativeChatQuickOrder());
    final rows = await store.getNativeChatQuickRows();
    final hidden = (await store.getNativeChatQuickHidden()).where(chatQuickActionIds.contains).toSet();
    final types = ChatQuickRow.read(await store.getNativeChatQuickRowTypes());
    quickRowTypes = types ?? [...ChatQuickRow.values];
    quickRows = chatQuickRowsOptions.contains(rows) ? rows : 3;
    quickHidden = types != null ? hidden : {'emoji', 'replies'};
    quickOrder = _withActiveBreaks(quickOrder);
    if (types == null) {
      await store.setNativeChatQuickRowTypes([for (final t in quickRowTypes) t.name]);
      await store.setNativeChatQuickRows(quickRows);
      await store.setNativeChatQuickHidden(quickHidden.toList());
    }
    messageActionOrder = _withAllActions(await store.getNativeChatMessageActionOrder());
    messageActionHidden = (await store.getNativeChatMessageActionHidden())
        .where(messageActionIds.contains)
        .toSet();
    emojiFavorites = await store.getNativeChatEmojiFavorites(ChatEmoji.defaultFavorites);
    emojiCounts = ChatEmoji.decodeCounts(await store.getNativeChatEmojiCounts());
    priceCheck = await store.getNativeChatPriceCheck();
    slangEverywhere = await store.getNativeChatSlangEverywhere();
    moneyOnHand = await store.getNativeChatMoneyOnHand();
    warnApiKey = await store.getNativeChatWarnApiKey();
    confirmPublic = await store.getNativeChatConfirmPublic();
    enterSendsHardware = await store.getNativeChatEnterSendsHardware();
    enterSendsSoft = await store.getNativeChatEnterSendsSoft();
    playerColors = await store.getNativeChatPlayerColors();
    compactMode = await store.getNativeChatCompactMode();
    showAvatars = await store.getNativeChatShowAvatars();
    textScale = (await store.getNativeChatTextScale()).clamp(minTextScale, maxTextScale);
    final preview = await store.getNativeChatPreviewLines();
    previewLines = previewLinesOptions.contains(preview) ? preview : 1;
    listReply = await store.getNativeChatListReply();
    listReplyCount = (await store.getNativeChatListReplyCount()).clamp(minListReplyCount, maxListReplyCount);
    listTextScale = (await store.getNativeChatListTextScale()).clamp(minTextScale, maxTextScale);
    try {
      colors.value = {
        for (final e in (jsonDecode(await store.getNativeChatColors()) as Map).entries)
          e.key as String: ChatColors.fromJson(e.value),
      }..removeWhere((_, c) => c.isEmpty);
    } catch (_) {
      colors.value = const {};
    }
    factionChain = await store.getNativeChatFactionChain();
    lastChainReport = await store.getNativeChatLastChainReport();
    lastWarReport = await store.getNativeChatLastWarReport();
    factionWar = await store.getNativeChatFactionWar();
    final tab = await store.getNativeChatChainSheetTab();
    chainSheetTab = tab >= 0 ? tab : (await store.getNativeChatChainSheetWar() ? 1 : 0);
    hitCallLink = await store.getNativeChatHitCallLink();
    watchTurnsOnWatcher = await store.getNativeChatWatchTurnsOnWatcher();
    watchRetals = await store.getNativeChatWatchRetals();
    watchHours = await store.getNativeChatWatchHours();
    factionEnemyChain = await store.getNativeChatFactionEnemyChain();
    factionBanker = await store.getNativeChatFactionBanker();
    final profileIconName = await store.getNativeChatProfileIcon();
    profileIcon = ChatProfileIcon.values.where((v) => v.name == profileIconName).firstOrNull ?? ChatProfileIcon.pda;
    factionEvents = await store.getNativeChatFactionEvents();
    factionEventsDenied = await store.getNativeChatFactionEventsDenied();
    factionHeadlines = await store.getNativeChatFactionHeadlines();
    headlinesUrgentOnly = await store.getNativeChatHeadlinesUrgentOnly();
    closedHeadlines = {for (final id in await store.getNativeChatClosedHeadlines()) ?int.tryParse(id)};
    try {
      playerNotes = {
        for (final e in (jsonDecode(await store.getNativeChatPlayerNotes()) as Map).entries)
          if (int.tryParse('${e.key}') case final int id when e.value is String) id: e.value as String,
      };
    } catch (_) {
      playerNotes = {};
    }
    try {
      people = {
        for (final e in (jsonDecode(await store.getNativeChatPeople()) as Map).entries)
          if ((int.tryParse('${e.key}'), ChatPersonStyle.fromJson(e.value)) case (final int id, final style?))
            id: style,
      };
    } catch (_) {
      people = {};
    }
    try {
      roomLooks = {
        for (final e in (jsonDecode(await store.getNativeChatRoomLooks()) as Map).entries)
          '${e.key}': ?ChatRoomLook.fromJson(e.value),
      };
    } catch (_) {
      roomLooks = {};
    }
    keepDeletedRooms = await store.getNativeChatKeepDeletedRooms();
    showJoins = await store.getNativeChatShowJoins();
    statusPieces = (await store.getNativeChatStatusPieces()).toSet();
    introSeen = await store.getNativeChatIntroSeen();
    try {
      reminders = [
        for (final e in jsonDecode(await store.getNativeChatReminders()) as List)
          if (ChatReminder.fromJson(e) case final ChatReminder r) r,
      ];
    } catch (_) {
      reminders = [];
    }
    try {
      pinnedMessages = {
        for (final e in (jsonDecode(await store.getNativeChatPinnedMessages()) as Map).entries)
          if (ChatSaved.fromJson(e.value) case final ChatSaved pin) '${e.key}': pin,
      };
    } catch (_) {
      pinnedMessages = {};
    }
    notifyListeners();
  }

  void setIntroSeen(bool value) {
    introSeen = value;
    store.setNativeChatIntroSeen(value);
    notifyListeners();
  }

  void setStatusPieces(Set<String> value) {
    statusPieces = value;
    store.setNativeChatStatusPieces(value.toList());
  }

  List<ChatQuickRow> get quickRowsShown => quickRowTypes.take(quickRows).toList();

  int get actionRows => quickRowsShown.where((t) => t == ChatQuickRow.actions).length;

  List<String> get _activeBreaks => chatQuickActiveBreaks(actionRows);

  bool _quickShown(String id) => chatQuickRowBreaks.contains(id) ? _activeBreaks.contains(id) : !quickOff(id);

  List<String> get quickEditor => chatQuickEditor(quickOrder, _quickShown);

  void moveQuickAction(int from, int to) {
    final moved = chatQuickMoved(quickEditor, from, to, saved: quickOrder, activeBreaks: _activeBreaks);
    if (moved.off case final off?) _setQuickOff(moved.id, off);
    quickOrder = moved.order;
    store.setNativeChatQuickOrder(quickOrder);
    notifyListeners();
  }

  List<String> _withActiveBreaks(List<String> saved) => chatQuickWithActiveBreaks(saved, _activeBreaks, _quickShown);

  void setQuickRows(int value) {
    if (!chatQuickRowsOptions.contains(value)) return;
    quickRows = value;
    quickOrder = _withActiveBreaks(quickOrder);
    store.setNativeChatQuickOrder(quickOrder);
    store.setNativeChatQuickRows(value);
    notifyListeners();
  }

  void setQuickRowTypes(List<ChatQuickRow> types) {
    quickRowTypes = types;
    for (final t in types) {
      if (t != ChatQuickRow.actions) _setQuickOff(t.name, true);
    }
    quickOrder = _withActiveBreaks(quickOrder);
    store.setNativeChatQuickOrder(quickOrder);
    store.setNativeChatQuickRowTypes([for (final t in types) t.name]);
    notifyListeners();
  }

  bool quickOff(String id) => quickHidden.contains(id) || (id == 'price' && !itemPrice);

  void _setQuickOff(String id, bool off) {
    if (id == 'price') {
      itemPrice = !off;
      store.setNativeChatItemPrice(itemPrice);
    }
    quickHidden = off && id != 'price' ? {...quickHidden, id} : (quickHidden.toSet()..remove(id));
    store.setNativeChatQuickHidden(quickHidden.toList());
  }

  void setQuickActionShown(String id, bool shown) {
    _setQuickOff(id, !shown);
    if (shown) {
      final rest = quickOrder.where((e) => e != id).toList();
      rest.insert(rest.lastIndexWhere(_quickShown) + 1, id);
      quickOrder = rest;
      store.setNativeChatQuickOrder(rest);
    }
    notifyListeners();
  }

  static List<String> _withAllActions(List<String> saved) => [
    ...saved.where(messageActionIds.contains).toSet(),
    ...messageActionIds.where((id) => !saved.contains(id)),
  ];

  void moveMessageAction(int from, int to) {
    final order = [...messageActionOrder];
    order.insert(to, order.removeAt(from));
    messageActionOrder = order;
    store.setNativeChatMessageActionOrder(order);
    notifyListeners();
  }

  void setMessageActionShown(String id, bool shown) {
    messageActionHidden = shown ? (messageActionHidden.toSet()..remove(id)) : {...messageActionHidden, id};
    store.setNativeChatMessageActionHidden(messageActionHidden.toList());
    notifyListeners();
  }

  void toggleEmojiFavorite(String emoji) {
    if (emojiFavorites.contains(emoji)) {
      emojiFavorites = emojiFavorites.where((e) => e != emoji).toList();
    } else if (emojiFavorites.length < ChatEmoji.maxFavorites) {
      emojiFavorites = [...emojiFavorites, emoji];
    } else {
      return;
    }
    store.setNativeChatEmojiFavorites(emojiFavorites);
    notifyListeners();
  }

  void moveEmojiFavorite(int from, int to) {
    final next = [...emojiFavorites];
    next.insert(to, next.removeAt(from));
    emojiFavorites = next;
    store.setNativeChatEmojiFavorites(next);
    notifyListeners();
  }

  void countEmojis(Iterable<String> emojis) {
    if (emojis.isEmpty) return;
    emojiCounts = ChatEmoji.addUses(emojiCounts, emojis);
    store.setNativeChatEmojiCounts(ChatEmoji.encodeCounts(emojiCounts));
    notifyListeners();
  }

  void setItemPrice(bool value) {
    itemPrice = value;
    store.setNativeChatItemPrice(value);
    notifyListeners();
  }

  void setPriceCheck(bool value) {
    priceCheck = value;
    store.setNativeChatPriceCheck(value);
    notifyListeners();
  }

  void setSlangEverywhere(bool value) {
    slangEverywhere = value;
    store.setNativeChatSlangEverywhere(value);
    notifyListeners();
  }

  void setMoneyOnHand(bool value) {
    moneyOnHand = value;
    store.setNativeChatMoneyOnHand(value);
    notifyListeners();
  }

  void setWarnApiKey(bool value) {
    warnApiKey = value;
    store.setNativeChatWarnApiKey(value);
    notifyListeners();
  }

  void setConfirmPublic(bool value) {
    confirmPublic = value;
    store.setNativeChatConfirmPublic(value);
    notifyListeners();
  }

  bool hardwareEnterSends({required bool shift}) => enterSendsHardware && !shift;

  TextInputAction get softAction => enterSendsSoft ? TextInputAction.send : TextInputAction.newline;

  void setEnterSendsHardware(bool value) {
    enterSendsHardware = value;
    store.setNativeChatEnterSendsHardware(value);
    notifyListeners();
  }

  void setEnterSendsSoft(bool value) {
    enterSendsSoft = value;
    store.setNativeChatEnterSendsSoft(value);
    notifyListeners();
  }

  void setPlayerColors(bool value) {
    playerColors = value;
    store.setNativeChatPlayerColors(value);
    notifyListeners();
  }

  static const double minTextScale = 0.8;
  static const double maxTextScale = 1.6;

  void setCompactMode(bool value) {
    compactMode = value;
    store.setNativeChatCompactMode(value);
    notifyListeners();
  }

  void setShowAvatars(bool value) {
    showAvatars = value;
    store.setNativeChatShowAvatars(value);
    notifyListeners();
  }

  void setPreviewLines(int value) {
    if (!previewLinesOptions.contains(value)) return;
    previewLines = value;
    store.setNativeChatPreviewLines(value);
    notifyListeners();
  }

  void setListReplyCount(int value) {
    listReplyCount = value.clamp(minListReplyCount, maxListReplyCount);
    store.setNativeChatListReplyCount(listReplyCount);
    notifyListeners();
  }

  void setListTextScale(double value) {
    listTextScale = ((value * 10).round() / 10).clamp(minTextScale, maxTextScale);
    store.setNativeChatListTextScale(listTextScale);
    notifyListeners();
  }

  void setListReply(bool value) {
    listReply = value;
    store.setNativeChatListReply(value);
    notifyListeners();
  }

  void setTextScale(double value) {
    textScale = ((value * 10).round() / 10).clamp(minTextScale, maxTextScale);
    store.setNativeChatTextScale(textScale);
    notifyListeners();
  }

  ChatColors colorsFor(String theme) => colors.value[theme] ?? const ChatColors();

  void setChatColors(String theme, ChatColors value) {
    colors.value = {...colors.value, theme: value}..removeWhere((_, c) => c.isEmpty);
    store.setNativeChatColors(jsonEncode({for (final e in colors.value.entries) e.key: e.value.toJson()}));
  }

  void setFactionChain(bool value) {
    factionChain = value;
    store.setNativeChatFactionChain(value);
    notifyListeners();
  }

  void setLastChainReport(int id) {
    lastChainReport = id;
    store.setNativeChatLastChainReport(id);
  }

  void setLastWarReport(int id) {
    lastWarReport = id;
    store.setNativeChatLastWarReport(id);
  }

  void setFactionWar(bool value) {
    factionWar = value;
    store.setNativeChatFactionWar(value);
    notifyListeners();
  }

  void setChainSheetTab(int value) {
    chainSheetTab = value;
    store.setNativeChatChainSheetTab(value);
  }

  void setHitCallLink(bool value) {
    hitCallLink = value;
    store.setNativeChatHitCallLink(value);
  }

  void setWatchTurnsOnWatcher(bool value) {
    watchTurnsOnWatcher = value;
    store.setNativeChatWatchTurnsOnWatcher(value);
    notifyListeners();
  }

  void setWatchRetals(bool value) {
    watchRetals = value;
    store.setNativeChatWatchRetals(value);
    notifyListeners();
  }

  void setWatchHours(int value) {
    watchHours = value;
    store.setNativeChatWatchHours(value);
  }

  void setFactionEnemyChain(bool value) {
    factionEnemyChain = value;
    store.setNativeChatFactionEnemyChain(value);
    notifyListeners();
  }

  void setProfileIcon(ChatProfileIcon value) {
    profileIcon = value;
    store.setNativeChatProfileIcon(value.name);
    notifyListeners();
  }

  void setFactionBanker(bool value) {
    factionBanker = value;
    store.setNativeChatFactionBanker(value);
    notifyListeners();
  }

  void setFactionEvents(bool value) {
    factionEvents = value;
    factionEventsDenied = false;
    store.setNativeChatFactionEvents(value);
    store.setNativeChatFactionEventsDenied(false);
    notifyListeners();
  }

  void setFactionHeadlines(bool value) {
    factionHeadlines = value;
    store.setNativeChatFactionHeadlines(value);
    notifyListeners();
  }

  void setHeadlinesUrgentOnly(bool value) {
    headlinesUrgentOnly = value;
    store.setNativeChatHeadlinesUrgentOnly(value);
    notifyListeners();
  }

  void setClosedHeadlines(Set<int> ids) {
    if (setEquals(ids, closedHeadlines)) return;
    closedHeadlines = {...ids};
    store.setNativeChatClosedHeadlines([for (final id in ids) '$id']);
    notifyListeners();
  }

  void denyFactionEvents() {
    factionEvents = false;
    factionEventsDenied = true;
    store.setNativeChatFactionEvents(false);
    store.setNativeChatFactionEventsDenied(true);
    notifyListeners();
  }

  void setInAppEnabled(bool value) {
    inAppEnabled = value;
    store.setNativeChatEnabled(value);
    notifyListeners();
  }

  void setBubbleRoom(String room, bool counted) {
    counted ? bubbleRooms.add(room) : bubbleRooms.remove(room);
    store.setNativeChatBubbleRooms(bubbleRooms.toList());
    notifyListeners();
  }

  void setBubbleTotal(bool value) {
    bubbleTotal = value;
    store.setNativeChatBubbleTotal(value);
    notifyListeners();
  }

  bool isPinned(String roomId) => pinned.contains(roomId);

  void setPinned(String roomId, bool value) {
    pinned.remove(roomId);
    if (value) pinned.add(roomId);
    store.setNativeChatPinned(pinned);
    notifyListeners();
  }

  bool isArchived(String roomId) => archived.contains(roomId);

  void setArchived(String roomId, bool value) {
    if (value) {
      archived.add(roomId);
      pinned.remove(roomId);
      store.setNativeChatPinned(pinned);
    } else if (!archived.remove(roomId)) {
      return;
    }
    store.setNativeChatArchived(archived.toList());
    notifyListeners();
  }

  ChatRoomState roomState(String roomId) => hiddenRooms.contains(roomId)
      ? ChatRoomState.hidden
      : (isFrozen(roomId) ? ChatRoomState.frozen : ChatRoomState.live);

  bool isFrozen(String roomId) => frozen[roomId]?.activeAt(DateTime.now()) ?? false;

  DateTime? frozenUntilOf(String roomId) => frozen[roomId]?.until;

  /// Retiming keeps a frozen start
  void setRoomState(String roomId, ChatRoomState state, {DateTime? until, ChatMuteFor? choice}) {
    final now = DateTime.now();
    final was = frozen.remove(roomId);
    if (state == ChatRoomState.frozen) frozen[roomId] = ChatFreeze(was?.since ?? now, until, choice);
    if (was != null && state == ChatRoomState.live) _thaws.add((roomId, was.since, now));
    state == ChatRoomState.hidden ? hiddenRooms.add(roomId) : hiddenRooms.remove(roomId);
    store.setNativeChatHiddenRooms(hiddenRooms.toList());
    store.setNativeChatPausedRooms(ChatFreeze.encode(frozen));
    _scheduleThaw();
    notifyListeners();
  }

  /// Room, frozen at, thawed at
  List<(String, DateTime, DateTime)> takeThaws() {
    final thaws = List.of(_thaws);
    _thaws.clear();
    return thaws;
  }

  void _scheduleThaw() {
    _thawTimer?.cancel();
    final now = DateTime.now();
    final over = [
      for (final e in frozen.entries)
        if (!e.value.activeAt(now)) e.key,
    ];
    for (final id in over) {
      final freeze = frozen.remove(id)!;
      _thaws.add((id, freeze.since, freeze.until!));
    }
    if (over.isNotEmpty) {
      store.setNativeChatPausedRooms(ChatFreeze.encode(frozen));
      notifyListeners();
    }
    final ends = [for (final f in frozen.values) ?f.until];
    if (ends.isEmpty) return;
    final next = ends.reduce((a, b) => a.isBefore(b) ? a : b);
    _thawTimer = Timer(next.difference(now) + const Duration(seconds: 1), _scheduleThaw);
  }

  /// Counts the bubble shows, by group
  Map<String, int> bubbleCounts(Map<String, int> groups) => {
    for (final e in groups.entries)
      if (bubbleRooms.contains(e.key) && roomState(e.key) == ChatRoomState.live) e.key: e.value,
  };

  /// Torn ids from Remote Config
  Set<int> testers = {};

  /// Never saved, gone when the app closes
  String? testFactionRoom;

  bool testingFor(int? playerId, {bool debug = kDebugMode}) => debug || testers.contains(playerId);

  Set<String> get factionRooms => {'faction', ?testFactionRoom};

  bool isFactionRoom(String roomId) => roomId == 'faction' || roomId == testFactionRoom;

  void setTesters(String raw) {
    testers = {for (final part in raw.split(',')) ?int.tryParse(part.trim())};
    notifyListeners();
  }

  /// Off leaves only rooms already joined
  bool playerRoomsOn = true;

  void setPlayerRoomsOn(bool on) {
    if (on == playerRoomsOn) return;
    playerRoomsOn = on;
    notifyListeners();
  }

  /// Room ids pinned on the explorer
  List<String> featuredRooms = const [];

  void setFeaturedRooms(String raw) {
    featuredRooms = [
      for (final part in raw.split(','))
        if (part.trim().isNotEmpty) part.trim(),
    ];
    notifyListeners();
  }

  void setTestFactionRoom(String? roomId) {
    if (roomId == testFactionRoom) return;
    testFactionRoom = roomId;
    notifyListeners();
  }

  void setRemoteRooms(String raw) {
    remoteRooms = ChatRooms.parse(raw);
    _remoteReady = true;
    noteRooms(const []);
    notifyListeners();
  }

  /// Waits for Remote Config before reporting
  void noteRooms(Iterable<String> roomIds) {
    _seenRooms.addAll(roomIds);
    if (!_remoteReady) return;
    final fresh = [
      for (final id in _seenRooms)
        if (!ChatRooms.isKnown(id, remoteRooms) && unknownRooms.add(id)) id,
    ];
    _seenRooms.clear();
    if (fresh.isEmpty) return;
    store.setNativeChatUnknownRooms(unknownRooms.toList());
    for (final id in fresh) {
      unknownRoomSink?.call(id);
    }
  }

  void setGlobalsPlacement(ChatGlobalsPlacement value) {
    globalsPlacement = value;
    store.setNativeChatGlobalsPlacement(value.name);
    notifyListeners();
  }

  ChatGlobalsPlacement placementOf(String roomId) => globalRooms.contains(roomId)
      ? globalsPlacement
      : roomPlacement[roomId] ?? (roomId == ChatRooms.travel ? ChatGlobalsPlacement.top : ChatGlobalsPlacement.mixed);

  bool get usesSocialTab => [...globalRooms, ...placedRooms].any((r) => placementOf(r) == ChatGlobalsPlacement.tab);

  /// Shared choice unless the room moved
  ChatGlobalsPlacement placementOfRoom(ChatRoom room) => roomPlacement[room.id] ?? placementOf(ChatRooms.iconKey(room));

  /// Null follows the shared choice
  void setRoomPlacement(String roomId, ChatGlobalsPlacement? value) {
    if (value != null && globalRooms.contains(roomId)) return setGlobalsPlacement(value);
    value == null ? roomPlacement.remove(roomId) : roomPlacement[roomId] = value;
    store.setNativeChatRoomPlacement([for (final e in roomPlacement.entries) '${e.key}|${e.value.name}']);
    notifyListeners();
  }

  void setMentions(bool value) {
    mentions = value;
    store.setNativeChatMentions(value);
    notifyListeners();
  }

  /// Words typed here start alerting
  void addKeyword(String word) {
    final clean = word.trim().toLowerCase();
    if (clean.isEmpty || clean.length > maxWordLength || browserWords.contains(clean)) return;
    browserWords = [...browserWords, clean];
    browserMatcher = ChatAlertMatcher(keywords: browserWords);
    wordsSink?.call(browserWords);
    setWordAlert(clean, true);
  }

  void removeKeyword(String word) {
    browserWords = browserWords.where((k) => k != word).toList();
    browserMatcher = ChatAlertMatcher(keywords: browserWords);
    wordsSink?.call(browserWords);
    setWordAlert(word, false);
  }

  void setWordAlert(String word, bool on) {
    on ? alertWords.add(word) : alertWords.remove(word);
    store.setNativeChatAlertWords(alertWords.toList());
    notifyListeners();
  }

  bool isMuted(String roomId) => muted.contains(roomId) || mutedUntilOf(roomId) != null;

  /// Null unless muted for a while
  DateTime? mutedUntilOf(String roomId) {
    final until = mutedUntil[roomId];
    return until != null && until.isAfter(DateTime.now()) ? until : null;
  }

  ChatMuteFor? muteChoiceOf(String roomId) => mutedUntilOf(roomId) == null ? null : muteChoice[roomId];

  ChatMuteFor? freezeChoiceOf(String roomId) => isFrozen(roomId) ? frozen[roomId]?.choice : null;

  /// Without until it stays muted for good
  void setMuted(String roomId, bool value, {DateTime? until, ChatMuteFor? choice}) {
    muted.remove(roomId);
    mutedUntil.remove(roomId);
    muteChoice.remove(roomId);
    if (value && until == null) muted.add(roomId);
    if (value && until != null) mutedUntil[roomId] = until;
    if (value && until != null && choice != null) muteChoice[roomId] = choice;
    store.setNativeChatMuted(muted.toList());
    _saveMutedUntil();
    _scheduleUnmute();
    notifyListeners();
  }

  void _saveMutedUntil() => store.setNativeChatMutedUntil([
    for (final e in mutedUntil.entries)
      '${e.key}|${e.value.millisecondsSinceEpoch}${muteChoice[e.key] == null ? '' : '|${muteChoice[e.key]!.name}'}',
  ]);

  void _scheduleUnmute() {
    _unmuteTimer?.cancel();
    final now = DateTime.now();
    final before = mutedUntil.length;
    mutedUntil.removeWhere((_, until) => !until.isAfter(now));
    if (mutedUntil.length != before) {
      _saveMutedUntil();
      notifyListeners();
    }
    if (mutedUntil.isEmpty) return;
    final next = mutedUntil.values.reduce((a, b) => a.isBefore(b) ? a : b);
    _unmuteTimer = Timer(next.difference(now) + const Duration(seconds: 1), _scheduleUnmute);
  }

  @override
  void dispose() {
    offeredChanges?.removeListener(notifyListeners);
    _unmuteTimer?.cancel();
    _thawTimer?.cancel();
    colors.dispose();
    super.dispose();
  }

  void setMutedUnread(bool value) {
    mutedUnread = value;
    store.setNativeChatMutedUnread(value);
    notifyListeners();
  }

  void setMarkedUnread(String roomId, bool value) {
    if (!(value ? markedUnread.add(roomId) : markedUnread.remove(roomId))) return;
    store.setNativeChatMarkedUnread(markedUnread.toList());
    notifyListeners();
  }

  void setWaitingHours(int value) {
    waitingHours = value;
    store.setNativeChatWaitingHours(value);
    notifyListeners();
  }

  void dismissWaiting(Map<String, DateTime> lastAt) {
    if (!lastAt.entries.any((e) => waitingDismissed[e.key] != e.value)) return;
    waitingDismissed = {...waitingDismissed, ...lastAt};
    store.setNativeChatWaitingDismissed(_encodeWaiting(waitingDismissed));
    notifyListeners();
  }

  static Map<String, DateTime> _decodeWaiting(Iterable<String> entries) => {
    for (final e in entries)
      if (e.indexOf('\t') case final cut when cut > 0)
        if (e.substring(cut + 1) case final v when v.startsWith('@'))
          if (int.tryParse(v.substring(1)) case final us?) e.substring(0, cut): DateTime.fromMicrosecondsSinceEpoch(us),
  };

  static List<String> _encodeWaiting(Map<String, DateTime> dismissed) => [
    for (final e in dismissed.entries) '${e.key}\t@${e.value.microsecondsSinceEpoch}',
  ];

  ChatAlertLevel alertLevel(String roomId) =>
      alertLevels[roomId] ?? (roomId.startsWith('dm:') ? ChatAlertLevel.all : ChatAlertLevel.mentions);

  void setAlertLevel(String roomId, ChatAlertLevel level) {
    alertLevels[roomId] = level;
    store.setNativeChatAlertLevels([for (final e in alertLevels.entries) '${e.key}|${e.value.name}']);
    notifyListeners();
  }

  void setSwipeLeft(ChatSwipeAction value) {
    swipeLeft = value;
    store.setNativeChatSwipeLeft(value.name);
    notifyListeners();
  }

  void setNotificationTap(ChatNotificationTap value) {
    notificationTap = value;
    store.setNativeChatNotificationTap(value.name);
    notifyListeners();
  }

  ChatTone toneOf(String roomId) => tones[roomId] ?? ChatTone.standard;

  ChatSound? get allSound => soundForAll ? soundForAllType : null;

  /// Own tone also covers their room mentions
  ChatTone toneForAlert(ChatAlert alert) {
    final m = alert.message;
    final person = toneOf(ChatRoom.dmId(m.sender.id));
    final tone = alert.match != null && !person.isStandard ? person : toneOf(m.roomId);
    return tone.resolve(allSound, m.roomId);
  }

  void setSoundForAll(bool value) {
    soundForAll = value;
    store.setNativeChatSoundForAll(value);
    notifyListeners();
  }

  void setSoundForAllType(ChatSound value) {
    soundForAllType = value;
    store.setNativeChatSoundForAllType(value.name);
    notifyListeners();
  }

  void setDmPush(bool value) {
    dmPush = value;
    store.setTornChatDmPush(value);
    notifyListeners();
  }

  void setTone(String roomId, ChatTone tone) {
    tone.isStandard ? tones.remove(roomId) : tones[roomId] = tone;
    store.setNativeChatTones(encodeChatTones(tones));
    notifyListeners();
  }

  void setAlertVibrate(bool value) {
    alertVibrate = value;
    store.setNativeChatAlertVibrate(value);
    notifyListeners();
  }

  void setAlertNotify(bool value) {
    alertNotify = value;
    store.setNativeChatAlertNotify(value);
    notifyListeners();
  }

  bool isQuietAt(DateTime time) => quietHours && inQuietRange(quietFrom, quietTo, time.hour * 60 + time.minute);

  /// Wraps midnight, empty when ends match
  static bool inQuietRange(int from, int to, int minute) =>
      from <= to ? minute >= from && minute < to : minute >= from || minute < to;

  void setQuietHours(bool value) {
    quietHours = value;
    store.setNativeChatQuietHours(value);
    notifyListeners();
  }

  void setQuietRange({int? from, int? to}) {
    quietFrom = from ?? quietFrom;
    quietTo = to ?? quietTo;
    store.setNativeChatQuietFrom(quietFrom);
    store.setNativeChatQuietTo(quietTo);
    notifyListeners();
  }

  void setTranslateTo(String value) {
    translateTo = value;
    store.setNativeChatTranslateTo(value);
    notifyListeners();
  }

  void setLauncher(ChatLauncher value) {
    chosenLauncher = value;
    store.setNativeChatLauncher(value.name);
    notifyListeners();
  }

  void setLauncherTap(ChatLauncherTap value) {
    launcherTap = value;
    store.setNativeChatLauncherTap(value.name);
    notifyListeners();
  }

  void setQuickFrom(ChatQuickFrom value) {
    quickFrom = value;
    store.setNativeChatQuickFrom(value.name);
    notifyListeners();
  }

  void setMiniBubbles(bool value) {
    miniBubbles = value;
    store.setNativeChatMiniBubbles(value);
    notifyListeners();
  }

  void setReopenChats(bool value) {
    reopenChats = value;
    store.setNativeChatReopen(value);
    notifyListeners();
  }

  /// The bubble launcher always minimizes
  bool get canMinimize => launcher == ChatLauncher.bubble || miniBubbles;

  void setChatTimes(ChatTimes value) {
    chatTimes = value;
    store.setNativeChatTimes(value.name);
    notifyListeners();
  }

  void setAnimations(ChatAnimations value) {
    animations = value;
    store.setNativeChatAnimations(value.name);
    notifyListeners();
  }

  void setTicker(bool value) {
    ticker = value;
    store.setNativeChatTicker(value);
    notifyListeners();
  }

  void setShortcutCache(List<String> value) {
    shortcutCache = value;
    store.setNativeChatShortcutCache(value);
  }

  void setPausedAt(DateTime? value) {
    if (value == pausedAt) return;
    pausedAt = value;
    store.setNativeChatPausedAt(value?.millisecondsSinceEpoch ?? 0);
  }

  void setTickerTop(bool value) {
    tickerTop = value;
    store.setNativeChatTickerTop(value);
    notifyListeners();
  }

  void setWindowFrame(List<String> value) {
    windowFrame = value;
    store.setNativeChatWindowFrame(value);
  }

  void setWindows(List<String> value) {
    windows = value;
    store.setNativeChatWindows(value);
  }

  void setBigWindow(List<String> value) {
    bigWindow = value;
    store.setNativeChatBigWindow(value);
  }

  void setOnScreen(List<String> value) {
    onScreen = value;
    store.setNativeChatOnScreen(value);
  }

  void setBubbleSpot(List<String> value) {
    bubbleSpot = value;
    store.setNativeChatBubbleSpot(value);
  }

  /// Old setting to private, public
  static (bool, bool) imagesFromLegacy(String? value) => switch (value) {
    'never' => (false, false),
    'always' => (true, true),
    _ => (true, false),
  };

  void setImagesPrivate(bool value) {
    imagesPrivate = value;
    store.setNativeChatImagesPrivate(value);
    notifyListeners();
  }

  void setImagesPublic(bool value) {
    imagesPublic = value;
    store.setNativeChatImagesPublic(value);
    notifyListeners();
  }

  void setLinkPreviews(ChatImageAutoLoad value) {
    linkPreviews = value;
    store.setNativeChatLinkPreviews(value.name);
    notifyListeners();
  }

  void setLinkPreviewsIn(String group, bool on) {
    on ? linkPreviewsOff.remove(group) : linkPreviewsOff.add(group);
    store.setNativeChatLinkPreviewsOff(linkPreviewsOff.toList());
    notifyListeners();
  }

  bool previewLoadsAlone(String? roomId, {required bool torn}) => switch (linkPreviews) {
    ChatImageAutoLoad.never => false,
    _ when torn => true,
    ChatImageAutoLoad.torn => false,
    ChatImageAutoLoad.always => roomId != null && !linkPreviewsOff.contains(ChatRooms.group(roomId, remoteRooms)),
  };

  void setLinkWindow(bool value) {
    linkWindow = value;
    store.setNativeChatLinkWindow(value);
    notifyListeners();
  }

  void setNotepad(bool value) {
    notepad = value;
    store.setNativeChatNotepad(value);
    notifyListeners();
  }

  void setNotePreviews(bool value) {
    notePreviews = value;
    store.setNativeChatNotePreviews(value);
    notifyListeners();
  }

  void setYoutubeInline(bool value) {
    youtubeInline = value;
    store.setNativeChatYoutubeInline(value);
    notifyListeners();
  }

  void setNoteSort(ChatNoteSort value) {
    noteSort = value;
    store.setNativeChatNoteSort(value.name);
    notifyListeners();
  }

  /// Place of a deleted note, to restore it
  int dropNote(String id) {
    final at = noteOrder.indexOf(id);
    if (at >= 0) setNoteOrder([...noteOrder]..removeAt(at));
    return at;
  }

  void placeNote(String id, int at) {
    if (at >= 0) setNoteOrder([...noteOrder]..insert(at.clamp(0, noteOrder.length), id));
  }

  void setFolderOrder(List<String> order) {
    folderOrder = order;
    store.setNativeChatFolderOrder(order);
    notifyListeners();
  }

  void setNoteOrder(List<String> order) {
    noteOrder = order;
    store.setNativeChatNoteOrder(order);
    notifyListeners();
  }

  void setLinkNewTab(bool value) {
    linkNewTab = value;
    store.setNativeChatLinkNewTab(value);
    notifyListeners();
  }

  void setImageHost(ChatImageHost value) {
    imageHost = value;
    store.setChatImageHost(value.name);
    notifyListeners();
  }

  void setImgbbExpiration(int seconds) {
    if (!imgbbExpirationOptions.contains(seconds)) return;
    imgbbExpiration = seconds;
    store.setChatImgbbExpiration(seconds);
    notifyListeners();
  }

  String credentialFor(ChatImageHost host) => switch (host) {
    ChatImageHost.imgur => imgurClientId,
    ChatImageHost.imgbb => imgbbKey,
    ChatImageHost.catbox => catboxUserhash,
  };

  void setCredential(ChatImageHost host, String value) {
    final clean = value.trim();
    switch (host) {
      case ChatImageHost.imgur:
        imgurClientId = clean;
        store.setChatImgurClientId(clean);
      case ChatImageHost.imgbb:
        imgbbKey = clean;
        store.setChatImgbbKey(clean);
      case ChatImageHost.catbox:
        catboxUserhash = clean;
        store.setChatCatboxUserhash(clean);
    }
    notifyListeners();
  }

  ChatAlertLevel tickerLevel(String group) =>
      tickerLevels[group] ?? (group == 'dm' ? ChatAlertLevel.all : ChatAlertLevel.mentions);

  void setTickerLevel(String group, ChatAlertLevel level) {
    tickerLevels[group] = level;
    store.setNativeChatTickerLevels([for (final e in tickerLevels.entries) '${e.key}|${e.value.name}']);
    notifyListeners();
  }

  bool tickerShows(String roomId, ChatMatch? match) =>
      ticker &&
      !hiddenRooms.contains(roomId) &&
      ChatAlertMatcher.shouldAlert(
        tickerLevel(ChatRooms.group(roomId, remoteRooms)),
        muted: isMuted(roomId),
        match: match,
      );

  void setTickerTap(ChatTickerTap value) {
    tickerTap = value;
    store.setNativeChatTickerTap(value.name);
    notifyListeners();
  }

  void setTickerSeconds(int value) {
    if (!tickerSecondsOptions.contains(value)) return;
    tickerSeconds = value;
    store.setNativeChatTickerSeconds(value);
    notifyListeners();
  }

  void setTickerMax(int value) {
    if (!tickerMaxOptions.contains(value)) return;
    tickerMax = value;
    store.setNativeChatTickerMax(value);
    notifyListeners();
  }

  void setTickerLines(int value) {
    if (!tickerLinesOptions.contains(value)) return;
    tickerLines = value;
    store.setNativeChatTickerLines(value);
    notifyListeners();
  }

  void setGlowMode(ChatGlowMode value) {
    glowMode = value;
    store.setNativeChatGlowMode(value.name);
    notifyListeners();
  }

  ChatAlertLevel glowLevel(String group) =>
      glowLevels[group] ?? (group == 'dm' ? ChatAlertLevel.all : ChatAlertLevel.mentions);

  void setGlowLevel(String group, ChatAlertLevel level) {
    glowLevels[group] = level;
    store.setNativeChatGlowLevels([for (final e in glowLevels.entries) '${e.key}|${e.value.name}']);
    notifyListeners();
  }

  /// Levels apply with ticker off
  bool glowShows(String roomId, ChatMatch? match) {
    if (glowMode == ChatGlowMode.off || hiddenRooms.contains(roomId) || isFrozen(roomId)) return false;
    final group = ChatRooms.group(roomId, remoteRooms);
    final level = glowMode == ChatGlowMode.ticker ? tickerLevel(group) : glowLevel(group);
    return ChatAlertMatcher.shouldAlert(level, muted: isMuted(roomId), match: match);
  }

  ChatRoomFilter filterOf(String roomId) => roomFilters[roomId] ?? ChatRoomFilter.none;

  void setFilter(String roomId, {required List<String> show, required List<String> hide}) {
    final filter = ChatRoomFilter(show: show, hide: hide);
    filter.isActive ? roomFilters[roomId] = filter : roomFilters.remove(roomId);
    _storeFilters();
    notifyListeners();
  }

  void _storeFilters() => store.setNativeChatRoomFilters(
    jsonEncode({
      for (final e in roomFilters.entries) e.key: {'show': e.value.show, 'hide': e.value.hide},
    }),
  );

  bool isIgnored(int userId) => ignored.containsKey(userId);

  void setIgnored(int userId, String name, bool value) {
    value ? ignored[userId] = name : ignored.remove(userId);
    store.setNativeChatIgnored([for (final e in ignored.entries) '${e.key}|${e.value}']);
    notifyListeners();
  }

  bool isChatFriend(int userId) => chatFriends.containsKey(userId);

  void setChatFriend(int userId, String name, bool value) {
    value ? chatFriends[userId] = name : chatFriends.remove(userId);
    store.setNativeChatFriends([for (final e in chatFriends.entries) '${e.key}|${e.value}']);
    notifyListeners();
  }

  void setFriendsTab(String value) {
    friendsTab = value;
    store.setNativeChatFriendsTab(value);
  }

  void setFriendsSort(String value) {
    friendsSort = value;
    store.setNativeChatFriendsSort(value);
  }

  void setRoomMembersSort(ChatMemberSort value) {
    roomMembersSort = value;
    store.setNativeChatRoomMembersSort(value.name);
  }

  void setRosterSort(String value) {
    rosterSort = value;
    store.setNativeChatRosterSort(value);
  }

  void setRosterReversed(bool value) {
    rosterReversed = value;
    store.setNativeChatRosterReversed(value);
  }

  void setRosterFilters(Map<String, String> value) {
    rosterFilters = value;
    store.setNativeChatRosterFilters([for (final e in value.entries) '${e.key}:${e.value}']);
  }

  String playerNoteFor(int userId) => playerNotes[userId] ?? '';

  void setPlayerNote(int userId, String text) {
    final clean = text.trim();
    clean.isEmpty
        ? playerNotes.remove(userId)
        : playerNotes[userId] = clean.substring(0, clean.length.clamp(0, playerNoteMax));
    store.setNativeChatPlayerNotes(jsonEncode({for (final e in playerNotes.entries) '${e.key}': e.value}));
    notifyListeners();
  }

  ChatPersonStyle personOf(int userId) => people[userId] ?? ChatPersonStyle.none;

  String displayName(int userId, String name) {
    final nickname = people[userId]?.nickname ?? '';
    return nickname.isEmpty ? name : nickname;
  }

  /// New map each time, pages compare identity
  void setPerson(int userId, ChatPersonStyle style) {
    people = {...people};
    style.isEmpty ? people.remove(userId) : people[userId] = style;
    store.setNativeChatPeople(jsonEncode({for (final e in people.entries) '${e.key}': e.value.toJson()}));
    notifyListeners();
  }

  ChatRoomLook lookOf(String roomId) => roomLooks[roomId] ?? ChatRoomLook.none;

  String? roomColor(ChatRoom room) => lookOf(room.id).color ?? room.color;

  void setRoomLook(String roomId, ChatRoomLook look) {
    look.isEmpty ? roomLooks.remove(roomId) : roomLooks[roomId] = look;
    _storeRoomLooks();
    notifyListeners();
  }

  void _storeRoomLooks() =>
      store.setNativeChatRoomLooks(jsonEncode({for (final e in roomLooks.entries) e.key: e.value.toJson()}));

  void setKeepDeletedRooms(bool value) {
    keepDeletedRooms = value;
    store.setNativeChatKeepDeletedRooms(value);
    notifyListeners();
  }

  void setShowJoins(bool value) {
    showJoins = value;
    store.setNativeChatShowJoins(value);
    notifyListeners();
  }

  String draftFor(String roomId) => drafts[roomId] ?? '';

  void setDraft(String roomId, String text) {
    if (text.trim().isEmpty) {
      if (drafts.remove(roomId) == null) return;
    } else {
      if (drafts[roomId] == text) return;
      drafts[roomId] = text;
    }
    // Typing must not rebuild the chat
    store.setNativeChatDrafts(jsonEncode(drafts));
  }

  bool isSaved(String messageId) => savedMessages.any((s) => s.messageId == messageId);

  void setSaved(ChatMessage message, String roomName, bool value) {
    savedMessages.removeWhere((s) => s.messageId == message.id);
    if (value) savedMessages.insert(0, ChatSaved.of(message, roomName));
    if (savedMessages.length > _maxSaved) savedMessages.removeRange(_maxSaved, savedMessages.length);
    _storeSaved();
  }

  void removeSaved(String messageId) {
    savedMessages.removeWhere((s) => s.messageId == messageId);
    _storeSaved();
  }

  void _storeSaved() {
    store.setNativeChatSaved(jsonEncode([for (final s in savedMessages) s.toJson()]));
    notifyListeners();
  }

  void addQuickReply(String text) {
    final clean = text.trim();
    if (clean.isEmpty || quickReplies.contains(clean) || quickReplies.length >= maxQuickReplies) return;
    quickReplies = [...quickReplies, clean];
    store.setNativeChatQuickReplies(quickReplies);
    notifyListeners();
  }

  void removeQuickReply(String text) {
    quickReplies = quickReplies.where((r) => r != text).toList();
    store.setNativeChatQuickReplies(quickReplies);
    notifyListeners();
  }

  void _storeAliases() {
    store.setNativeChatItemAliases(ChatItemAliases.encode(itemAliases));
    notifyListeners();
  }

  /// False if invalid or already used
  bool addItemAlias(String alias, String item, {ChatItemAlias? replacing}) {
    final clean = ChatItemAliases.cleanAlias(alias);
    final at = replacing == null ? -1 : itemAliases.indexOf(replacing);
    if (clean == null ||
        itemAliases.any((a) => a.alias == clean && a != replacing) ||
        (at < 0 && itemAliases.length >= ChatItemAliases.max)) {
      return false;
    }
    final entry = ChatItemAlias(clean, item);
    itemAliases = at < 0 ? [...itemAliases, entry] : ([...itemAliases]..[at] = entry);
    _storeAliases();
    return true;
  }

  void removeItemAlias(ChatItemAlias alias) {
    itemAliases = itemAliases.where((a) => a != alias).toList();
    _storeAliases();
  }

  /// How many were new
  int importItemAliases(List<ChatItemAlias> incoming) {
    final merged = ChatItemAliases.merge(itemAliases, incoming);
    final added = merged.length - itemAliases.length;
    itemAliases = merged;
    if (added > 0) _storeAliases();
    return added;
  }

  /// Backed up as they are, by name
  Map<String, (bool, void Function(bool))> get switches => {
    'soundForAll': (soundForAll, setSoundForAll),
    'compactMode': (compactMode, setCompactMode),
    'showAvatars': (showAvatars, setShowAvatars),
    'listReply': (listReply, setListReply),
    'playerColors': (playerColors, setPlayerColors),
    'bubbleTotal': (bubbleTotal, setBubbleTotal),
    'ticker': (ticker, setTicker),
    'tickerTop': (tickerTop, setTickerTop),
    'imagesPrivate': (imagesPrivate, setImagesPrivate),
    'imagesPublic': (imagesPublic, setImagesPublic),
    'linkWindow': (linkWindow, setLinkWindow),
    'notepad': (notepad, setNotepad),
    'notePreviews': (notePreviews, setNotePreviews),
    'youtubeInline': (youtubeInline, setYoutubeInline),
    'linkNewTab': (linkNewTab, setLinkNewTab),
    'warnApiKey': (warnApiKey, setWarnApiKey),
    'confirmPublic': (confirmPublic, setConfirmPublic),
    'enterSendsHardware': (enterSendsHardware, setEnterSendsHardware),
    'enterSendsSoft': (enterSendsSoft, setEnterSendsSoft),
    'miniBubbles': (miniBubbles, setMiniBubbles),
    'reopenChats': (reopenChats, setReopenChats),
    'mentions': (mentions, setMentions),
    'alertNotify': (alertNotify, setAlertNotify),
    'alertVibrate': (alertVibrate, setAlertVibrate),
    'dmPush': (dmPush, setDmPush),
    'mutedUnread': (mutedUnread, setMutedUnread),
    'keepDeletedRooms': (keepDeletedRooms, setKeepDeletedRooms),
    'showJoins': (showJoins, setShowJoins),
    'quietHours': (quietHours, setQuietHours),
    'factionChain': (factionChain, setFactionChain),
    'factionWar': (factionWar, setFactionWar),
    'factionEnemyChain': (factionEnemyChain, setFactionEnemyChain),
    'factionBanker': (factionBanker, setFactionBanker),
    'factionEvents': (factionEvents, setFactionEvents),
    'factionHeadlines': (factionHeadlines, setFactionHeadlines),
    'headlinesUrgentOnly': (headlinesUrgentOnly, setHeadlinesUrgentOnly),
    'itemPrice': (itemPrice, setItemPrice),
    'priceCheck': (priceCheck, setPriceCheck),
    'slangEverywhere': (slangEverywhere, setSlangEverywhere),
    'moneyOnHand': (moneyOnHand, setMoneyOnHand),
  };

  /// Merge keeps what is already set
  void applyBackup(ChatBackup backup, {required bool replace}) {
    final now = DateTime.now();
    Map<K, V> pick<K, V>(Map<K, V> current, Map<K, V> incoming) => replace ? {...incoming} : {...incoming, ...current};
    if (backup.itemNicknames case final list?) {
      itemAliases = replace ? list.take(ChatItemAliases.max).toList() : ChatItemAliases.merge(itemAliases, list);
      store.setNativeChatItemAliases(ChatItemAliases.encode(itemAliases));
    }
    if (backup.people case final map?) {
      people = pick(people, map);
      store.setNativeChatPeople(jsonEncode({for (final e in people.entries) '${e.key}': e.value.toJson()}));
    }
    if (backup.roomLooks case final map?) {
      final photos = {for (final e in roomLooks.entries) e.key: ?e.value.photo};
      roomLooks = pick(roomLooks, map);
      for (final MapEntry(key: id, value: photo) in photos.entries) {
        roomLooks[id] = lookOf(id).copyWith(photo: () => photo);
      }
      _storeRoomLooks();
    }
    if (backup.quickReplies case final list?) {
      quickReplies = (replace ? list : {...quickReplies, ...list}).take(maxQuickReplies).toList();
      store.setNativeChatQuickReplies(quickReplies);
    }
    if (backup.highlightWords case final list?) {
      browserWords = replace ? List.of(list) : {...browserWords, ...list}.toList();
      browserMatcher = ChatAlertMatcher(keywords: browserWords);
      wordsSink?.call(browserWords);
    }
    if (backup.alertWords case final set?) {
      alertWords = replace ? {...set} : {...alertWords, ...set};
      store.setNativeChatAlertWords(alertWords.toList());
    }
    if (backup.tones case final map?) {
      tones = pick(tones, map);
      store.setNativeChatTones(encodeChatTones(tones));
    }
    if (backup.colors case final map?) {
      colors.value = pick(colors.value, map);
      store.setNativeChatColors(jsonEncode({for (final e in colors.value.entries) e.key: e.value.toJson()}));
    }
    if (backup.hiddenRooms != null || backup.frozenRooms != null) {
      final ice = {
        for (final e in (backup.frozenRooms ?? const <String, DateTime?>{}).entries)
          if (e.value?.isAfter(now) ?? true) e.key: ChatFreeze(now, e.value),
      };
      if (replace) {
        if (backup.hiddenRooms case final hidden?) hiddenRooms = {...hidden};
        if (backup.frozenRooms != null) frozen = ice;
      } else {
        final set = {...hiddenRooms, ...frozen.keys};
        hiddenRooms = {...hiddenRooms, ...?backup.hiddenRooms?.where((r) => !set.contains(r))};
        frozen = {
          ...frozen,
          for (final e in ice.entries)
            if (!set.contains(e.key)) e.key: e.value,
        };
      }
      frozen.removeWhere((id, _) => hiddenRooms.contains(id));
      store.setNativeChatHiddenRooms(hiddenRooms.toList());
      store.setNativeChatPausedRooms(ChatFreeze.encode(frozen));
      _scheduleThaw();
    }
    if (backup.placement case final map?) {
      if (replace && map['global'] != null) globalsPlacement = map['global']!;
      roomPlacement = pick(roomPlacement, {...map}..remove('global'));
      store.setNativeChatGlobalsPlacement(globalsPlacement.name);
      store.setNativeChatRoomPlacement([for (final e in roomPlacement.entries) '${e.key}|${e.value.name}']);
    }
    if (backup.tickerLevels case final map?) {
      tickerLevels = pick(tickerLevels, map);
      store.setNativeChatTickerLevels([for (final e in tickerLevels.entries) '${e.key}|${e.value.name}']);
    }
    if (backup.glowLevels case final map?) {
      glowLevels = pick(glowLevels, map);
      store.setNativeChatGlowLevels([for (final e in glowLevels.entries) '${e.key}|${e.value.name}']);
    }
    if (backup.alertLevels case final map?) {
      alertLevels = pick(alertLevels, map);
      store.setNativeChatAlertLevels([for (final e in alertLevels.entries) '${e.key}|${e.value.name}']);
    }
    if (backup.playerNotes case final map?) {
      playerNotes = pick(playerNotes, map);
      store.setNativeChatPlayerNotes(jsonEncode({for (final e in playerNotes.entries) '${e.key}': e.value}));
    }
    if (backup.ignored case final map?) {
      ignored = pick(ignored, map);
      store.setNativeChatIgnored([for (final e in ignored.entries) '${e.key}|${e.value}']);
    }
    if (backup.chatFriends case final map?) {
      chatFriends = pick(chatFriends, map);
      store.setNativeChatFriends([for (final e in chatFriends.entries) '${e.key}|${e.value}']);
    }
    if (backup.roomFilters case final map?) {
      roomFilters = pick(roomFilters, map)..removeWhere((_, f) => !f.isActive);
      _storeFilters();
    }
    if (backup.quickHidden case final set?) {
      quickHidden = {...?(replace ? null : quickHidden), ...set.where(chatQuickActionIds.contains)};
      store.setNativeChatQuickHidden(quickHidden.toList());
    }
    if (backup.messageActionHidden case final set?) {
      messageActionHidden = {
        ...?(replace ? null : messageActionHidden),
        ...set.where(messageActionIds.contains),
      };
      store.setNativeChatMessageActionHidden(messageActionHidden.toList());
    }
    if (backup.emojiFavorites case final list?) {
      emojiFavorites = {...?(replace ? null : emojiFavorites), ...list}.take(ChatEmoji.maxFavorites).toList();
      store.setNativeChatEmojiFavorites(emojiFavorites);
    }
    if (backup.muted case final set?) {
      muted = {...?(replace ? null : muted), ...set};
      store.setNativeChatMuted(muted.toList());
    }
    if (backup.bubbleRooms case final set?) {
      bubbleRooms = replace ? {...set} : {...bubbleRooms, ...set};
      store.setNativeChatBubbleRooms(bubbleRooms.toList());
    }
    if (backup.linkPreviewsOff case final set?) {
      linkPreviewsOff = replace ? {...set} : {...linkPreviewsOff, ...set};
      store.setNativeChatLinkPreviewsOff(linkPreviewsOff.toList());
    }
    if (replace) {
      if (backup.soundForAllType case final v?) setSoundForAllType(v);
      if (backup.textScale case final v?) setTextScale(v);
      if (backup.previewLines case final v?) setPreviewLines(v);
      if (backup.listReplyCount case final v?) setListReplyCount(v);
      if (backup.listTextScale case final v?) setListTextScale(v);
      if (backup.waitingHours case final v?) setWaitingHours(v);
      if (backup.linkPreviews case final v?) setLinkPreviews(v);
      if (backup.translateTo case final v?) setTranslateTo(v);
      for (final e in backup.switches.entries) {
        if (switches[e.key] case (final current, final apply) when current != e.value) apply(e.value);
      }
      if (backup.notificationTap case final v?) setNotificationTap(v);
      if (backup.swipeLeft case final v?) setSwipeLeft(v);
      if (backup.tickerTap case final v?) setTickerTap(v);
      if (backup.tickerSeconds case final v?) setTickerSeconds(v);
      if (backup.tickerMax case final v?) setTickerMax(v);
      if (backup.tickerLines case final v?) setTickerLines(v);
      if (backup.glowMode case final v?) setGlowMode(v);
      if (backup.launcher case final v?) setLauncher(v);
      if (backup.launcherTap case final v?) setLauncherTap(v);
      if (backup.quickFrom case final v?) setQuickFrom(v);
      if (backup.noteSort case final v?) setNoteSort(v);
      if (backup.noteOrder case final v?) setNoteOrder(v);
      if (backup.folderOrder case final v?) setFolderOrder(v);
      if (backup.chatTimes case final v?) setChatTimes(v);
      if (backup.animations case final v?) setAnimations(v);
      if (backup.profileIcon case final v?) setProfileIcon(v);
      if (backup.imageHost case final v?) setImageHost(v);
      if (backup.imgbbExpiration case final v?) setImgbbExpiration(v);
      setQuietRange(from: backup.quietFrom, to: backup.quietTo);
      if (backup.quickOrder case final order?) {
        quickOrder = chatQuickWithAll(order);
        store.setNativeChatQuickOrder(quickOrder);
      }
      final types = ChatQuickRow.read(backup.quickRowTypes ?? const []);
      if (types != null || backup.quickRows != null) {
        setQuickRowTypes(types ?? List.filled(3, ChatQuickRow.actions));
      }
      if (backup.quickRows case final v?) setQuickRows(v);
      if (backup.messageActionOrder case final order?) {
        messageActionOrder = _withAllActions(order);
        store.setNativeChatMessageActionOrder(messageActionOrder);
      }
    }
    notifyListeners();
  }

  ChatSaved? pinnedIn(String roomId) => pinnedMessages[roomId];

  bool isPinnedMessage(String roomId, String messageId) => pinnedMessages[roomId]?.messageId == messageId;

  void setPinnedMessage(String roomId, ChatMessage? message, String roomName) {
    message == null ? pinnedMessages.remove(roomId) : pinnedMessages[roomId] = ChatSaved.of(message, roomName);
    store.setNativeChatPinnedMessages(jsonEncode({for (final e in pinnedMessages.entries) e.key: e.value.toJson()}));
    notifyListeners();
  }

  List<ChatReminder> get pendingReminders {
    final now = DateTime.now();
    return [...reminders.where((r) => r.at.isAfter(now))]..sort((a, b) => a.at.compareTo(b.at));
  }

  void setReminders(List<ChatReminder> value) {
    reminders = value;
    store.setNativeChatReminders(jsonEncode([for (final r in value) r.toJson()]));
    notifyListeners();
  }

  /// Logged out or another account
  void forgetAccount() {
    drafts = {};
    markedUnread = {};
    store.setNativeChatMarkedUnread([]);
    waitingDismissed = {};
    store.setNativeChatWaitingDismissed([]);
    closedHeadlines = {};
    store.setNativeChatClosedHeadlines([]);
    savedMessages = [];
    playerNotes = {};
    chatFriends = {};
    pinnedMessages = {};
    noteOrder = [];
    folderOrder = [];
    store.setNativeChatNoteOrder([]);
    store.setNativeChatFolderOrder([]);
    pinned = [
      for (final id in pinned)
        if (!id.startsWith('dm:')) id,
    ];
    reminders = [];
    shortcutCache = [];
    windows = [];
    bigWindow = [];
    onScreen = [];
    store.setNativeChatDrafts('{}');
    store.setNativeChatSaved('[]');
    store.setNativeChatPlayerNotes('{}');
    store.setNativeChatFriends([]);
    store.setNativeChatPinnedMessages('{}');
    store.setNativeChatPinned(pinned);
    store.setNativeChatReminders('[]');
    store.setNativeChatShortcutCache(shortcutCache);
    store.setNativeChatWindows(windows);
    store.setNativeChatBigWindow(bigWindow);
    store.setNativeChatOnScreen(onScreen);
    notifyListeners();
  }
}

import '../models/chat_faction_roster.dart';
import '../models/chat_models.dart';
import 'chat_api_host.dart';
import 'chat_faction_roster.dart';
import 'chat_player_card.dart';
import 'chat_prefs.dart';

abstract class ChatApi {
  Future<ChatLastAction?> lastAction(int userId);

  Future<List<(ChatUser, ChatLastAction)>?> roster(String roomId);

  Future<List<(ChatUser, ChatLastAction)>?> friends();
}

class TornChatApi implements ChatApi {
  TornChatApi(this._prefs, this._api, this._playerCards, this._roster);

  final ChatPrefs _prefs;
  final ChatApiHost _api;
  final ChatPlayerCards _playerCards;
  final ChatFactionRoster _roster;

  /// Asked at, player id, rows
  (DateTime, int, List<(ChatUser, ChatLastAction)>)? companyCache;

  @override
  Future<ChatLastAction?> lastAction(int userId) async {
    // Under the 30 s poll
    final card = await _playerCards.load(userId, maxAge: const Duration(seconds: 25));
    final presence = card?.presence;
    return presence == null ? null : ChatLastAction(presence, card!.lastAction);
  }

  @override
  Future<List<(ChatUser, ChatLastAction)>?> roster(String roomId) async {
    if (_prefs.isFactionRoom(roomId)) {
      final members = _roster.recentMembers() ?? await _roster.loadMembers();
      if (members == null) return null;
      return [
        for (final m in members)
          if (chatLastAction(m.lastAction.status, m.lastAction.timestamp) case final action?)
            (ChatUser(id: m.id, name: m.name, leader: chatIsLead(m.position)), action),
      ];
    }
    if (roomId == 'company') return _api.fetchCompanyEmployees();
    return null;
  }

  @override
  Future<List<(ChatUser, ChatLastAction)>?> friends() => _api.fetchTornFriends();
}

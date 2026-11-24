import 'chat_models.dart';

const String _tapPrefix = 'pdachat:';
const String _chainingPrefix = 'pdachat-chaining:';
const String chatSettingsTapPayload = 'pdachat-settings';
const String chatAlertsTapPayload = 'pdachat-alerts';

// Letters only, payloads match by substring
String chatTapPayload(String roomId) =>
    _tapPrefix + roomId.codeUnits.expand((c) => [c >> 4, c & 15]).map((n) => String.fromCharCode(65 + n)).join();

String? chatRoomFromTap(String? payload) {
  if (payload == null || !payload.startsWith(_tapPrefix)) return null;
  final letters = payload.substring(_tapPrefix.length).codeUnits.map((c) => c - 65).toList();
  if (letters.isEmpty || letters.length.isOdd || letters.any((n) => n < 0 || n > 15)) return null;
  return String.fromCharCodes([for (var i = 0; i < letters.length; i += 2) letters[i] << 4 | letters[i + 1]]);
}

// Adds the DM sender when known
String webChatTapPayload(String roomId) {
  final peer = ChatRoom.peerIdOf(roomId);
  return peer != null && peer > 0 ? 'tornChat:$peer' : 'tornChat';
}

String? webChatPeer(String? payload) {
  final m = RegExp(r'^tornChat:([1-9]\d{0,17})$').firstMatch(payload ?? '');
  return m?.group(1);
}

String chainingTapPayload({required bool war}) => '$_chainingPrefix${war ? 'war' : 'targets'}';

/// Chaining tab index, null if not ours
int? chainingTabOf(String payload) => switch (payload) {
  '${_chainingPrefix}targets' => 0,
  '${_chainingPrefix}war' => 2,
  _ => null,
};

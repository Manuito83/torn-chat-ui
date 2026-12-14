/// Local look of one room
class ChatRoomLook {
  const ChatRoomLook({this.icon, this.color, this.photo});

  static const ChatRoomLook none = ChatRoomLook();

  /// Torn's icon key
  final String? icon;

  /// Hex, like Torn's
  final String? color;

  /// File name, wins over the icon
  final String? photo;

  bool get isEmpty => icon == null && color == null && photo == null;

  ChatRoomLook copyWith({String? Function()? icon, String? Function()? color, String? Function()? photo}) =>
      ChatRoomLook(
        icon: icon == null ? this.icon : icon(),
        color: color == null ? this.color : color(),
        photo: photo == null ? this.photo : photo(),
      );

  Map<String, String> toJson() => {'icon': ?icon, 'color': ?color, 'photo': ?photo};

  static ChatRoomLook? fromJson(Object? json) {
    if (json is! Map) return null;
    String? text(String key) => json[key] is String && (json[key] as String).isNotEmpty ? json[key] as String : null;
    final look = ChatRoomLook(icon: text('icon'), color: text('color'), photo: text('photo'));
    return look.isEmpty ? null : look;
  }
}

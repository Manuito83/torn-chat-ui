import 'package:torn_chat_core/chat_status.dart' show chatStatusDuration;

export 'package:torn_chat_core/chat_status.dart' show ChatPlayerStatus, chatStatusDuration;

typedef ChatBar = ({int current, int maximum});

/// Own bars and status, times in seconds
class ChatPlayerBars {
  const ChatPlayerBars({
    this.serverTime,
    this.state,
    this.until = 0,
    this.destination = '',
    this.landing = 0,
    this.energy,
    this.energyFullTime = 0,
    this.nerve,
    this.happy,
    this.life,
    this.drugCooldown = 0,
    this.boosterCooldown = 0,
    this.medicalCooldown = 0,
    this.factionName,
    this.moneyOnHand,
  });

  final int? serverTime;
  final String? state;
  final int until;
  final String destination;
  final int landing;
  final ChatBar? energy;
  final int energyFullTime;
  final ChatBar? nerve;
  final int? happy;
  final ChatBar? life;
  final int drugCooldown;
  final int boosterCooldown;
  final int medicalCooldown;
  final String? factionName;
  final int? moneyOnHand;
}

class ChatStatusPiece {
  const ChatStatusPiece(this.key, this.label, this.text);

  final String key;
  final String label;
  final String text;
}

/// For "my status" in the message box
class ChatStatus {
  ChatStatus._();

  static const Duration barsMaxAge = Duration(minutes: 5);

  /// 3m 40s, 8m, 2h 5m, 45s
  static String duration(int seconds) => chatStatusDuration(seconds);

  static List<ChatStatusPiece> pieces({
    required ChatPlayerBars bars,
    required int now,
    int chainCurrent = 0,
    int chainSeconds = 0,
  }) {
    final age = now - (bars.serverTime ?? now);
    final fresh = age <= barsMaxAge.inSeconds;
    final state = bars.state;
    final until = bars.until;

    String? bar(ChatBar? b, String tag) => fresh && b != null ? '$tag ${b.current}/${b.maximum}' : null;
    int left(int value) => value - age;

    final destination = bars.destination;
    final landsIn = bars.landing - now;
    final String? trip = switch (state) {
      'Traveling' when landsIn > 0 && destination.isNotEmpty => 'landing in $destination in ${duration(landsIn)}',
      'Abroad' when destination.isNotEmpty => 'In $destination',
      _ => null,
    };

    final entries = <(String, String, String?)>[
      ('energy', 'Energy', bar(bars.energy, 'E')),
      ('nerve', 'Nerve', bar(bars.nerve, 'N')),
      ('happy', 'Happy', fresh && bars.happy != null ? 'Happy ${bars.happy}' : null),
      ('life', 'Life', bar(bars.life, 'Life')),
      ('travel', 'Travel', trip),
      ('hospital', 'Hospital', state == 'Hospital' && until > now ? 'Hosp ${duration(until - now)}' : null),
      ('jail', 'Jail', state == 'Jail' && until > now ? 'Jail ${duration(until - now)}' : null),
      ('drug', 'Drug cooldown', left(bars.drugCooldown) > 0 ? 'Drug cd ${duration(left(bars.drugCooldown))}' : null),
      (
        'booster',
        'Booster cooldown',
        left(bars.boosterCooldown) > 0 ? 'Booster cd ${duration(left(bars.boosterCooldown))}' : null,
      ),
      (
        'medical',
        'Medical cooldown',
        left(bars.medicalCooldown) > 0 ? 'Medical cd ${duration(left(bars.medicalCooldown))}' : null,
      ),
      (
        'chain',
        'Chain',
        chainCurrent > 0 && chainSeconds > 0 ? 'Chain $chainCurrent (${duration(chainSeconds)} left)' : null,
      ),
    ];
    return [
      for (final (key, label, text) in entries)
        if (text != null) ChatStatusPiece(key, label, text),
    ];
  }

  static String compose(List<ChatStatusPiece> pieces, Set<String> on) =>
      pieces.where((p) => on.contains(p.key)).map((p) => p.text).join(' - ');
}

import 'chat_price_check.dart';

/// Daily prices, oldest first
class ChatPriceTrend {
  const ChatPriceTrend(this.prices);

  final List<int> prices;

  static const int days = 30;

  /// Null with fewer than two days
  static ChatPriceTrend? parse(Map<String, dynamic>? json, String key) {
    final rows = json?[key];
    if (rows is! List) return null;
    final points = [
      for (final r in rows)
        if (r is Map && r['timestamp'] is int && r['price'] is int && (r['price'] as int) > 0)
          (r['timestamp'] as int, r['price'] as int),
    ]..sort((a, b) => a.$1 - b.$1);
    if (points.length < 2) return null;
    return ChatPriceTrend([for (final p in points) p.$2]);
  }

  double get change => (prices.last - prices.first) / prices.first;

  int get average => (prices.reduce((a, b) => a + b) / prices.length).round();

  String get changeText {
    final raw = (change * 100).toStringAsFixed(1);
    final pct = raw == '-0.0' ? '0.0' : raw;
    final sign = pct.startsWith('-') || pct == '0.0' ? '' : '+';
    return '${prices.length}d: $sign$pct%';
  }

  String get averageText => 'avg \$${ChatPriceCheck.short(average)}';
}
